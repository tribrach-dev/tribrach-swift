// The dictionary-order row of the purity checker's stress grid (TRS0306).
// Markers as in clock.swift. Function names mirror tribrach-go's maporder.
import Foundation

// grid: iterating a dictionary
//tribrach:pure
func firstEntry(_ m: [String: Int]) -> String {
    for (k, _) in m { return k } // gap: iterating a dictionary directly isn't matched
    return ""
}

// grid: iterating .keys
//tribrach:pure
func firstOf(_ m: [String: Int]) -> String {
    for k in m.keys { return k } // expect: TRS0306
    return ""
}

// grid: order-free result
//
// Summing doesn't depend on order, but the checker can't tell.
//tribrach:pure
func sum(_ m: [String: Int]) -> Int {
    var n = 0
    for v in m.values { n += v } // false-alarm: TRS0306 the result doesn't depend on the order
    return n
}

// grid: first of .keys
//tribrach:pure
func firstKey(_ m: [String: Int]) -> String {
    m.keys.first ?? "" // gap: .first of a dictionary's keys has no order either
}

// grid: sorted keys (clean twin)
//tribrach:pure
func firstSorted(_ m: [String: Int]) -> String { m.keys.sorted().first ?? "" }

// grid: order inside a helper
//tribrach:pure
func firstVia(_ m: [String: Int]) -> String {
    anyKey(m) // expect: TRS0307
}

func anyKey(_ m: [String: Int]) -> String {
    for k in m.keys { return k }
    return ""
}

// grid: sorting after collecting keys
//tribrach:pure
func keys(_ m: [String: Int]) -> [String] {
    var out: [String] = []
    for k in m.keys { out.append(k) } // false-alarm: TRS0306 the keys are sorted before they're used
    return out.sorted()
}

// grid: describing a dictionary
//
// Unlike Go's fmt, Swift describes a dictionary in its hash order.
//tribrach:pure
func show(_ m: [String: Int]) -> String {
    String(describing: m) // gap: a dictionary's description follows hash order
}

// grid: iterating a set
//tribrach:pure
func anyTag(_ tags: Set<String>) -> String {
    for t in tags { return t } // gap: a Set has no order either
    return ""
}
