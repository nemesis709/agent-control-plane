import Foundation
import KeypadCore

struct Agent {
  let id: String
  let name: String
  let status: String
  let labels: [String: String]
  let workspaceId: String?

  init?(_ json: [String: Any]) {
    guard let id = json["id"] as? String else { return nil }
    self.id = id
    name = json["name"] as? String ?? ""
    status = json["status"] as? String ?? ""
    labels = (json["labels"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
    workspaceId = json["workspaceId"] as? String
  }
}

struct Permission {
  let id: String
  let agentId: String
}

func decodeArray(_ text: String) -> [[String: Any]]? {
  (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [[String: Any]]
}

// Runs the paseo CLI off the main thread; done(ok, output) runs on the main
// queue. On failure the output holds stdout and stderr, so error codes such as
// AGENT_NOT_FOUND can be matched.
final class PaseoCLI {
  let path: String, name: String
  // Off for Orca: its error text can name chats and workspaces.
  let logsErrors: Bool
  // Process decomposes Hangul in its arguments, and Orca then finds no bot or
  // workspace of that name. Arguments go through stdin instead.
  let exactArguments: Bool
  init(path: String, name: String = "paseo", logsErrors: Bool = true, exactArguments: Bool = false) {
    self.path = path; self.name = name; self.logsErrors = logsErrors; self.exactArguments = exactArguments
  }

  func run(_ args: [String], timeout: Double = 20, _ done: ((Bool, String) -> Void)? = nil) {
    let p = Process()
    let input = exactArguments ? Pipe() : nil
    p.executableURL = URL(fileURLWithPath: exactArguments ? "/bin/sh" : path)
    p.arguments = exactArguments ? exactArgumentsScript(path) : args
    p.environment = cleanEnvironment()
    p.standardInput = input ?? FileHandle.nullDevice
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    DispatchQueue.global(qos: .userInitiated).async {
      do { try p.run() } catch {
        DispatchQueue.main.async { log("error could not start \(self.name)"); done?(false, "") }
        return
      }
      if let input {
        try? input.fileHandleForWriting.write(contentsOf: Data(shellQuoted(args).utf8))
        try? input.fileHandleForWriting.close()
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
      let stdout = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      let stderr = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      p.waitUntilExit()
      let ok = p.terminationStatus == 0
      DispatchQueue.main.async {
        if !ok { log("\(self.name) \(args.first ?? "") exit=\(p.terminationStatus) \(self.logsErrors ? String(stderr.prefix(200)) : "")") }
        done?(ok, ok ? stdout : stdout + "\n" + stderr)
      }
    }
  }
}

// gateway/src/bridge.ts, kept running as a child process: it pushes agent
// state as JSON lines on stdout and takes send/permit commands on stdin.
// While it is live the keypad skips CLI polling.
final class Bridge {
  let node: String, script: String
  var onState: ([Agent], [Permission]) -> Void = { _, _ in }

  private var process: Process?
  private var input: FileHandle?
  private var buffer = Data()
  private var connected = false
  private var lastStateAt = Date.distantPast
  private var restarts = 0
  private var nextId = 0
  private var callbacks: [String: (Bool, String?) -> Void] = [:]
  private var stopping = false

  init(node: String, script: String) { self.node = node; self.script = script }

  // The bridge republishes at least every 30 s, so older state means it stalled.
  var live: Bool { process != nil && connected && Date().timeIntervalSince(lastStateAt) < 75 }
  var summary: String { "running=\(process != nil) live=\(live) restarts=\(restarts)" }

  func start() {
    guard process == nil, !stopping else { return }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: node)
    p.arguments = ["--experimental-strip-types", "--no-warnings", script]
    p.environment = cleanEnvironment()
    p.currentDirectoryURL = URL(fileURLWithPath: script).deletingLastPathComponent().deletingLastPathComponent()
    let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
    p.standardInput = stdin
    p.standardOutput = stdout
    p.standardError = stderr
    stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let data = handle.availableData
      if data.isEmpty { handle.readabilityHandler = nil; return }
      DispatchQueue.main.async { self?.consume(data) }
    }
    stderr.fileHandleForReading.readabilityHandler = { handle in
      let data = handle.availableData
      if data.isEmpty { handle.readabilityHandler = nil; return }
      let text = String(decoding: data.prefix(200), as: UTF8.self)
      DispatchQueue.main.async { log("bridge stderr \(text)") }
    }
    p.terminationHandler = { [weak self] proc in
      DispatchQueue.main.async { self?.exited(proc.terminationStatus) }
    }
    do {
      try p.run()
      process = p
      input = stdin.fileHandleForWriting
      log("bridge started")
    } catch {
      log("error bridge start: \(error)")
    }
  }

  func stop() {
    stopping = true
    try? input?.close()
    process?.terminate()
  }

  private func exited(_ code: Int32) {
    log("bridge exited code=\(code)")
    process = nil; input = nil; connected = false; buffer = Data()
    let pending = callbacks
    callbacks = [:]
    for (_, callback) in pending { callback(false, "bridge exited") }
    if !stopping && restarts < 5 {
      restarts += 1
      after(Double(10 * restarts)) { [weak self] in self?.start() }
    }
  }

  private func consume(_ data: Data) {
    buffer.append(data)
    while let index = buffer.firstIndex(of: 0x0A) {
      let line = buffer[buffer.startIndex..<index]
      buffer = Data(buffer[buffer.index(after: index)...])
      if !line.isEmpty { handle(Data(line)) }
    }
  }

  private func handle(_ line: Data) {
    guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
    switch message["type"] as? String {
    case "status":
      connected = message["connected"] as? Bool == true
      if !connected { log("bridge disconnected: \(message["error"] ?? "")") }
    case "agents":
      guard let list = message["agents"] as? [[String: Any]] else { return }
      connected = true
      lastStateAt = Date()
      restarts = 0
      var agents: [Agent] = [], permissions: [Permission] = []
      for json in list {
        guard let agent = Agent(json) else { continue }
        agents.append(agent)
        for request in json["pendingPermissions"] as? [[String: Any]] ?? [] {
          if let id = request["id"] as? String { permissions.append(Permission(id: id, agentId: agent.id)) }
        }
      }
      onState(agents, permissions)
    case "result":
      guard let id = message["id"] as? String, let callback = callbacks.removeValue(forKey: id) else { return }
      callback(message["ok"] as? Bool == true, message["error"] as? String)
    default:
      return
    }
  }

  // Sends one command; done(ok, error) runs once, on its result or after 10 s.
  func command(_ command: [String: Any], _ done: @escaping (Bool, String?) -> Void) {
    guard let input else { done(false, "bridge not running"); return }
    nextId += 1
    let id = "k\(nextId)"
    var message = command
    message["id"] = id
    guard let data = try? JSONSerialization.data(withJSONObject: message) else { done(false, "encode"); return }
    callbacks[id] = done
    do {
      try input.write(contentsOf: data + Data([0x0A]))
    } catch {
      callbacks[id] = nil
      done(false, "write failed")
      return
    }
    after(10) { [weak self] in
      if let callback = self?.callbacks.removeValue(forKey: id) { callback(false, "timeout") }
    }
  }
}
