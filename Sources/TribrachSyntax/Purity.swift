import SwiftSyntax

/// Purity codes and the model-side reason for each.
public let purityReasons: [String: String] = [
    "TRS0301": "the model has no clock: pass the time in as an argument",
    "TRS0302": "the model has no randomness: pass the random value or seed in as an argument",
    "TRS0303": "the model does no I/O: do it in the caller and pass the result in",
    "TRS0304": "the model has no shared mutable state: pass the value in or make it a constant",
    "TRS0305": "the model is sequential: keep async work, tasks and queues in the caller",
    "TRS0306": "the model's lists have one order and dictionary and set iteration has none: iterate over sorted keys",
    "TRS0307": "everything a linked function calls must be pure too: mark it //tribrach:pure or move the call out",
]

/// Checks one body for effects. Swift purity is checked by syntax, so it
/// matches names: the lists below are the common Foundation entry points,
/// and `--allow` silences a code or a name.
///
/// In `.check` mode (a pure function's body) a call to an unmarked function
/// of the scanned files is TRS0307. In `.infer` mode (any other body) it
/// isn't an effect by itself: the callee's own inferred effect is, reported
/// as "X (through callee)".
///
/// Calls through protocol-typed or closure-typed values are trusted here;
/// `CallSiteChecker` checks what is passed to a pure function instead.
final class PurityChecker: SyntaxVisitor {
    enum Mode { case check, infer }

    let subject: String
    let resolver: Resolver
    let allow: Set<String>
    let mode: Mode
    /// The inferred effect of an unmarked function key, and of a global
    /// `let` (by name).
    let effectOf: (String) -> Effect?
    let globalLetEffect: (String) -> Effect?
    var findings: [(AbsolutePosition, String, String)] = []
    var effects: [Effect] = []
    private var seen = Set<String>()

    var declarations: Declarations { resolver.declarations }
    var typePath: String { resolver.typePath }

    init(subject: String, resolver: Resolver, allow: Set<String>, mode: Mode = .check,
         effectOf: @escaping (String) -> Effect?, globalLetEffect: @escaping (String) -> Effect?) {
        self.subject = subject
        self.resolver = resolver
        self.allow = allow
        self.mode = mode
        self.effectOf = effectOf
        self.globalLetEffect = globalLetEffect
        super.init(viewMode: .sourceAccurate)
    }

    /// A checker that reads the effects already inferred in `declarations`.
    convenience init(subject: String, resolver: Resolver, allow: Set<String>, mode: Mode = .check) {
        let d = resolver.declarations
        self.init(subject: subject, resolver: resolver, allow: allow, mode: mode,
                  effectOf: { d.effects[$0] }, globalLetEffect: { d.globalLets[$0] })
    }

    static let callNames: [String: String] = [
        "Date": "TRS0301", "CFAbsoluteTimeGetCurrent": "TRS0301", "mach_absolute_time": "TRS0301",
        "arc4random": "TRS0302", "arc4random_uniform": "TRS0302", "UUID": "TRS0302",
        "SystemRandomNumberGenerator": "TRS0302",
        "print": "TRS0303", "debugPrint": "TRS0303", "dump": "TRS0303", "NSLog": "TRS0303",
        "os_log": "TRS0303", "readLine": "TRS0303", "Logger": "TRS0303", "FileHandle": "TRS0303",
        "URLSession": "TRS0303", "FileManager": "TRS0303", "UserDefaults": "TRS0303",
        "Task": "TRS0305", "DispatchQueue": "TRS0305", "DispatchGroup": "TRS0305",
        "DispatchSemaphore": "TRS0305", "NSLock": "TRS0305", "Thread": "TRS0305",
    ]

    static let memberNames: [String: String] = [
        "Date.now": "TRS0301", "DispatchTime.now": "TRS0301", "ContinuousClock.now": "TRS0301",
        "SuspendingClock.now": "TRS0301", "ProcessInfo.processInfo": "TRS0303",
        "FileManager.default": "TRS0303", "URLSession.shared": "TRS0303", "UserDefaults.standard": "TRS0303",
        "NotificationCenter.default": "TRS0303", "Bundle.main": "TRS0303",
        "DispatchQueue.main": "TRS0305", "DispatchQueue.global": "TRS0305", "Task.detached": "TRS0305",
        "MainActor.run": "TRS0305",
    ]

    /// Members that read the clock whatever they're called on.
    static let anyBaseMembers: [String: String] = [
        "timeIntervalSinceNow": "TRS0301",
    ]

    func flag(_ pos: AbsolutePosition, _ code: String, _ what: String) {
        if allow.contains(code) || allow.contains(what) || seen.contains(code + what) { return }
        seen.insert(code + what)
        effects.append(Effect(code: code, what: what))
        findings.append((pos, code, "\(subject) uses \(what); \(purityReasons[code] ?? "")"))
    }

    /// A use (call or reference) of a function declared in the scanned files.
    func use(_ key: String, at pos: AbsolutePosition) {
        if declarations.pureFunctions.contains(key) { return }
        switch mode {
        case .check:
            flag(pos, "TRS0307", key)
        case .infer:
            if let e = effectOf(key) { flag(pos, e.code, "\(e.what) (through \(key))") }
        }
    }

    /// A name from `callNames`, through a typealias, unless the user declares
    /// a type of that name in an enclosing type.
    func listed(_ name: String) -> (code: String, what: String)? {
        if resolver.shadowed(name) { return nil }
        let target = resolver.resolveType(name)
        guard let code = Self.callNames[target] else { return nil }
        return (code, target == name ? name : "\(target) (as \(name))")
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        let pos = node.positionAfterSkippingLeadingTrivia
        if let ref = node.calledExpression.as(DeclReferenceExprSyntax.self) {
            let name = ref.baseName.text
            if resolver.locals.contains(name) { return .visitChildren }
            if let (code, what) = listed(name) {
                flag(pos, code, what)
            } else if let key = resolver.resolveFree(name) {
                use(key, at: pos)
            }
        } else if let m = node.calledExpression.as(MemberAccessExprSyntax.self) {
            let name = m.declName.baseName.text
            if name == "random" || name == "randomElement" || name == "shuffled" || name == "shuffle" {
                flag(pos, "TRS0302", ".\(name)()")
            } else if let key = resolver.resolveMember(m.base, name, value: true) {
                use(key, at: pos)
            }
        }
        return .visitChildren
    }

    override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
        let name = node.declName.baseName.text
        let pos = node.positionAfterSkippingLeadingTrivia
        guard let base = node.base else {
            // `.now` with the type left to inference.
            if name == "now" { flag(pos, "TRS0301", ".now") }
            return .visitChildren
        }
        if let code = Self.anyBaseMembers[name] {
            flag(pos, code, name)
            return .visitChildren
        }
        let rawBase = base.trimmedDescription
        if Resolver.qualifiers.contains(rawBase) {
            // `Foundation.Date()`: the qualifier doesn't change what's called.
            if Resolver.inCallPosition(node), let (code, what) = listed(name) { flag(pos, code, "\(rawBase).\(what)") }
            return .visitChildren
        }
        let baseType = resolver.resolveType(rawBase)
        let key = "\(baseType).\(name)"
        if let code = Self.memberNames[key], !resolver.shadowed(Resolver.stripQualifier(rawBase)) {
            flag(pos, code, key == "\(rawBase).\(name)" ? key : "\(key) (as \(rawBase).\(name))")
        } else if name == "init", let (code, what) = listed(Resolver.stripQualifier(rawBase)) {
            // `Date.init`, called or passed as a value.
            flag(pos, code, "\(what).init")
        } else if declarations.staticVars.contains(key) {
            flag(pos, "TRS0304", "the static variable \(key)")
        } else if !Resolver.inCallPosition(node), let fn = resolver.resolveMember(base, name, value: false) {
            // `Type.method` or `self.method` used as a function value.
            use(fn, at: pos)
        }
        return .visitChildren
    }

    override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
        if Resolver.isMemberName(node) { return .visitChildren }
        let name = node.baseName.text
        if resolver.locals.contains(name) { return .visitChildren }
        let pos = node.positionAfterSkippingLeadingTrivia
        if declarations.globalVars.contains(name) {
            flag(pos, "TRS0304", "the global variable \(name)")
        } else if let e = globalLetEffect(name) {
            flag(pos, "TRS0304", "the global constant \(name), set once from \(e.what)")
        }
        if !typePath.isEmpty && declarations.staticVars.contains("\(typePath).\(name)") {
            flag(pos, "TRS0304", "the static variable \(typePath).\(name)")
        }
        if !Resolver.inCallPosition(node), let key = resolver.resolveFree(name) {
            // A function of the scanned files used as a value.
            use(key, at: pos)
        }
        return .visitChildren
    }

    override func visit(_ node: AwaitExprSyntax) -> SyntaxVisitorContinueKind {
        flag(node.positionAfterSkippingLeadingTrivia, "TRS0305", "await")
        return .visitChildren
    }

    override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind {
        if let m = node.sequence.as(MemberAccessExprSyntax.self),
           ["keys", "values"].contains(m.declName.baseName.text) {
            flag(node.sequence.positionAfterSkippingLeadingTrivia, "TRS0306", "iteration over .\(m.declName.baseName.text)")
        }
        return .visitChildren
    }
}
