// The "one rule, every path" row of the stress grid (TRS0501): every
// function that reads data guarded by Access.visible must apply that rule.
// The source is Registry.servers; the rule is visible. Markers as in
// clock.swift, except that `calls --check` reports a whole function, so a
// caught case's marker is on its func line.
//
// The check is reachability through static calls: a function passes if it
// reaches the rule's linked function at all, not on every path.
import Foundation

struct Registry {
    var all: [String]

    //tribrach:guard Access.visible
    func servers() -> [String] { all }
}

struct Caller {
    var grant: [String: Bool]
    var pin: [String: Bool]
    var admin: Bool
}

//tribrach:link Access.visible
func visible(_ granted: Bool, _ pinned: Bool) -> Bool { granted && pinned }

func canSee(_ c: Caller, _ name: String) -> Bool { visible(c.grant[name] ?? false, c.pin[name] ?? false) }

func filter(_ c: Caller, _ names: [String]) -> [String] { names.filter { canSee(c, $0) } }

// grid: forgets the rule
func count(_ r: Registry) -> Int { r.servers().count } // expect: TRS0501

// grid: forgets the rule (clean twin)
func countVisible(_ r: Registry, _ c: Caller) -> Int { filter(c, r.servers()).count }

// grid: inside a closure
func lazy(_ r: Registry) -> () -> [String] { // expect: TRS0501
    { r.servers() }
}

// grid: in a task
func prefetch(_ r: Registry, _ out: @escaping ([String]) -> Void) { // expect: TRS0501
    Task { out(r.servers()) }
}

// grid: early return skips the rule on one path
func list(_ r: Registry, _ c: Caller) -> [String] {
    if c.admin {
        return r.servers() // gap: one path skips the rule; the check is reachability, not every path
    }
    return filter(c, r.servers())
}

// grid: early return (clean twin)
//
// An admin bypass the owner decided on is written as its own exempt
// function, so the decision is visible.
func listAll(_ r: Registry, _ c: Caller) -> [String] {
    if c.admin { return adminList(r) }
    return filter(c, r.servers())
}

//tribrach:exempt Access.visible
func adminList(_ r: Registry) -> [String] { r.servers() }

// grid: the rule's answer is ignored
func ignored(_ r: Registry, _ c: Caller) -> [String] {
    _ = canSee(c, "any")
    return r.servers() // gap: the rule is called but its answer isn't used
}

// grid: method value
func viaValue(_ r: Registry) -> [String] {
    let f = r.servers
    return f() // gap: a method value is called, not Registry.servers itself
}

protocol Lister { func servers() -> [String] }

extension Registry: Lister {}

// grid: protocol
func viaIface(_ l: Lister) -> [String] { l.servers() } // expect: TRS0501

// grid: protocol, at the call site
func viaIfaceRegistry(_ r: Registry) -> [String] {
    viaIface(r) // trusted: the read is reported in viaIface
}
