# Notes for Claude

- tribrach-swift is the Swift instrument for Tribrach (github.com/tribrach-dev/tribrach).
  It is an independent open-source project and must never depend on, name, or
  contain code, data or models from any application (including the
  maintainers' own apps). Requirements from apps arrive in words only.
- It reads only the core formats (manifest, vectors, annotations) and passes
  the core conformance suite in tribrach/tests/conformance. It never defines
  formats of its own; format changes go to core first.
- Checks specific to Swift (the TRS diagnostics, such as actor reentrancy)
  belong here: each language has its own nature, and that complexity lives
  in its instrument. Rules about the model itself stay in core.
- Diagnostics use the TRS prefix and name the Lean definition, the reason and
  the fix command.
- Sign off every commit (DCO, no CLA). Agents never sign off as themselves;
  they add Co-Authored-By, and the person who asked for the change signs off.
- CI may only use GitHub-made or verified-creator actions (org policy).
- No Swift compiler in cloud sessions: macOS CI is the compiler. Read the
  failing job's log and fix from there.
