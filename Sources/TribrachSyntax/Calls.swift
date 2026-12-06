import SwiftParser
import SwiftSyntax
import TribrachCore

/// `tribrach-swift calls`: core's `tribrach.calls.v1` call graph for a set of
/// Swift files (one module): each function and initializer, the
/// `//tribrach:` comments above it, and the functions of the module it calls
/// directly. Core's checker (`Guards.check(calls:)`) decides; this only reads.
///
/// Ids are `path#Type.name(label:)`, so overloads differ by their labels.
/// Calls are resolved statically: a bare name to a method of the same type
/// or a free function, `self.` and `Self.` to the same type, `Type.` and
/// `Type(...)` to that type, and a method on any other value when only one
/// function in the module has that name and labels. Calls through closures
/// or function values, and method calls several types could answer, are
/// listed as unresolved. Calls into other modules are left out.
public enum Calls {
    public static let toolVersion = "0.1.0"

    struct Function {
        var id: String
        var file: String
        var line: Int
        var typePath: String
        var base: String
        var labels: [String]
        var annotations: [JSONValue]
        var decl: Syntax
        var body: Syntax?
        var parameters: Set<String>
    }

    /// The call graph for `files`, whose paths are written as given.
    public static func extract(_ files: [(path: String, source: String)]) -> JSONValue {
        var functions: [Function] = []
        var types = Set<String>()
        var converters: [String: SourceLocationConverter] = [:]
        for f in files {
            let tree = Parser.parse(source: f.source)
            let converter = SourceLocationConverter(fileName: f.path, tree: tree)
            converters[f.path] = converter
            let finder = DeclFinder(viewMode: .sourceAccurate)
            finder.walk(tree)
            types.formUnion(finder.types)
            for d in finder.decls {
                functions.append(function(d, file: f.path, converter: converter))
            }
        }
        var byBase: [String: [Int]] = [:]
        for (i, f) in functions.enumerated() { byBase[f.base, default: []].append(i) }

        var out: [JSONValue] = []
        var unresolved: [JSONValue] = []
        for f in functions {
            var o: [String: JSONValue] = ["id": .string(f.id), "file": .string(f.file), "line": .number(Double(f.line))]
            if !f.annotations.isEmpty { o["annotations"] = .array(f.annotations) }
            if let body = f.body, let converter = converters[f.file] {
                let v = BodyVisitor(caller: f, functions: functions, byBase: byBase, types: types, converter: converter)
                v.walk(body)
                if !v.calls.isEmpty { o["calls"] = .array(v.calls.map { .string($0) }) }
                unresolved += v.unresolved
            }
            out.append(.object(o))
        }
        var doc: [String: JSONValue] = [
            "format": .string("tribrach.calls.v1"),
            "language": .string("swift"),
            "tool": .object(["name": .string("tribrach-swift"), "version": .string(toolVersion)]),
            "precision": .string("static-calls"),
            "functions": .array(out),
        ]
        if !unresolved.isEmpty { doc["unresolved"] = .array(unresolved) }
        return .object(doc)
    }

    static func function(_ decl: Syntax, file: String, converter: SourceLocationConverter) -> Function {
        let typePath = Scanner.typePath(of: decl)
        let base: String
        let nameToken: TokenSyntax
        let params: FunctionParameterListSyntax
        let body: Syntax?
        if let fn = decl.as(FunctionDeclSyntax.self) {
            base = fn.name.text
            nameToken = fn.name
            params = fn.signature.parameterClause.parameters
            body = fn.body.map { Syntax($0) }
        } else {
            let i = decl.as(InitializerDeclSyntax.self)!
            base = "init"
            nameToken = i.initKeyword
            params = i.signature.parameterClause.parameters
            body = i.body.map { Syntax($0) }
        }
        let labels = params.map { $0.firstName.text }
        let key = (typePath.isEmpty ? "" : typePath + ".") + base + "(" + labels.map { $0 + ":" }.joined() + ")"
        var names = Set<String>()
        for p in params { names.insert((p.secondName ?? p.firstName).text) }
        // Comments above the declaration, and between its attributes or
        // modifiers and its name.
        var annotations: [JSONValue] = []
        for token in decl.tokens(viewMode: .sourceAccurate) {
            if token.id == nameToken.id { break }
            var offset = token.position.utf8Offset
            for piece in token.leadingTrivia {
                if case let .lineComment(text) = piece, text.hasPrefix("//tribrach:") {
                    let line = converter.location(for: AbsolutePosition(utf8Offset: offset)).line
                    annotations.append(.object(["line": .number(Double(line)), "text": .string(String(text.dropFirst(2)))]))
                }
                offset += piece.sourceLength.utf8Length
            }
        }
        let line = converter.location(for: nameToken.positionAfterSkippingLeadingTrivia).line
        return Function(id: file + "#" + key, file: file, line: line, typePath: typePath, base: base, labels: labels,
                        annotations: annotations, decl: decl, body: body, parameters: names)
    }

    /// Functions, methods and initializers, outside other functions' bodies.
    final class DeclFinder: SyntaxVisitor {
        var decls: [Syntax] = []
        var types = Set<String>()

        override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
            decls.append(Syntax(node))
            return .skipChildren
        }

        override func visit(_ node: InitializerDeclSyntax) -> SyntaxVisitorContinueKind {
            decls.append(Syntax(node))
            return .skipChildren
        }

        override func visit(_ node: StructDeclSyntax) -> SyntaxVisitorContinueKind {
            types.insert(node.name.text)
            return .visitChildren
        }

        override func visit(_ node: ClassDeclSyntax) -> SyntaxVisitorContinueKind {
            types.insert(node.name.text)
            return .visitChildren
        }

        override func visit(_ node: EnumDeclSyntax) -> SyntaxVisitorContinueKind {
            types.insert(node.name.text)
            return .visitChildren
        }

        override func visit(_ node: ActorDeclSyntax) -> SyntaxVisitorContinueKind {
            types.insert(node.name.text)
            return .visitChildren
        }

        override func visit(_ node: ExtensionDeclSyntax) -> SyntaxVisitorContinueKind {
            types.insert(node.extendedType.trimmedDescription)
            return .visitChildren
        }
    }

    /// The calls in one function's body (closures included, nested
    /// functions not).
    final class BodyVisitor: SyntaxVisitor {
        let caller: Function
        let functions: [Function]
        let byBase: [String: [Int]]
        let types: Set<String>
        let converter: SourceLocationConverter
        var locals: Set<String>
        var calls: [String] = []
        var unresolved: [JSONValue] = []

        init(caller: Function, functions: [Function], byBase: [String: [Int]], types: Set<String>,
             converter: SourceLocationConverter) {
            self.caller = caller
            self.functions = functions
            self.byBase = byBase
            self.types = types
            self.converter = converter
            self.locals = caller.parameters
            super.init(viewMode: .sourceAccurate)
        }

        override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

        override func visit(_ node: IdentifierPatternSyntax) -> SyntaxVisitorContinueKind {
            locals.insert(node.identifier.text)
            return .visitChildren
        }

        override func visit(_ node: ClosureShorthandParameterSyntax) -> SyntaxVisitorContinueKind {
            locals.insert(node.name.text)
            return .visitChildren
        }

        override func visit(_ node: ClosureParameterSyntax) -> SyntaxVisitorContinueKind {
            locals.insert((node.secondName ?? node.firstName).text)
            return .visitChildren
        }

        override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            let labels = node.arguments.map { $0.label?.text ?? "_" }
            let callee = node.calledExpression
            if let ref = callee.as(DeclReferenceExprSyntax.self) {
                let name = ref.baseName.text
                if types.contains(name) {
                    resolve(node, candidates(base: "init", labels: labels) { $0.typePath == name }, many: "an initializer several overloads could answer")
                } else if locals.contains(name) {
                    unfollowed(node, "call through a value")
                } else {
                    let same = caller.typePath
                    let own = same.isEmpty ? [] : candidates(base: name, labels: labels) { $0.typePath == same }
                    let free = candidates(base: name, labels: labels) { $0.typePath.isEmpty }
                    resolve(node, own.isEmpty ? free : own, many: "a name several functions share")
                }
            } else if let member = callee.as(MemberAccessExprSyntax.self) {
                let name = member.declName.baseName.text
                let baseText = member.base?.trimmedDescription ?? ""
                let same = caller.typePath
                if baseText.isEmpty || baseText == "super" {
                    // `.member(...)` on a contextual type, or the superclass:
                    // not followed.
                } else if baseText == "self" || baseText == "Self" {
                    resolve(node, candidates(base: name, labels: labels) { $0.typePath == same }, many: "a method several overloads could answer")
                } else if types.contains(baseText) {
                    resolve(node, candidates(base: name, labels: labels) { $0.typePath == baseText }, many: "a method several overloads could answer")
                } else {
                    let all = candidates(base: name, labels: labels) { !$0.typePath.isEmpty }
                    resolve(node, all, many: "a method several types could answer")
                }
            } else {
                unfollowed(node, "call through a value")
            }
            return .visitChildren
        }

        /// Functions named `base` that pass `filter`, narrowed by argument
        /// labels when that leaves any (trailing closures aren't labelled).
        func candidates(base: String, labels: [String], _ filter: (Function) -> Bool) -> [Function] {
            let named = (byBase[base] ?? []).map { functions[$0] }.filter(filter)
            let exact = named.filter { $0.labels == labels }
            return exact.isEmpty ? named : exact
        }

        func resolve(_ node: FunctionCallExprSyntax, _ found: [Function], many: String) {
            if found.count == 1 {
                if !calls.contains(found[0].id) { calls.append(found[0].id) }
            } else if found.count > 1 {
                unfollowed(node, many)
            }
        }

        func unfollowed(_ node: FunctionCallExprSyntax, _ reason: String) {
            let line = converter.location(for: node.positionAfterSkippingLeadingTrivia).line
            unresolved.append(.object(["from": .string(caller.id), "line": .number(Double(line)), "reason": .string(reason)]))
        }
    }
}
