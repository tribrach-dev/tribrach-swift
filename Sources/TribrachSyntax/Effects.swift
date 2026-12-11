import SwiftSyntax

/// An effect a body reaches: its TRS03xx code and what reaches it
/// (`Date`, or `Date (through today)`).
public struct Effect: Sendable, Equatable {
    public var code: String
    public var what: String
}

/// One parameter of a pure function, for the call-site check.
public struct PureParam: Sendable, Equatable {
    /// The argument label, or nil for `_`.
    public var label: String?
    /// A function type (`() -> Date`, `@escaping (Int) -> Bool`).
    public var closure: Bool
    /// The named type, `any P` and `some P` included, for protocols.
    public var typeName: String?
}

/// Name resolution for one body: what a name or `base.name` means, by
/// syntax. Swift purity has no types, so this is the module's declarations
/// plus the body's own parameters and locals.
struct Resolver {
    static let qualifiers: Set<String> = ["Foundation", "Swift"]

    let declarations: Declarations
    let typePath: String
    let locals: Set<String>

    static func stripQualifier(_ text: String) -> String {
        for q in qualifiers where text.hasPrefix(q + ".") { return String(text.dropFirst(q.count + 1)) }
        return text
    }

    /// A type name with its module qualifier dropped and a file-level
    /// typealias followed.
    func resolveType(_ text: String) -> String {
        var t = Self.stripQualifier(text)
        var hops = 0
        while let target = declarations.aliases[t], hops < 8 {
            t = Self.stripQualifier(target)
            hops += 1
        }
        return t
    }

    /// The user declares a type `name` inside an enclosing type (Planner.Date).
    func shadowed(_ name: String) -> Bool {
        guard !typePath.isEmpty else { return false }
        var parts = typePath.split(separator: ".").map(String.init)
        while !parts.isEmpty {
            if declarations.types.contains(parts.joined(separator: ".") + "." + name) { return true }
            parts.removeLast()
        }
        return false
    }

    /// A bare name: a method of the enclosing type, or a free function.
    func resolveFree(_ name: String) -> String? {
        if locals.contains(name) { return nil }
        if !typePath.isEmpty {
            let member = "\(typePath).\(name)"
            if declarations.functions.contains(member) { return member }
        }
        return declarations.functions.contains(name) ? name : nil
    }

    /// `base.name`: `self.`/`Self.` and a declared type resolve to that type's
    /// method. With `value`, a method on any other value resolves when only
    /// one type declares a method of that name and it isn't a protocol
    /// requirement (a protocol-typed value is trusted).
    func resolveMember(_ base: ExprSyntax?, _ name: String, value: Bool) -> String? {
        guard let base else { return nil }
        let text = base.trimmedDescription
        if text == "self" || text == "Self" {
            guard !typePath.isEmpty else { return nil }
            let key = "\(typePath).\(name)"
            return declarations.functions.contains(key) ? key : nil
        }
        if Self.qualifiers.contains(text) { return nil }
        let type = resolveType(text)
        if declarations.types.contains(type) || declarations.functions.contains("\(type).\(name)") {
            let key = "\(type).\(name)"
            if declarations.functions.contains(key) { return key }
            if declarations.types.contains(type) { return nil }
        }
        guard value, !declarations.requirementNames.contains(name),
              let keys = declarations.methodsByName[name], keys.count == 1 else { return nil }
        return keys.first
    }

    static func inCallPosition(_ node: some SyntaxProtocol) -> Bool {
        guard let call = node.parent?.as(FunctionCallExprSyntax.self) else { return false }
        return call.calledExpression.id == node.id
    }

    /// The name after the dot in `base.name`.
    static func isMemberName(_ node: DeclReferenceExprSyntax) -> Bool {
        guard let m = node.parent?.as(MemberAccessExprSyntax.self) else { return false }
        return m.declName.id == node.id
    }

    /// Parameters and every name bound in a body (closure parameters and
    /// pattern bindings), without scopes: a local shadows a declared
    /// function of the same name anywhere in the body.
    static func locals(parameters: FunctionParameterListSyntax?, body: (some SyntaxProtocol)?) -> Set<String> {
        var names = Set<String>()
        for p in parameters ?? [] { names.insert((p.secondName ?? p.firstName).text) }
        if let body {
            let v = LocalsFinder(viewMode: .sourceAccurate)
            v.walk(body)
            names.formUnion(v.names)
        }
        names.remove("_")
        return names
    }
}

final class LocalsFinder: SyntaxVisitor {
    var names = Set<String>()
    override func visit(_ node: IdentifierPatternSyntax) -> SyntaxVisitorContinueKind {
        names.insert(node.identifier.text)
        return .visitChildren
    }
    override func visit(_ node: ClosureShorthandParameterSyntax) -> SyntaxVisitorContinueKind {
        names.insert(node.name.text)
        return .visitChildren
    }
    override func visit(_ node: ClosureParameterSyntax) -> SyntaxVisitorContinueKind {
        names.insert((node.secondName ?? node.firstName).text)
        return .visitChildren
    }
    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
}

/// Infers the effect of every unmarked function and global `let` in the
/// scanned files, transitively through the calls the resolver can follow.
final class Inference {
    struct Body {
        var typePath: String
        var node: Syntax
        var locals: Set<String>
    }

    let declarations: Declarations
    let bodies: [String: [Body]]
    let lets: [String: ExprSyntax]
    private var memo: [String: Effect] = [:]
    private var done = Set<String>()
    private var active = Set<String>()

    init(declarations: Declarations, bodies: [String: [Body]], lets: [String: ExprSyntax]) {
        self.declarations = declarations
        self.bodies = bodies
        self.lets = lets
    }

    func effect(of key: String) -> Effect? {
        if declarations.pureFunctions.contains(key) { return nil }
        return memoized("func " + key) {
            for b in bodies[key] ?? [] {
                if let e = walk(b.node, typePath: b.typePath, locals: b.locals) { return e }
            }
            return nil
        }
    }

    func effect(ofLet name: String) -> Effect? {
        guard let expr = lets[name] else { return nil }
        return memoized("let " + name) { walk(Syntax(expr), typePath: "", locals: []) }
    }

    /// The first effect in `node`, read in infer mode.
    func walk(_ node: Syntax, typePath: String, locals: Set<String>) -> Effect? {
        let resolver = Resolver(declarations: declarations, typePath: typePath, locals: locals)
        let v = PurityChecker(subject: "", resolver: resolver, allow: [], mode: .infer,
                              effectOf: { self.effect(of: $0) }, globalLetEffect: { self.effect(ofLet: $0) })
        v.walk(node)
        return v.effects.first
    }

    private func memoized(_ key: String, _ compute: () -> Effect?) -> Effect? {
        if done.contains(key) { return memo[key] }
        // Recursion: the cycle adds nothing its other paths don't.
        if active.contains(key) { return nil }
        active.insert(key)
        let e = compute()
        active.remove(key)
        done.insert(key)
        memo[key] = e
        return e
    }
}

/// At every call of a pure function, checks what is passed for its
/// closure-typed and protocol-typed parameters: inside the pure function
/// those calls are trusted, so the value has to be pure where it is known.
/// A closure literal is read, a named function uses its inferred effect,
/// and `T(...)` of a type declared in the scanned files is checked through
/// T's methods that answer the protocol's requirements. Any other value
/// (a parameter, a variable) is trusted: its type isn't known here.
final class CallSiteChecker: SyntaxVisitor {
    let declarations: Declarations
    let allow: Set<String>
    var findings: [(AbsolutePosition, String, String)] = []

    init(declarations: Declarations, allow: Set<String>) {
        self.declarations = declarations
        self.allow = allow
        super.init(viewMode: .sourceAccurate)
    }

    struct Context {
        var resolver: Resolver
        var pure: Bool
    }

    /// The function a call sits in: its type, locals and whether it is pure.
    func context(of node: some SyntaxProtocol) -> Context {
        var current = node.parent
        while let p = current {
            if let fn = p.as(FunctionDeclSyntax.self) {
                let typePath = Scanner.typePath(of: fn)
                let key = typePath.isEmpty ? fn.name.text : "\(typePath).\(fn.name.text)"
                let locals = Resolver.locals(parameters: fn.signature.parameterClause.parameters, body: fn.body)
                return Context(resolver: Resolver(declarations: declarations, typePath: typePath, locals: locals),
                               pure: declarations.pureFunctions.contains(key))
            }
            if let i = p.as(InitializerDeclSyntax.self) {
                let locals = Resolver.locals(parameters: i.signature.parameterClause.parameters, body: i.body)
                return Context(resolver: Resolver(declarations: declarations, typePath: Scanner.typePath(of: i), locals: locals),
                               pure: false)
            }
            current = p.parent
        }
        return Context(resolver: Resolver(declarations: declarations, typePath: Scanner.typePath(of: node), locals: []),
                       pure: false)
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        let ctx = context(of: node)
        let r = ctx.resolver
        var key: String?
        if let ref = node.calledExpression.as(DeclReferenceExprSyntax.self) {
            key = r.resolveFree(ref.baseName.text)
        } else if let m = node.calledExpression.as(MemberAccessExprSyntax.self) {
            key = r.resolveMember(m.base, m.declName.baseName.text, value: true)
        }
        guard let key, declarations.pureFunctions.contains(key),
              let params = declarations.pureSignatures[key],
              params.contains(where: { $0.closure || isProtocol($0.typeName) }) else { return .visitChildren }
        let callee = key.split(separator: ".").last.map(String.init) ?? key
        for (arg, param) in match(node, params) {
            if param.closure {
                // Inside a pure function, its own check already reads
                // closures and function values.
                if !ctx.pure { checkFunctionValue(arg, callee: callee, ctx: ctx) }
            } else if let p = param.typeName, isProtocol(p) {
                checkConstructed(arg, protocolName: p, callee: callee, ctx: ctx)
            }
        }
        return .visitChildren
    }

    func isProtocol(_ name: String?) -> Bool {
        guard let name else { return false }
        return declarations.protocols[name] != nil
    }

    /// Arguments paired with parameters by label, in order; trailing
    /// closures go to the remaining closure parameters.
    func match(_ node: FunctionCallExprSyntax, _ params: [PureParam]) -> [(ExprSyntax, PureParam)] {
        var out: [(ExprSyntax, PureParam)] = []
        var next = 0
        for arg in node.arguments {
            let label = arg.label?.text
            guard let i = params[next...].firstIndex(where: { $0.label == label }) else { continue }
            out.append((arg.expression, params[i]))
            next = i + 1
        }
        var trailing: [ExprSyntax] = []
        if let t = node.trailingClosure { trailing.append(ExprSyntax(t)) }
        for t in node.additionalTrailingClosures { trailing.append(ExprSyntax(t.closure)) }
        for t in trailing {
            guard next < params.count,
                  let i = params[next...].firstIndex(where: { $0.closure }) else { break }
            out.append((t, params[i]))
            next = i + 1
        }
        return out
    }

    func report(_ node: some SyntaxProtocol, _ e: Effect, callee: String, passed: String?) {
        if allow.contains(e.code) || allow.contains(e.what) { return }
        let what = passed.map { "\($0), which uses \(e.what)" } ?? e.what
        findings.append((node.positionAfterSkippingLeadingTrivia, e.code,
                         "\(callee) is pure, but is passed \(what); \(purityReasons[e.code] ?? ""), or pass a pure one"))
    }

    func checkFunctionValue(_ arg: ExprSyntax, callee: String, ctx: Context) {
        let r = ctx.resolver
        if let closure = arg.as(ClosureExprSyntax.self) {
            let locals = r.locals.union(Resolver.locals(parameters: nil, body: closure))
            let v = PurityChecker(subject: "", resolver: Resolver(declarations: declarations, typePath: r.typePath, locals: locals),
                                  allow: allow, mode: .infer)
            v.walk(closure)
            if let e = v.effects.first { report(arg, e, callee: callee, passed: "a closure") }
            return
        }
        if let ref = arg.as(DeclReferenceExprSyntax.self) {
            let name = ref.baseName.text
            guard let key = r.resolveFree(name), let e = declarations.effects[key] else { return }
            report(arg, e, callee: callee, passed: name)
            return
        }
        if let m = arg.as(MemberAccessExprSyntax.self), let base = m.base {
            let name = m.declName.baseName.text
            let rawBase = Resolver.stripQualifier(base.trimmedDescription)
            if name == "init", !r.shadowed(rawBase) {
                let target = r.resolveType(rawBase)
                if let code = PurityChecker.callNames[target] {
                    report(arg, Effect(code: code, what: "\(rawBase).init"), callee: callee, passed: nil)
                    return
                }
            }
            if let key = r.resolveMember(base, name, value: false), let e = declarations.effects[key] {
                report(arg, e, callee: callee, passed: m.trimmedDescription)
            }
        }
    }

    func checkConstructed(_ arg: ExprSyntax, protocolName: String, callee: String, ctx: Context) {
        guard let call = arg.as(FunctionCallExprSyntax.self) else { return }
        var typeName: String?
        if let ref = call.calledExpression.as(DeclReferenceExprSyntax.self) {
            typeName = ref.baseName.text
        } else if let m = call.calledExpression.as(MemberAccessExprSyntax.self), m.declName.baseName.text == "init",
                  let base = m.base {
            typeName = base.trimmedDescription
        }
        guard let raw = typeName else { return }
        let type = ctx.resolver.resolveType(raw)
        guard declarations.types.contains(type) else { return }
        for req in declarations.protocols[protocolName] ?? [] {
            if let e = declarations.effects["\(type).\(req)"] {
                report(arg, e, callee: callee, passed: "\(raw) (its \(req) method)")
                return
            }
        }
    }
}
