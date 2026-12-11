import Foundation
import TribrachSyntax
import XCTest

/// The purity checker's stress grid: one row per rule, one case per way of
/// reaching the effect. The files in Grid/ aren't compiled; their line
/// markers (expect:, false-alarm:, gap:) are the answer key. See GRID.md.
final class GridTests: XCTestCase {
    func testClockRow() throws {
        try checkRow(["clock.swift", "clock_helpers.swift"])
    }

    func checkRow(_ names: [String], file: StaticString = #filePath, line: UInt = #line) throws {
        let dir = URL(fileURLWithPath: "\(#filePath)").deletingLastPathComponent().appendingPathComponent("Grid")
        let files = try names.map { name in
            (path: name, source: try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8))
        }
        let declarations = Scanner.declarations(files)
        for f in files {
            let scan = Scanner.scan(path: f.path, source: f.source, declarations: declarations)
            var got: [String: String] = [:]
            for d in scan.diagnostics { got["\(d.line) \(d.code)"] = d.description }
            var want = Set<String>()
            for (i, text) in f.source.components(separatedBy: "\n").enumerated() {
                for marker in ["// expect: ", "// false-alarm: "] {
                    if let r = text.range(of: marker) {
                        want.insert("\(i + 1) \(text[r.upperBound...].prefix(7))")
                    }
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
