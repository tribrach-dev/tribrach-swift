/// One `//tribrach:` directive read from a comment line.
///
/// The grammar is shared by every Tribrach instrument and pinned by the core
/// conformance cases (`tests/conformance/annotations.json`):
///
///     //tribrach:link <LeanName>
///     //tribrach:pure
///     //tribrach:stamp <16 lowercase hex digits>
///     //tribrach:step lock|read|write|unlock
///     //tribrach:guard <LeanName>
///     //tribrach:exempt <LeanName>
///
/// A directive has no space after the `//`; with a space it is prose.
public enum Directive: Equatable, Sendable {
    case link(lean: String)
    case pure
    case stamp(String)
    /// One step of a kernel's shell (core Tribrach.Kernel).
    case step(String)
    /// The function returns data the named rule governs: every caller must
    /// reach a function linked to it (core tests/conformance/guards.json).
    case `guard`(lean: String)
    /// A caller that skips the named rule on purpose.
    case exempt(lean: String)
    case problem(Problem)

    /// Why a directive couldn't be read; the values are the conformance names.
    public enum Problem: String, Equatable, Sendable {
        case missingArgument = "missing-argument"
        case extraArgument = "extra-argument"
        case badStamp = "bad-stamp"
        case badStep = "bad-step"
        case unknownDirective = "unknown-directive"
    }

    /// The steps of a kernel's shell a host function may perform.
    public static let steps: Set<String> = ["lock", "read", "write", "unlock"]

    /// Whether a string is a well-formed stamp: 16 lowercase hex digits.
    public static func isStamp(_ s: String) -> Bool {
        s.utf8.count == 16 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// Split on runs of spaces and tabs, keeping «...» groups whole.
    static func splitArguments(_ s: String) -> [String] {
        var args: [String] = []
        var current = ""
        var quoted = false
        for ch in s {
            if ch == "«" { quoted = true }
            if ch == "»" { quoted = false }
            if (ch == " " || ch == "\t") && !quoted {
                if !current.isEmpty { args.append(current); current = "" }
                continue
            }
            current.append(ch)
        }
        if !current.isEmpty { args.append(current) }
        return args
    }

    /// Read one comment line, including its `//` marker. Returns nil when the
    /// line isn't a directive.
    public static func parse(_ line: String) -> Directive? {
        guard line.hasPrefix("//") else { return nil }
        let body = line.dropFirst(2)
        let prefix = "tribrach:"
        guard body.hasPrefix(prefix) else { return nil }
        var rest = String(body.dropFirst(prefix.count))
        while let last = rest.last, last == " " || last == "\t" { rest.removeLast() }
        guard let first = rest.first, first != " ", first != "\t" else {
            return .problem(.unknownDirective)
        }
        let words = splitArguments(rest)
        let name = words[0]
        let args = Array(words.dropFirst())
        let arity: [String: Int] = ["link": 1, "pure": 0, "stamp": 1, "step": 1, "guard": 1, "exempt": 1]
        guard let n = arity[name] else { return .problem(.unknownDirective) }
        if args.count < n { return .problem(.missingArgument) }
        if args.count > n { return .problem(.extraArgument) }
        switch name {
        case "link": return .link(lean: args[0])
        case "stamp": return isStamp(args[0]) ? .stamp(args[0]) : .problem(.badStamp)
        case "step": return steps.contains(args[0]) ? .step(args[0]) : .problem(.badStep)
        case "guard": return .`guard`(lean: args[0])
        case "exempt": return .exempt(lean: args[0])
        default: return .pure
        }
    }
}
