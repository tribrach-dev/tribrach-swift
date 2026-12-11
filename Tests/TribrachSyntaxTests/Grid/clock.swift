// The clock row of the purity checker's stress grid (TRS0301).
//
// Not compiled: GridTests reads this file and checks it with the scanner.
// Each case is a function marked //tribrach:pure that reaches the clock one
// way (its "column"), next to a clean twin that takes the time as an
// argument instead. The line markers are the answer key:
//
//   - expect: CODE    the checker reports this
//   - gap: why        the checker should report this but doesn't yet; once it
//                     does, GridTests fails until the marker becomes expect:
//   - false-alarm: CODE why   the checker reports this but shouldn't
//   - trusted: why    not reported here by design; checked somewhere else
//   - no marker       clean: the checker must report nothing
//
// The grid: line above each function names the column for GRID.md
// (Scripts/grid-table.py). Function names mirror tribrach-go's grid.
import Foundation

struct Booking {
    var starts: Date
    var ends: Date
}

// grid: direct
//tribrach:pure
func openDirect(_ b: Booking) -> Bool {
    Date() < b.ends // expect: TRS0301
}

// grid: direct (clean twin)
//tribrach:pure
func openGiven(_ b: Booking, now: Date) -> Bool { now < b.ends }

// grid: other clock functions
//tribrach:pure
func elapsed(_ b: Booking) -> TimeInterval {
    Date.now.timeIntervalSince(b.starts) // expect: TRS0301
}

// grid: other clock functions (clean twin)
//tribrach:pure
func elapsedAt(_ b: Booking, now: Date) -> TimeInterval { now.timeIntervalSince(b.starts) }

// grid: property that reads the clock
//tribrach:pure
func untilStart(_ b: Booking) -> TimeInterval {
    b.starts.timeIntervalSinceNow // expect: TRS0301
}

// grid: chained call
//tribrach:pure
func openUTC(_ b: Booking) -> Bool {
    Date().addingTimeInterval(0) < b.ends // expect: TRS0301
}

// grid: implicit member
//tribrach:pure
func openImplicit(_ b: Booking) -> Bool {
    let now: Date = .now // expect: TRS0301
    return now < b.ends
}

// grid: module-qualified name
//tribrach:pure
func openQualified(_ b: Booking) -> Bool {
    Foundation.Date() < b.ends // expect: TRS0301
}

// grid: type alias
typealias Instant = Date

//tribrach:pure
func openAliased(_ b: Booking) -> Bool {
    Instant() < b.ends // expect: TRS0301
}

// grid: closure
//tribrach:pure
func openClosure(_ b: Booking) -> Bool {
    let now = { Date() } // expect: TRS0301
    return now() < b.ends
}

// grid: closure (clean twin)
//tribrach:pure
func openClosureGiven(_ b: Booking, now: Date) -> Bool {
    let before = { (t: Date) in now < t }
    return before(b.ends)
}

// grid: defer
//tribrach:pure
func openDefer(_ b: Booking) -> Bool {
    var open = b.starts < b.ends
    defer { open = open && Date() < b.ends } // expect: TRS0301
    return open
}

// grid: function value
//tribrach:pure
func openViaValue(_ b: Booking) -> Bool {
    let f = Date.init // expect: TRS0301
    return f() < b.ends
}

// grid: function value as argument
//tribrach:pure
func openViaArg(_ b: Booking) -> Bool {
    before(Date.init, b.ends) // expect: TRS0301
}

//tribrach:pure
func before(_ now: () -> Date, _ t: Date) -> Bool { now() < t }

// grid: function value as argument (clean twin)
//tribrach:pure
func openViaArgGiven(_ b: Booking, now: Date) -> Bool {
    before({ now }, b.ends)
}

protocol Clock { func currentTime() -> Date }

// grid: interface
//
// Inside a pure function a protocol method is trusted; every call site is
// checked instead (below).
//tribrach:pure
func openViaIface(_ b: Booking, _ c: Clock) -> Bool {
    c.currentTime() < b.ends // trusted: checked where openViaIface is called
}

struct WallClock: Clock {
    func currentTime() -> Date { Date() }
}

struct FixedClock: Clock {
    let t: Date
    func currentTime() -> Date { t }
}

// grid: interface, at the call site
func checkOut(_ b: Booking) -> Bool {
    openViaIface(b, WallClock()) // expect: TRS0301
}

// grid: interface, at the call site (clean twin)
func checkOutAt(_ b: Booking, at: Date) -> Bool { openViaIface(b, FixedClock(t: at)) }

// grid: interface, unknown value at the call site
//
// The concrete clock isn't known here, so it is trusted; its own callers
// are where it gets decided.
func checkOutWith(_ b: Booking, _ c: Clock) -> Bool {
    openViaIface(b, c) // trusted: the value's type isn't known here
}

// grid: function value, at the call site
func schedule(_ b: Booking) -> Bool {
    before(Date.init, b.ends) // expect: TRS0301
}

// grid: function value, at the call site (clean twin)
func scheduleAt(_ b: Booking, at: Date) -> Bool {
    before({ at }, b.ends)
}

// grid: local closure named like a protocol requirement
//tribrach:pure
func openLocalName(_ b: Booking, now: Date) -> Bool {
    let currentTime = { now }
    return currentTime() < b.ends
}

struct Service {
    let clock: () -> Date

    // grid: struct field function
    //tribrach:pure
    func open(_ b: Booking) -> Bool {
        clock() < b.ends // gap: a stored property holding a function
    }

    func check(_ b: Booking) -> Bool { Date() < b.ends }

    // grid: method via self
    //tribrach:pure
    func openSelf(_ b: Booking) -> Bool {
        self.check(b) // expect: TRS0307
    }

    // grid: method, same type
    //tribrach:pure
    func openSameType(_ b: Booking) -> Bool {
        check(b) // expect: TRS0307
    }
}

extension Booking {
    func isOpenNow() -> Bool { Date() < ends }
}

// grid: method on a value
//tribrach:pure
func openMethod(_ b: Booking) -> Bool {
    b.isOpenNow() // expect: TRS0307
}

// grid: generic helper
//tribrach:pure
func openGeneric(_ b: Booking) -> Bool {
    stampOf(b) < b.ends // expect: TRS0307
}

func stampOf<T>(_: T) -> Date { Date() }

// grid: generic helper (clean twin)
//tribrach:pure
func openGenericGiven(_ b: Booking, now: Date) -> Bool { id(now) < b.ends }

//tribrach:pure
func id<T>(_ x: T) -> T { x }

// grid: unmarked helper, same file
//tribrach:pure
func openHelper(_ b: Booking) -> Bool {
    today() < b.ends // expect: TRS0307
}

func today() -> Date { Date() }

// grid: unmarked helper, other file
//tribrach:pure
func openOtherFile(_ b: Booking) -> Bool {
    todayElsewhere() < b.ends // expect: TRS0307
}

// grid: unmarked helper, other file (clean twin)
//tribrach:pure
func openOtherFileGiven(_ b: Booking, now: Date) -> Bool {
    midnight(now) < b.ends
}

var startedVar = Date()

// grid: global variable set from the clock
//tribrach:pure
func openSinceStart(_ b: Booking) -> Bool {
    startedVar < b.ends // expect: TRS0304
}

let started = Date()

// grid: global constant set from the clock
//tribrach:pure
func openSinceLaunch(_ b: Booking) -> Bool {
    started < b.ends // expect: TRS0304
}

enum Planner {
    struct Date { var day: Int }
}

extension Planner {
    // grid: shadowed name
    //tribrach:pure
    static func firstDay() -> Date {
        Date(day: 1)
    }
}
