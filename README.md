# tribrach-swift

The Swift instrument for [Tribrach](https://github.com/tribrach-dev/tribrach).
Pre-alpha; nothing is released yet.

It reads the manifest and vectors a project exports from Lean
(`Tribrach.Export` in core) and checks Swift code against them.

## Annotate

```swift
public enum Counter {
    /// Applies one operation, never going above `max`.
    //tribrach:link Counter.counterStep
    //tribrach:stamp c5f9ea973150248a
    public static func step(_ op: Op, in n: Int, max: Int) -> Int { … }
}
```

- `//tribrach:link <LeanName>` links the function to a Lean definition. A
  linked function must be pure.
- `//tribrach:pure` marks a helper that linked code may call.
- `//tribrach:stamp` records the Lean stamp the function was last checked
  against. The stamp command writes it; don't edit it by hand.
- `//tribrach:guard <LeanName>` marks a function that returns data the rule
  governs, and `//tribrach:exempt <LeanName>` a caller that skips it on
  purpose (say why in its doc comment). See "One rule, every path".
- `//tribrach:step` is read as core defines it (kernel shells).

The directives go in plain `//` comments directly above the `func`. `///`
documentation comments stay prose. Symbols are written
`Type.name(labels:)`, for example `Counter.step(_:in:max:)`, or
`name(labels:)` for free functions.

## Check on every build

Add the build-tool plugin to each target that holds linked code:

```swift
.package(url: "https://github.com/tribrach-dev/tribrach-swift", branch: "main"),
…
.target(name: "Core", plugins: [.plugin(name: "TribrachCheck", package: "tribrach-swift")]),
```

The plugin uses the nearest `tribrach.manifest.json` from the target's
directory up to the package root. Problems show inline in Xcode and
`swift build`. Xcode asks you to trust the plugin on first use; command-line
`xcodebuild` needs `-skipPackagePluginValidation`.

A target can't see the links that live in other targets, so the plugin
doesn't report missing links. Check the whole package with:

```sh
swift run tribrach-swift check [--allow TRS0306,print] Sources
```

| Code | Meaning |
| --- | --- |
| TRS0101 | A directive can't be read |
| TRS0102 | A directive isn't directly above a function |
| TRS0103 | A function links two Lean definitions |
| TRS0104 | A stamp without a link |
| TRS0200 | No manifest found |
| TRS0201 | Drift: the Lean definition changed since the recorded stamp |
| TRS0202 | A link with no recorded stamp (warning) |
| TRS0203 | The manifest has no Swift link for this Lean name |
| TRS0204 | The manifest links this Lean name to another symbol |
| TRS0205 | The manifest links a symbol that isn't annotated (whole-package check only) |
| TRS0301 | Clock reads in pure code (`Date()`, `Date.now`, `.now`, `Date.init` as a value, `timeIntervalSinceNow`, …) |
| TRS0302 | Randomness (`.random`, `UUID()`, …) |
| TRS0303 | I/O (`print`, `FileManager`, `URLSession`, `UserDefaults`, …) |
| TRS0304 | Global or static variables, and global constants set from an effect |
| TRS0305 | `async`, `await`, `Task`, Dispatch |
| TRS0306 | Iterating over `.keys` or `.values` (unordered) |
| TRS0307 | Calling, or using as a value, a function in the scanned files that isn't marked pure |
| TRS0308 | A file holding pure functions imports something other than Foundation |
| TRS0309 | (Prototype, a warning) An actor method reads a stored property, awaits, then writes it without checking it again |

Purity is checked from the syntax alone, so it matches names. The lists
cover the usual Foundation entry points, through a `Foundation.` or `Swift.`
qualifier and a file-level `typealias`; a type the user declares inside an
enclosing type (`Planner.Date`) isn't taken for Foundation's. `--allow`
silences a code or a name, and each message gives the reason in the model's
terms. Calls on `self.` resolve to the same type, and a method on another
value to the one type that declares a method of that name.

Every unmarked function and global `let` in the scanned files gets an
inferred effect: the first effect its body reaches, directly or through the
calls that can be followed (`Date (through today)`).

Inside a pure function, calls through a parameter of protocol or function
type are trusted: the caller chose the value. Every call of that pure
function is checked instead. A closure literal passed there is read, a named
function uses its inferred effect, and `T(...)` of a type declared in the
scanned files is checked through T's methods that answer the protocol's
requirements:

```
TRS0301 openViaIface is pure, but is passed WallClock (its currentTime method), which uses Date; the model has no clock: pass the time in as an argument, or pass a pure one
```

A value whose type isn't known at the call (a parameter or variable) stays
trusted; its own callers decide it.

[`GRID.md`](GRID.md) shows what that means in practice: a stress grid with,
for each rule, one pure function per way of reaching the effect, each next
to a clean twin, mirroring tribrach-go's grid. The cases are in
`Tests/TribrachSyntaxTests/Grid` (not compiled); `GridTests` fails if the
checker and their markers disagree, and `Scripts/grid-table.py` writes the
table. Known gaps and false alarms are listed there rather than hidden:
for example a stored property that holds a function.


## One rule, every path: `tribrach-swift calls`

```sh
tribrach-swift calls [--out FILE.json] [--check] PATHS...
```

A rule is often applied by one shared check, and the bug is a second path
that reads the data without it. `calls` writes core's `tribrach.calls.v1`
call graph for the Swift files under PATHS (one module): each function and
initializer, its `//tribrach:` comments, and the module's functions it calls.
With `--check` it applies core's rule: every function that calls a `guard`
directly must reach a function linked to the same Lean name through its
calls, unless it is linked itself, a guard itself (a wrapper) or exempt.

Ids are `path#Type.name(labels:)`. Calls are followed statically: a bare
name to the same type's method or a free function, `self.`/`Self.`/`Type.`
and `Type(...)`, and a method on any other value when only one function in
the module has that name and labels. Calls through closures and function
values, and methods several types could answer, are listed as unresolved
(TRS0504). Calls into other modules are left out. See
`Examples/CatalogTrust`.

| Code | Meaning |
| --- | --- |
| TRS0501 | A function reads guarded data without reaching the rule's linked function |
| TRS0502 | A guard names a Lean definition no function links |
| TRS0503 | An exemption excuses nothing (a warning) |
| TRS0504 | Calls the extractor couldn't follow (a note) |
| TRS0505 | A `guard`/`link`/`exempt` comment can't be read, or two functions share an id |

## Generate DTOs: `tribrach-swift gen`

```sh
swift run tribrach-swift gen -o Contracts.gen.swift \
  StartRequest=schemas/meters.start.v1.request.json ...
```

Writes Swift types with `decode(_:)` and `encode()` for each JSON Schema
core exported with `Tribrach.Schema`. Decoders read JSON as core's Lean
decoders do (`TribrachWire`): closed objects, numbers read exactly, money as
decimal strings into `Int64`, RFC 3339 instants into `Date`, and tagged
unions as enums. Encoders throw rather than write what their own schema
would reject. `-n` checks the file is up to date. Anything outside the
subset core emits is an error, never a guess.

| Code | Meaning |
| --- | --- |
| TRS0401 | A generated file is out of date with its schemas |
| TRS0402 | A schema uses something the generator doesn't support |
| TRS0403 | A pattern isn't one of core's (`Tribrach.Schema.Pat`) |

`Examples/ParkingCLI` checks the generated decoders against verdicts from
Lean and replays the exchanges core recorded from its model.

## Stamp deliberately

```sh
swift package tribrach-stamp -n   # list stale stamps
swift package --allow-writing-to-package-directory tribrach-stamp
```

This is a command plugin, because build plugins can't write to the package.
Stamps sit next to each function, never in a shared file, so stamping one
target can't disturb another's.

## Replay

`TribrachReplay` runs exported vectors against your code. Write a
`ReplayHarness` that starts from a state, applies operations
(`{"op": name, …}`) and reports its state; then:

```swift
for result in try Replay.check(Vectors.load(url), harness: { CounterHarness(max: 3) }) {
    XCTAssertTrue(result.passed, result.description)
}
```

A failure names the first differing step, the operation, and the model's
and the code's states. `Examples/Counter` also shows a check that the vectors
catch an off-by-one.

**The model as a live oracle.** `Examples/Counter` also replays every
input (`counter.all.vectors.json`, core's exhaustive set: one case per
valid state and operation, proved in core to cover every state that keeps
the rule) and fresh inputs on every CI run: the `oracle-vectors` job builds
core's executable model at `Examples/Counter/CORE_REV`, generates 500 cases
from the run id (`lake exe oracle --seed N`, printed in the log) and hands
them to the macOS job, where `testLiveOracle` replays them
(`TRIBRACH_ORACLE_VECTORS`). It also checks the committed exhaustive
vectors are still core's (TRS0901). Proved on the model, checked on the
code.

## Conformance

`Tests/TribrachCoreTests/core` is a copy of `tribrach/tests/conformance` at
the commit in `CORE_REV`. CI checks the copy. `ConformanceTests` runs
`annotations.json`, `drift.json`, `replay.json`, `guards.json` and
`calls.json`. `TribrachWire` embeds core's pattern trees
(`Sources/TribrachWire/PatternsData.swift`, written by
`Scripts/embed-patterns.sh` from that copy) and matches them with one
generic matcher. `WireTests` runs `patterns.json` and `wire.json`: each wire
input is read with `WireReader` as its schema says, then written back and
compared.

Licence: Apache-2.0. Contributions: see [CONTRIBUTING.md](CONTRIBUTING.md).
