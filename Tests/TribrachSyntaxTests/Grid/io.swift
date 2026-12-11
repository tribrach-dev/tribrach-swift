// The I/O row of the purity checker's stress grid (TRS0303).
// Markers as in clock.swift. Function names mirror tribrach-go's grid.
import Foundation

// grid: environment
//tribrach:pure
func region() -> String {
    ProcessInfo.processInfo.environment["REGION"] ?? "" // expect: TRS0303
}

// grid: environment (clean twin)
//tribrach:pure
func regionGiven(_ env: [String: String]) -> String { env["REGION"] ?? "" }

// grid: printing
//tribrach:pure
func shout(_ s: String) -> String {
    print(s) // expect: TRS0303
    return s.uppercased()
}

// grid: formatting (clean twin)
//tribrach:pure
func label(_ n: Int) -> String { String(format: "#%d", n) }

// grid: formatting into a string
//tribrach:pure
func labelBuf(_ n: Int) -> String {
    var out = ""
    print("#\(n)", terminator: "", to: &out) // false-alarm: TRS0303 printing to a local string touches nothing outside
    return out
}

// grid: string builder (clean twin)
//tribrach:pure
func labelBuilder(_ n: Int) -> String {
    var s = "#"
    s.append(String(n))
    return s
}

// grid: parsing a URL (clean twin)
//tribrach:pure
func host(_ raw: String) -> String {
    URL(string: raw)?.host ?? ""
}

// grid: reading a file
//tribrach:pure
func config(_ path: String) -> String {
    (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" // gap: String(contentsOfFile:) reads the disk
}

// grid: process facts
//tribrach:pure
func workers() -> Int {
    ProcessInfo.processInfo.activeProcessorCount * 2 // expect: TRS0303
}

// grid: command-line arguments
//tribrach:pure
func first() -> String {
    CommandLine.arguments[0] // gap: CommandLine.arguments isn't listed
}

protocol ByteSource { func nextByte() -> UInt8 }

// grid: reader parameter
//
// Reading through a protocol is trusted here, checked where head is called.
//tribrach:pure
func head(_ r: ByteSource) -> UInt8 {
    r.nextByte() // trusted: the source is checked where head is called
}

struct StdinSource: ByteSource {
    func nextByte() -> UInt8 { readLine()?.utf8.first ?? 0 }
}

struct BytesSource: ByteSource {
    let bytes: [UInt8]
    func nextByte() -> UInt8 { bytes.first ?? 0 }
}

// grid: reader parameter, at the call site
func headOfStdin() -> UInt8 {
    head(StdinSource()) // expect: TRS0303
}

// grid: reader parameter, at the call site (clean twin)
func headOf(_ s: String) -> UInt8 { head(BytesSource(bytes: Array(s.utf8))) }
