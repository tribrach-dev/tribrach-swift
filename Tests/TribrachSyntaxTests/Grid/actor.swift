// The actor row of the stress grid (TRS0309, a prototype rule): an actor
// method that reads its state, awaits, then writes that state without
// checking it again. Other calls run during the await, so the write can
// act on a value that has changed. There is no data race, so the compiler
// accepts all of these. Markers as in clock.swift; a caught case's marker
// is on the write.
import Foundation

actor Account {
    var balance = 100
    var items: [String] = []
    let limit = 3

    func approve() async {}
    func audit() async {}

    // grid: check, await, write
    func withdraw(_ n: Int) async -> Bool {
        guard balance >= n else { return false }
        await approve()
        balance -= n // expect: TRS0309
        return true
    }

    // grid: await, then check and write (clean twin)
    func withdrawAfter(_ n: Int) async -> Bool {
        await approve()
        guard balance >= n else { return false }
        balance -= n
        return true
    }

    // grid: check before and after the await (clean twin)
    func withdrawTwice(_ n: Int) async -> Bool {
        guard balance >= n else { return false }
        await approve()
        guard balance >= n else { return false }
        balance -= n
        return true
    }

    // grid: read into a local, await, write from it
    func addInterest(_ rate: Int) async {
        let current = balance
        await audit()
        balance = current + current * rate / 100 // expect: TRS0309
    }

    // grid: several awaits, gap after the check
    func withdrawLate(_ n: Int) async -> Bool {
        await approve()
        guard balance >= n else { return false }
        await audit()
        balance -= n // expect: TRS0309
        return true
    }

    // grid: check, await, mutating call
    func add(_ item: String) async -> Bool {
        guard items.count < limit else { return false }
        await approve()
        items.append(item) // expect: TRS0309
        return true
    }

    // grid: check, await, write through self
    func withdrawSelf(_ n: Int) async -> Bool {
        guard self.balance >= n else { return false }
        await approve()
        self.balance -= n // expect: TRS0309
        return true
    }

    // grid: write before the await, undone after
    //
    // The balance is below zero while other calls run during the await.
    func withdrawRefund(_ n: Int) async -> Bool {
        balance -= n
        await approve() // gap: the rule is broken while other calls run during the await
        guard balance >= 0 else {
            balance += n
            return false
        }
        return true
    }

    func covers(_ n: Int) -> Bool { balance >= n }

    // grid: check inside a helper
    func withdrawHelper(_ n: Int) async -> Bool {
        guard covers(n) else { return false }
        await approve()
        balance -= n // gap: the check is in a helper method, so it isn't seen as a read
        return true
    }

    func debit(_ n: Int) { balance -= n }

    // grid: write inside a helper
    func withdrawDebit(_ n: Int) async -> Bool {
        guard balance >= n else { return false }
        await approve()
        debit(n) // gap: the write is in a helper method
        return true
    }

    // grid: read for logging, then overwrite
    func reset() async {
        print("closing at \(balance)")
        await audit()
        balance = 0 // false-alarm: TRS0309 the write doesn't depend on what was read
    }

    // grid: no await (clean twin)
    func withdrawNow(_ n: Int) -> Bool {
        guard balance >= n else { return false }
        balance -= n
        return true
    }

    // grid: a local with the property's name (clean twin)
    func shadowed(_ n: Int) async -> Int {
        var balance = n
        guard balance > 0 else { return 0 }
        await approve()
        balance -= 1
        return balance
    }
}

extension Account {
    // grid: method in an extension
    func withdrawExt(_ n: Int) async -> Bool {
        guard balance >= n else { return false }
        await approve()
        balance -= n // gap: an extension's methods aren't read as the actor's
        return true
    }
}

@MainActor
class Wallet {
    var balance = 100

    func approve() async {}

    // grid: main-actor class
    func withdraw(_ n: Int) async -> Bool {
        guard balance >= n else { return false }
        await approve()
        balance -= n // gap: a @MainActor class is reentrant at awaits too
        return true
    }
}
