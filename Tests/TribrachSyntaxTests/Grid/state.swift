// The shared-state row of the purity checker's stress grid (TRS0304).
// Markers as in clock.swift. Function names mirror tribrach-go's grid.
import Foundation

var total = 0

let rates = ["standard": 3]

let fee = 2

// grid: global variable write
//tribrach:pure
func add(_ n: Int) -> Int {
    total += n // expect: TRS0304
    return n
}

// grid: global variable read
//tribrach:pure
func currentTotal() -> Int {
    total // expect: TRS0304
}

// grid: constant (clean twin)
//tribrach:pure
func withFee(_ n: Int) -> Int { n + fee }

// grid: read-only lookup table
//
// Swift can declare the table constant (let), so this is quiet: Go's
// false alarm here doesn't arise.
//tribrach:pure
func rate(_ kind: String) -> Int { rates[kind] ?? 0 }

// grid: table passed in (clean twin)
//tribrach:pure
func rateIn(_ table: [String: Int], _ kind: String) -> Int { table[kind] ?? 0 }

// grid: write through an inout parameter
//
// The caller's variable changes when the function returns.
//tribrach:pure
func reset(_ n: inout Int) -> Int {
    n = 0 // gap: writing back through an inout parameter
    return 0
}

// grid: write through an inout parameter (clean twin)
//tribrach:pure
func reset2(_ n: Int) -> Int { 0 * n }

// grid: write to an array parameter (clean twin)
//
// Arrays are values: the write changes a local copy, not the caller's.
//tribrach:pure
func zero(_ xs: [Int]) -> [Int] {
    var ys = xs
    for i in ys.indices { ys[i] = 0 }
    return ys
}

class Box {
    var value: Int
    init(_ value: Int) { self.value = value }
}

// grid: write to a class instance parameter
//tribrach:pure
func zeroBox(_ b: Box) -> Int {
    b.value = 0 // gap: a class instance is shared with the caller
    return 0
}

// grid: unmarked helper that writes state
//tribrach:pure
func addVia(_ n: Int) -> Int {
    bump(n) // expect: TRS0307
}

func bump(_ n: Int) -> Int { total += n; return total }

enum Counter {
    static var count = 0
    static let start = 0
}

// grid: static variable
//tribrach:pure
func counted() -> Int {
    Counter.count // expect: TRS0304
}

// grid: static constant (clean twin)
//tribrach:pure
func started() -> Int { Counter.start }

var limits = ["standard": 10]

// allLimits hands the table out, so anyone may change it.
func allLimits() -> [String: Int] { limits }

// grid: table that escapes
//tribrach:pure
func limit(_ kind: String) -> Int {
    limits[kind] ?? 0 // expect: TRS0304
}

let codes: [UInt8] = [97, 98, 99, 100]

// grid: array table (clean twin)
//tribrach:pure
func code(_ i: Int) -> UInt8 { codes[i % 4] }

// grid: standard library constant (clean twin)
//tribrach:pure
func capped(_ n: Int) -> Int { min(n, Int.max - 1) }

let one = Box(1)

// grid: shared class instance constant
//tribrach:pure
func isOne(_ n: Int) -> Bool {
    n == one.value // gap: a let holding a class instance can still be changed through it
}
