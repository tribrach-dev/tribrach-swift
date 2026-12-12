// The concurrency row of the purity checker's stress grid (TRS0305).
// Markers as in clock.swift. Function names mirror tribrach-go's grid.
import Foundation

// grid: task
//tribrach:pure
func spawn(_ n: Int) -> Int {
    Task {} // expect: TRS0305
    return n
}

// grid: await
//tribrach:pure
func next(_ it: inout AsyncStream<Int>.Iterator) async -> Int? { // expect: TRS0305
    await it.next() // expect: TRS0305
}

// grid: stream value (clean twin)
//tribrach:pure
func capOf(_ s: [Int]) -> Int { s.capacity }

// grid: dispatch group
//tribrach:pure
func waitAll() -> Int {
    DispatchGroup().wait() // expect: TRS0305
    return 0
}

// grid: dispatch group passed in
//tribrach:pure
func wait(_ group: DispatchGroup) -> Int {
    group.wait() // gap: a DispatchGroup passed in isn't matched by name
    return 0
}

// grid: task cancellation
//tribrach:pure
func cancelled() -> Bool {
    Task.isCancelled // gap: Task.isCancelled reads the current task
}

protocol Deadline { func remaining() -> Double? }

// grid: deadline
//tribrach:pure
func hasDeadline(_ d: Deadline) -> Bool {
    d.remaining() != nil // trusted: a protocol method; the value's type isn't known
}

func currentDeadline() -> Deadline { NoDeadline() }

struct NoDeadline: Deadline {
    func remaining() -> Double? { nil }
}

// grid: deadline, at the call site
func hasDeadlineNow() -> Bool {
    hasDeadline(currentDeadline()) // trusted: currentDeadline returns a protocol
}
