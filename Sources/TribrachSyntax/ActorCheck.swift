import SwiftSyntax

/// TRS0309 (prototype): an actor method that reads a stored property,
/// awaits, then writes it, with no check of it after the await. The actor
/// runs other calls during the await, so the write may act on a value that
/// has changed. No data race is involved, so the compiler accepts it.
///
/// By syntax and in source order: reads are the property's name (or
/// `self.name`); a check is a read in a `guard`, `if` or `while` condition;
/// writes are assignments, compound assignments and common mutating calls.
/// Helper methods, extensions and `@MainActor` classes aren't followed.
final class ActorCheck: SyntaxVisitor {
    static let mutating: Set<String> = [
        "append", "insert", "remove", "removeAll", "removeFirst", "removeLast", "removeValue",
        "updateValue", "merge", "formUnion", "subtract", "formIntersection", "sort", "reverse",
        "popLast", "swapAt",
    ]

    var findings: [(AbsolutePosition, String)] = []

    override func visit(_ node: ActorDeclSyntax) -> SyntaxVisitorContinueKind {
        var stored = Set<String>()
        for m in node.memberBlock.members {
            guard let v = m.decl.as(VariableDeclSyntax.self), v.bindingSpecifier.tokenKind == .keyword(.var),
                  !v.modifiers.contains(where: { $0.name.tokenKind == .keyword(.static) }) else { continue }
            for b in v.bindings where b.accessorBlock == nil {
                if let name = b.pattern.as(IdentifierPatternSyntax.self)?.identifier.text { stored.insert(name) }
            }
        }
        for m in node.memberBlock.members {
            guard let fn = m.decl.as(FunctionDeclSyntax.self), let body = fn.body,
                  fn.signature.effectSpecifiers?.asyncSpecifier != nil else { continue }
            let locals = Resolver.locals(parameters: fn.signature.parameterClause.parameters, body: body)
            let events = Events(properties: stored.subtracting(locals))
            events.walk(body)
            check(fn.name.text, events.list)
        }
        return .skipChildren
    }

    func check(_ fn: String, _ list: [Events.Event]) {
        let ordered = list.sorted { $0.pos < $1.pos }
        var flagged = Set<String>()
        for (i, e) in ordered.enumerated() {
            guard case let .write(name) = e.kind, !flagged.contains(name) else { continue }
            let before = ordered[..<i]
            guard let lastAwait = before.lastIndex(where: { $0.kind == .await }) else { continue }
            let readBefore = before[..<lastAwait].contains { $0.kind == .read(name) || $0.kind == .check(name) }
            let checkedAfter = before[(lastAwait + 1)...].contains { $0.kind == .check(name) }
            if readBefore && !checkedAfter {
                flagged.insert(name)
                findings.append((e.pos, "\(fn) reads \(name) before an await and writes it after without checking it again; other calls run during the await and can change \(name): check it again after the await, or read and write it with no await between"))
            }
        }
    }

    /// Reads, checks, writes and awaits in one method body, closures left out.
    final class Events: SyntaxVisitor {
        enum Kind: Equatable { case read(String), check(String), write(String), await }
        struct Event { var kind: Kind; var pos: AbsolutePosition }

        let properties: Set<String>
        var list: [Event] = []
        private var writeTargets = Set<SyntaxIdentifier>()

        init(properties: Set<String>) {
            self.properties = properties
            super.init(viewMode: .sourceAccurate)
        }

        /// The property an expression names: `x`, `self.x`, or `x[...]`.
        func property(_ e: ExprSyntax) -> (String, Syntax)? {
            if let r = e.as(DeclReferenceExprSyntax.self), properties.contains(r.baseName.text) {
                return (r.baseName.text, Syntax(r))
            }
            if let m = e.as(MemberAccessExprSyntax.self), m.base?.trimmedDescription == "self",
               properties.contains(m.declName.baseName.text) {
                return (m.declName.baseName.text, Syntax(m.declName))
            }
            if let s = e.as(SubscriptCallExprSyntax.self) { return property(s.calledExpression) }
            return nil
        }

        func inCondition(_ node: some SyntaxProtocol) -> Bool {
            var current = node.parent
            while let p = current {
                if p.is(ConditionElementListSyntax.self) { return true }
                if p.is(CodeBlockSyntax.self) || p.is(ClosureExprSyntax.self) { return false }
                current = p.parent
            }
            return false
        }

        override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
        override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

        override func visit(_ node: AwaitExprSyntax) -> SyntaxVisitorContinueKind {
            // After its operand: the suspension ends where the expression does.
            list.append(Event(kind: .await, pos: node.endPositionBeforeTrailingTrivia))
            return .visitChildren
        }

        override func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
            let parts = Array(node.elements)
            for (i, op) in parts.enumerated() where i > 0 {
                let plain = op.is(AssignmentExprSyntax.self)
                let compound = op.as(BinaryOperatorExprSyntax.self).map { o in
                    let t = o.operator.text
                    return t.count >= 2 && t.hasSuffix("=") && !["==", "!=", "<=", ">=", "==="].contains(t)
                } ?? false
                guard plain || compound, let (name, target) = property(parts[i - 1]) else { continue }
                // A compound assignment reads first, but that read checks nothing.
                if plain { writeTargets.insert(target.id) }
                list.append(Event(kind: .write(name), pos: op.positionAfterSkippingLeadingTrivia))
            }
            return .visitChildren
        }

        override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            if let m = node.calledExpression.as(MemberAccessExprSyntax.self), let base = m.base,
               ActorCheck.mutating.contains(m.declName.baseName.text), let (name, _) = property(base) {
                list.append(Event(kind: .write(name), pos: node.positionAfterSkippingLeadingTrivia))
            }
            return .visitChildren
        }

        override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
            let name = node.baseName.text
            guard properties.contains(name), !writeTargets.contains(node.id) else { return .visitChildren }
            if let m = node.parent?.as(MemberAccessExprSyntax.self), m.declName.id == node.id,
               m.base?.trimmedDescription != "self" { return .visitChildren }
            let kind: Kind = inCondition(node) ? .check(name) : .read(name)
            list.append(Event(kind: kind, pos: node.positionAfterSkippingLeadingTrivia))
            return .visitChildren
        }
    }
}
