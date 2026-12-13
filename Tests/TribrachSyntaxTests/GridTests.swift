import Foundation
import TribrachCore
import TribrachSyntax
import XCTest

/// The purity checker's stress grid: one row per rule, one case per way of
/// reaching the effect. The files in Grid/ aren't compiled; their line
/// markers (expect:, false-alarm:, gap:, trusted:) are the answer key. See
/// GRID.md.
final class GridTests: XCTestCase {
    func testClockRow() throws { try checkRow(["clock.swift", "clock_helpers.swift"]) }
    func testRandomRow() throws { try checkRow(["random.swift"]) }
    func testIORow() throws { try checkRow(["io.swift"]) }
    func testStateRow() throws { try checkRow(["state.swift"]) }
    func testConcurrencyRow() throws { try checkRow(["concurrency.swift"]) }
    func testOrderRow() throws { try checkRow(["order.swift"]) }
    func testActorRow() throws { try checkRow(["actor.swift"]) }
    func testGuardRow() throws { try checkRow(["guard.swift"], everyPath: true) }

    /// `calls --check` findings as the CLI codes them, at the caller's line.
    /// Notes (TRS0504, calls not followed) aren't part of the grid.
    static let guardCodes = ["unguarded": "TRS0501", "no-predicate": "TRS0502", "exempt-unused": "TRS0503",
                             "bad-annotation": "TRS0505", "duplicate-id": "TRS0505"]

    func checkRow(_ names: [String], everyPath: Bool = false, file: StaticString = #filePath, line: UInt = #line) throws {
        let dir = URL(fileURLWithPath: "\(#filePath)").deletingLastPathComponent().appendingPathComponent("Grid")
        let files = try names.map { name in
            (path: name, source: try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8))
        }
        let declarations = Scanner.declarations(files)
        var guardFindings: [String: [String: String]] = [:]
        if everyPath {
            let doc = Calls.extract(files)
            var place: [String: (String, Int)] = [:]
            for f in doc.object?["functions"]?.array ?? [] {
                if let id = f.object?["id"]?.string, let path = f.object?["file"]?.string,
                   case let .number(n)? = f.object?["line"] {
                    place[id] = (path, Int(n))
                }
            }
            for g in Guards.check(calls: doc) {
                guard let code = Self.guardCodes[g.code], let (path, n) = place[g.caller ?? g.function ?? ""] else { continue }
                guardFindings[path, default: [:]]["\(n) \(code)"] = "\(path):\(n): \(code) \(g.code) \(g.caller ?? "") reads \(g.source ?? "") (guard \(g.lean ?? ""))"
            }
        }
        for f in files {
            let scan = Scanner.scan(path: f.path, source: f.source, declarations: declarations)
            var got: [String: String] = guardFindings[f.path] ?? [:]
            for d in scan.diagnostics { got["\(d.line) \(d.code)"] = d.description }
            var want = Set<String>()
            for (i, text) in f.source.components(separatedBy: "\n").enumerated() {
                if let r = text.range(of: "// expect: ") {
                    // One or more codes: `// expect: TRS0302 TRS0304`.
                    for code in text[r.upperBound...].split(separator: " ") where code.hasPrefix("TRS") {
                        want.insert("\(i + 1) \(code.prefix(7))")
                    }
                } else if let r = text.range(of: "// false-alarm: ") {
                    want.insert("\(i + 1) \(text[r.upperBound...].prefix(7))")
                }
            }
            let unexpected = Set(got.keys).subtracting(want).sorted()
            let missing = want.subtracting(got.keys).sorted()
            XCTAssertEqual(unexpected, [], """
                \(f.path): reported but not marked (if it's a gap that now works, change gap: to expect: and update GRID.md):
                \(unexpected.map { got[$0]! }.joined(separator: "\n"))
                """, file: file, line: line)
            XCTAssertEqual(missing, [], "\(f.path): marked but not reported", file: file, line: line)
        }
    }
}
