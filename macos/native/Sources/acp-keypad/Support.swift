import AppKit
import Foundation
import IOKit

// Log lines carry key names and states only, never typed text or prompts.
let logURL = FileManager.default.homeDirectoryForCurrentUser
  .appendingPathComponent("Library/Logs/agent-control-plane/keypad.log")
private let logFormatter: DateFormatter = {
  let f = DateFormatter()
  f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
  return f
}()

func log(_ message: String) {
  let line = logFormatter.string(from: Date()) + " " + message + "\n"
  if let handle = try? FileHandle(forWritingTo: logURL) {
    handle.seekToEndOfFile()
    handle.write(Data(line.utf8))
    try? handle.close()
  } else {
    try? FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? line.write(to: logURL, atomically: false, encoding: .utf8)
  }
}

// Runs a block on the main queue after a delay; cancel() stops it.
@discardableResult
func after(_ seconds: Double, _ block: @escaping () -> Void) -> DispatchWorkItem {
  let work = DispatchWorkItem(block: block)
  DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
  return work
}

struct Lead: Decodable {
  let button: String
  let hq: String
  let name: String?
}

// config/local/keypad.json (gitignored). Same values as config/local/hammerspoon.lua.
struct KeypadConfig: Decodable {
  var serverId: String?
  var leads: [Lead]?
  var paseoPath: String?
  var nodePath: String?
  // "paseo" (default) or "orca"; orca uses bots and orcaPath.
  var provider: String?
  var bots: [BotKey]?
  var orcaPath: String?
}

struct BotKey: Decodable {
  let button: String
  let id: String
}

// What main.swift needs from a provider; exactly one runs.
protocol KeypadControl: AnyObject {
  func start()
  func stop()
  var debugState: String { get }
}

// The process that holds Secure Event Input, if any.
func secureInputPID() -> Int32? {
  let root = IORegistryGetRootEntry(kIOMainPortDefault)
  guard let users = IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0)?
    .takeRetainedValue() as? [[String: Any]] else { return nil }
  for user in users {
    if let pid = user["kCGSSessionSecureInputPID"] as? Int, pid != 0 { return Int32(pid) }
  }
  return nil
}

// Only these variables reach the paseo CLI and the bridge, so PASEO_* values
// from whatever started the helper cannot make the keypad act as an agent.
func cleanEnvironment() -> [String: String] {
  let env = ProcessInfo.processInfo.environment
  var out: [String: String] = [:]
  for name in ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "LC_ALL"] {
    if let value = env[name] { out[name] = value }
  }
  let home = env["HOME"] ?? NSHomeDirectory()
  out["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
  return out
}

func firstExisting(_ paths: [String]) -> String? {
  paths.first { FileManager.default.isExecutableFile(atPath: $0) }
}

// Small notice at the bottom of the screen, only for failures and keys that
// cannot act. Success shows nothing.
final class Notice {
  private var panel: NSPanel?
  private var hide: DispatchWorkItem?

  func show(_ text: String, seconds: Double = 1.5) {
    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: 14)
    label.textColor = .white
    label.sizeToFit()
    let size = NSSize(width: label.frame.width + 32, height: label.frame.height + 20)
    let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    let frame = NSRect(x: screen.midX - size.width / 2, y: screen.minY + 40, width: size.width, height: size.height)
    let panel = self.panel ?? {
      let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      p.isOpaque = false
      p.backgroundColor = .clear
      p.level = .statusBar
      p.ignoresMouseEvents = true
      p.hasShadow = false
      p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
      return p
    }()
    let box = NSView(frame: NSRect(origin: .zero, size: size))
    box.wantsLayer = true
    box.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.85).cgColor
    box.layer?.cornerRadius = 8
    label.frame.origin = NSPoint(x: 16, y: 10)
    box.addSubview(label)
    panel.contentView = box
    panel.setFrame(frame, display: true)
    panel.orderFrontRegardless()
    self.panel = panel
    hide?.cancel()
    hide = after(seconds) { [weak panel] in panel?.orderOut(nil) }
  }
}
