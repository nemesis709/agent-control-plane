import Foundation

// Runs a program with exactly the bytes of its arguments: sh reads the quoted
// arguments from stdin and becomes the program.
public func exactArgumentsScript(_ path: String) -> [String] {
  ["-c", "eval \"set -- $(cat)\"; exec \"$0\" \"$@\"", path]
}

public func shellQuoted(_ arguments: [String]) -> String {
  arguments.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
}
