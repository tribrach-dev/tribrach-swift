/// One rule, every path (core `tests/conformance/guards.json` and
/// `calls.json`).
///
/// A function marked `//tribrach:guard X` returns data rule X governs. Every
/// function that calls it directly must reach a function linked to X through
/// the calls it makes, unless it is linked to X itself, is itself a guard
/// for X (a wrapper, whose callers are then checked) or is marked
/// `//tribrach:exempt X`.
public enum Guards {
    /// A function as the checker sees it.
    public struct Function: Equatable, Sendable {
        public var name: String
        public var calls: [String]
        public var links: [String]
        public var guards: [String]
        public var exempt: [String]

        public init(name: String, calls: [String] = [], links: [String] = [], guards: [String] = [], exempt: [String] = []) {
            self.name = name
            self.calls = calls
            self.links = links
            self.guards = guards
            self.exempt = exempt
        }
    }

    /// A finding; `code` is the conformance name.
    public struct Finding: Equatable, Hashable, Sendable {
        public var code: String
        public var caller: String?
        public var source: String?
        public var lean: String?
        public var function: String?
        public var text: String?
        public var error: String?
        public var count: Int?

        public init(code: String, caller: String? = nil, source: String? = nil, lean: String? = nil,
                    function: String? = nil, text: String? = nil, error: String? = nil, count: Int? = nil) {
            self.code = code
            self.caller = caller
            self.source = source
            self.lean = lean
            self.function = function
            self.text = text
            self.error = error
            self.count = count
        }

        /// The finding as the conformance files write it.
        public var json: JSONValue {
            var o: [String: JSONValue] = ["code": .string(code)]
            if let caller { o["caller"] = .string(caller) }
            if let source { o["source"] = .string(source) }
            if let lean { o["lean"] = .string(lean) }
            if let function { o["function"] = .string(function) }
            if let text { o["text"] = .string(text) }
            if let error { o["error"] = .string(error) }
            if let count { o["count"] = .number(Double(count)) }
            return .object(o)
        }

        var sortKey: [String] {
            [code, caller ?? function ?? "", source ?? "", lean ?? "", text ?? ""]
        }
    }

    static func before(_ a: Finding, _ b: Finding) -> Bool {
        a.sortKey.lexicographicallyPrecedes(b.sortKey)
    }

    /// The Lean names reachable from `calls` through linked functions.
    static func reaches(_ by: [String: Function], _ calls: [String]) -> Set<String> {
        var seen = Set<String>()
        var todo = calls
        var out = Set<String>()
        while let n = todo.popLast() {
            guard !seen.contains(n), let f = by[n] else { continue }
            seen.insert(n)
            out.formUnion(f.links)
            todo += f.calls
        }
        return out
    }

    /// guards.json: unguarded, no-predicate and exempt-unused, sorted.
    public static func check(_ functions: [Function]) -> [Finding] {
        var by: [String: Function] = [:]
        for f in functions where by[f.name] == nil { by[f.name] = f }
        let linked = Set(functions.flatMap(\.links))
        var out: [Finding] = Set(functions.flatMap(\.guards)).subtracting(linked).sorted()
            .map { Finding(code: "no-predicate", lean: $0) }
        for c in functions {
            let ok = Set(c.links).union(c.guards).union(c.exempt).union(reaches(by, c.calls))
            var guardedCalled = Set<String>()
            for n in c.calls {
                for x in by[n]?.guards ?? [] {
                    guardedCalled.insert(x)
                    if !ok.contains(x) {
                        out.append(Finding(code: "unguarded", caller: c.name, source: n, lean: x))
                    }
                }
            }
            for x in c.exempt where !guardedCalled.contains(x) {
                out.append(Finding(code: "exempt-unused", caller: c.name, lean: x))
            }
        }
        var unique: [Finding] = []
        var seen = Set<Finding>()
        for f in out where !seen.contains(f) {
            seen.insert(f)
            unique.append(f)
        }
        return unique.sorted(by: before)
    }

    /// calls.json: the findings for one `tribrach.calls.v1` call graph.
    public static func check(calls doc: JSONValue) -> [Finding] {
        var out: [Finding] = []
        var functions: [Function] = []
        var seen = Set<String>()
        for f in doc.object?["functions"]?.array ?? [] {
            let o = f.object ?? [:]
            let id = o["id"]?.string ?? ""
            if seen.contains(id) {
                out.append(Finding(code: "duplicate-id", function: id))
                continue
            }
            seen.insert(id)
            var g = Function(name: id, calls: (o["calls"]?.array ?? []).compactMap(\.string))
            for a in o["annotations"]?.array ?? [] {
                let text = a.object?["text"]?.string ?? ""
                switch Directive.parse("//" + text) {
                case let .problem(p)?:
                    out.append(Finding(code: "bad-annotation", function: id, text: text, error: p.rawValue))
                case let .link(lean)?: g.links.append(lean)
                case let .`guard`(lean)?: g.guards.append(lean)
                case let .exempt(lean)?: g.exempt.append(lean)
                default: break
                }
            }
            functions.append(g)
        }
        let found = check(functions)
        var unresolved: [String: Int] = [:]
        for u in doc.object?["unresolved"]?.array ?? [] {
            if let from = u.object?["from"]?.string { unresolved[from, default: 0] += 1 }
        }
        let callers = Set(found.filter { $0.code == "unguarded" }.compactMap(\.caller)).filter { unresolved[$0] != nil }
        for c in callers.sorted() {
            out.append(Finding(code: "not-followed", caller: c, count: unresolved[c]))
        }
        return (out + found).sorted(by: before)
    }
}
