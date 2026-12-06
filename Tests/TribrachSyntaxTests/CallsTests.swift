import Foundation
import TribrachCore
import TribrachSyntax
import XCTest

/// `tribrach-swift calls` on a small catalogue: every path that reads the
/// entries applies the trust rule; then one path forgets it.
final class CallsTests: XCTestCase {
    let trust = """
    /// One catalogue entry.
    struct Entry {
        var pinned: Bool
        var checksumMatched: Bool
    }

    /// Pinned to a release tag and checksum matched.
    //tribrach:link CatalogTrust.trusted
    func trusted(_ e: Entry) -> Bool {
        e.pinned && e.checksumMatched
    }
    """

    let catalog = """
    struct Catalog {
        private var all: [Entry]

        init(_ entries: [Entry]) {
            all = entries
        }

        /// Every entry, trusted or not.
        //tribrach:guard CatalogTrust.trusted
        func entries() -> [Entry] { all }

        /// The entries a client may download.
        func downloadable() -> [Entry] {
            entries().filter { trusted($0) }
        }

        /// Counting reveals nothing an entry holds.
        //tribrach:exempt CatalogTrust.trusted
        func count() -> Int { self.entries().count }
    }

    func search(_ c: Catalog) -> [Entry] {
        c.downloadable()
    }
    """

    func graph(_ catalog: String) -> JSONValue {
        Calls.extract([(path: "Sources/Shop/Catalog.swift", source: catalog), (path: "Sources/Shop/Trust.swift", source: trust)])
    }

    func function(_ doc: JSONValue, _ suffix: String) throws -> [String: JSONValue] {
        let all = doc.object?["functions"]?.array ?? []
        return try XCTUnwrap(all.compactMap(\.object).first { ($0["id"]?.string ?? "").hasSuffix(suffix) }, suffix)
    }

    func calls(_ f: [String: JSONValue]) -> [String] { (f["calls"]?.array ?? []).compactMap(\.string) }

    func testGraph() throws {
        let doc = graph(catalog)
        XCTAssertEqual(doc.object?["format"], .string("tribrach.calls.v1"))
        XCTAssertEqual(doc.object?["language"], .string("swift"))
        XCTAssertEqual(doc.object?["precision"], .string("static-calls"))
        let entries = try function(doc, "#Catalog.entries()")
        XCTAssertEqual(entries["id"], .string("Sources/Shop/Catalog.swift#Catalog.entries()"))
        XCTAssertEqual(entries["line"], .number(10))
        XCTAssertEqual(entries["annotations"], .array([.object(["line": .number(9), "text": .string("tribrach:guard CatalogTrust.trusted")])]))
        XCTAssertEqual(calls(try function(doc, "#Catalog.downloadable()")),
                       ["Sources/Shop/Catalog.swift#Catalog.entries()", "Sources/Shop/Trust.swift#trusted(_:)"])
        XCTAssertEqual(calls(try function(doc, "#Catalog.count()")), ["Sources/Shop/Catalog.swift#Catalog.entries()"])
        XCTAssertEqual(calls(try function(doc, "#search(_:)")), ["Sources/Shop/Catalog.swift#Catalog.downloadable()"])
        _ = try function(doc, "#Catalog.init(_:)")
    }

    func testEveryPathAppliesTheRule() {
        XCTAssertEqual(Guards.check(calls: graph(catalog)), [])
    }

    func testOnePathForgets() {
        let forgets = catalog.replacingOccurrences(of: "entries().filter { trusted($0) }", with: "entries()")
        XCTAssertNotEqual(forgets, catalog)
        XCTAssertEqual(Guards.check(calls: graph(forgets)), [
            Guards.Finding(code: "unguarded", caller: "Sources/Shop/Catalog.swift#Catalog.downloadable()",
                           source: "Sources/Shop/Catalog.swift#Catalog.entries()", lean: "CatalogTrust.trusted"),
        ])
    }

    func testAnExemptionThatExcusesNothing() {
        let extra = catalog + """

        //tribrach:exempt CatalogTrust.trusted
        func health() -> Bool { true }
        """
        XCTAssertEqual(Guards.check(calls: graph(extra)).map(\.code), ["exempt-unused"])
    }

    func testCallsThroughValuesAreUnresolved() throws {
        let src = """
        func run(_ check: (Int) -> Bool) -> Bool {
            check(1)
        }
        """
        let doc = Calls.extract([(path: "a.swift", source: src)])
        let u = doc.object?["unresolved"]?.array ?? []
        XCTAssertEqual(u.count, 1)
        XCTAssertEqual(u.first?.object?["from"], .string("a.swift#run(_:)"))
        XCTAssertEqual(u.first?.object?["reason"], .string("call through a value"))
    }

    func testOverloadsByLabels() throws {
        let src = """
        func load(id: Int) -> Int { id }
        func load(name: String) -> Int { 0 }
        func use() -> Int { load(id: 1) }
        """
        let doc = Calls.extract([(path: "a.swift", source: src)])
        XCTAssertEqual(calls(try function(doc, "#use()")), ["a.swift#load(id:)"])
        XCTAssertEqual(Guards.check(calls: doc).filter { $0.code == "duplicate-id" }, [])
    }
}
