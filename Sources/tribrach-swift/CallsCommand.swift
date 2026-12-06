import Foundation
import TribrachCore
import TribrachSyntax

/// `tribrach-swift calls [--out PATH] [--check] PATHS...`: core's
/// tribrach.calls.v1 call graph for the Swift files under PATHS (one module),
/// written to PATH or standard output. With --check it also applies core's
/// every-path rule and exits 1 when a path that reads guarded data skips it.
func callsMain(_ args: [String]) -> Never {
    var out: String?
    var check = false
    var paths: [String] = []
    var rest = args
    while !rest.isEmpty {
        let a = rest.removeFirst()
        switch a {
        case "--out":
            guard !rest.isEmpty else { fail(usage) }
            out = rest.removeFirst()
        case "--check":
            check = true
        default:
            paths.append(a)
        }
    }
    if paths.isEmpty { paths = ["."] }
    var files: [(path: String, source: String)] = []
    for path in Check.swiftFiles(paths) {
        guard let source = try? String(contentsOfFile: path, encoding: .utf8) else {
            fail("tribrach-swift: can't read \(path)")
        }
        files.append((path: path.hasPrefix("./") ? String(path.dropFirst(2)) : path, source: source))
    }
    let doc = Calls.extract(files)
    let text = doc.description + "\n"
    if let out {
        guard FileManager.default.createFile(atPath: out, contents: Data(text.utf8)) else {
            fail("tribrach-swift: can't write \(out)")
        }
    } else if !check {
        print(text, terminator: "")
    }
    guard check else { exit(0) }

    var place: [String: String] = [:]
    for f in doc.object?["functions"]?.array ?? [] {
        if let id = f.object?["id"]?.string, let file = f.object?["file"]?.string,
           case let .number(line)? = f.object?["line"] {
            place[id] = "\(file):\(Int(line))"
        }
    }
    func w(_ id: String?) -> String {
        guard let id else { return "" }
        return place[id].map { "\(id) (\($0))" } ?? id
    }
    var clean = true
    for f in Guards.check(calls: doc) {
        let lean = f.lean ?? ""
        switch f.code {
        case "unguarded":
            clean = false
            print("TRS0501 \(w(f.caller)) reads \(w(f.source)) (guard \(lean)) without reaching a function linked to \(lean); fix: apply the shared check on this path, or mark it //tribrach:exempt \(lean) and say why")
        case "no-predicate":
            clean = false
            print("TRS0502 a guard names \(lean) but no function links it; fix: mark the function that applies the rule //tribrach:link \(lean)")
        case "exempt-unused":
            print("warning: TRS0503 \(w(f.caller)) is exempt from \(lean) but reads nothing it guards; fix: remove the //tribrach:exempt line")
        case "not-followed":
            print("note: TRS0504 \(w(f.caller)) has \(f.count ?? 0) call(s) the extractor couldn't follow; one may apply the check")
        case "bad-annotation":
            clean = false
            print("TRS0505 \(w(f.function)): //\(f.text ?? "") can't be read (\(f.error ?? "")); fix: //tribrach:guard, link or exempt with one Lean name")
        default:
            clean = false
            print("TRS0505 two functions have the id \(f.function ?? ""); fix: report it (an extractor bug)")
        }
    }
    if clean {
        print("ok: every path that reads guarded data applies its rule (\(place.count) functions)")
    }
    exit(clean ? 0 : 1)
}
