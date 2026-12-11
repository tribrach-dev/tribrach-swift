// The randomness row of the purity checker's stress grid (TRS0302).
// Markers as in clock.swift. Function names mirror tribrach-go's grid.
import Foundation

// grid: random in a range
//tribrach:pure
func roll() -> Int {
    Int.random(in: 1...6) // expect: TRS0302
}

// grid: random in a range (clean twin)
//tribrach:pure
func rollGiven(_ r: Int) -> Int { r % 6 + 1 }

// grid: system generator
//tribrach:pure
func rollSystem() -> UInt64 {
    var g = SystemRandomNumberGenerator() // expect: TRS0302
    return g.next() % 6 // false-alarm: TRS0307 g.next is taken for SeededGenerator.next, the one method of that name
}

// grid: seeded generator passed in
//
// A generator built from a seed the caller passes is deterministic.
//tribrach:pure
func rollSeeded(_ g: inout SeededGenerator) -> Int {
    Int.random(in: 1...6, using: &g) // false-alarm: TRS0302 a seeded generator is deterministic, but every .random is listed
}

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

// grid: hash with a random seed
//
// Hasher is seeded randomly per process, so the same input hashes
// differently in each run.
//tribrach:pure
func bucket(_ s: String) -> Int {
    s.hashValue % 16 // gap: hashValue and Hasher are seeded per process
}

// grid: hash with a random seed (clean twin)
//tribrach:pure
func bucketGiven(_ s: String) -> Int {
    s.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) % 16 }
}

// A random value set once, at first use.
let sessionSeed = UInt64.random(in: 0...UInt64.max)

// grid: global constant holding a random value
//tribrach:pure
func token() -> UInt64 {
    sessionSeed ^ 0xff // expect: TRS0304
}

// grid: random source passed in
//tribrach:pure
func tokenFrom<G: RandomNumberGenerator>(_ g: inout G) -> UInt64 {
    g.next() // false-alarm: TRS0307 g.next is taken for SeededGenerator.next, the one method of that name
}

// grid: random source passed at the call site
func newToken() -> UInt64 {
    var g = SystemRandomNumberGenerator()
    return tokenFrom(&g) // gap: a generic RandomNumberGenerator parameter isn't checked at the call site
}
