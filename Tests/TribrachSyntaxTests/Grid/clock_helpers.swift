// Helpers for clock.swift in a second file of the same module. Not compiled.
import Foundation

// Reads the clock; unmarked.
func todayElsewhere() -> Date { Date() }

// Pure, and marked, so calling it is fine.
//tribrach:pure
func midnight(_ t: Date) -> Date { Calendar(identifier: .gregorian).startOfDay(for: t) }
