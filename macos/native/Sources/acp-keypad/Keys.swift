import AppKit
import CoreGraphics

// Synthetic key events, the same ones the Hammerspoon modules posted with
// hs.eventtap. Posting needs the Accessibility permission.
enum Keys {
  static let codes: [String: CGKeyCode] = [
    "a": 0x00, "c": 0x08, "v": 0x09, "t": 0x11, "w": 0x0D, "z": 0x06,
    "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "[": 0x21, "]": 0x1E,
    "return": 0x24, "tab": 0x30, "pageup": 0x74, "pagedown": 0x79,
    "left": 0x7B, "right": 0x7C, "down": 0x7D, "up": 0x7E,
    "cmd": 0x37, "fn": 0x3F,
  ]
  static let cmd = CGEventFlags.maskCommand, shift = CGEventFlags.maskShift
  static let ctrl = CGEventFlags.maskControl, alt = CGEventFlags.maskAlternate
  private static let source = CGEventSource(stateID: .combinedSessionState)

  static func post(_ key: String, down: Bool, flags: CGEventFlags) {
    guard let code = codes[key], let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
    event.flags = flags
    event.post(tap: .cghidEventTap)
  }

  static func stroke(_ flags: CGEventFlags, _ key: String) {
    post(key, down: true, flags: flags)
    post(key, down: false, flags: flags)
  }

  // Types text as one key event, without the clipboard.
  static func type(_ text: String) {
    let units = Array(text.utf16)
    for down in [true, false] {
      guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { return }
      event.flags = []
      event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
      event.post(tap: .cghidEventTap)
    }
  }

  // Voice trigger on the thumb key: a held Fn, the default shortcut of
  // Typeless and the one set in VoiceInk.
  static func voice(_ down: Bool) {
    post("fn", down: down, flags: down ? .maskSecondaryFn : [])
    log("voice fn=\(down ? "down" : "up")")
  }

  static func frontAppName() -> String {
    NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
  }
}

// Wheel turn: the first tick opens the Cmd+Tab switcher with Cmd held, each
// tick moves one app, and a pause releases Cmd to pick the highlighted app.
final class AppSwitcher {
  private var open = false
  private var closing: DispatchWorkItem?
  let idleSeconds = 0.6

  func close() {
    guard open else { return }
    open = false
    closing?.cancel(); closing = nil
    Keys.post("cmd", down: false, flags: [])
  }

  func step(backward: Bool) {
    if !open {
      open = true
      Keys.post("cmd", down: true, flags: Keys.cmd)
    }
    Keys.stroke(backward ? [Keys.cmd, Keys.shift] : Keys.cmd, "tab")
    closing?.cancel()
    closing = after(idleSeconds) { [weak self] in self?.close() }
  }
}

// Fixed shortcuts on keys 6-9 and 15-19 and the wheel.
final class SystemActions {
  let switcher = AppSwitcher()

  func handle(_ button: String, _ action: String) {
    if button == "Scroll Wheel" {
      switch action {
      case "pressed":
        switcher.close()
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
      case "down": switcher.step(backward: false)
      case "up": switcher.step(backward: true)
      default: break
      }
      return
    }
    guard action == "pressed" else { return }
    switch button {
    case "6": Keys.stroke(Keys.cmd, "t")
    case "7": Keys.stroke(Keys.cmd, "z")
    // Window halves through Magnet's shortcuts (Ctrl+Option+Left/Right).
    case "8": Keys.stroke([Keys.ctrl, Keys.alt], "left")
    case "9": Keys.stroke([Keys.ctrl, Keys.alt], "right")
    case "15": Keys.stroke(Keys.cmd, "w")
    case "16": Keys.stroke(Keys.cmd, "a")
    case "17": Keys.stroke(Keys.cmd, "c")
    case "18": Keys.stroke(Keys.cmd, "v")
    case "19": Keys.stroke([], "return")
    default: break
    }
  }
}

// Thumbstick: each app maps Up/Down/Left/Right to its own navigation
// (ported from thumbstick_nav.lua). Paseo Up/Down walk the sessions.
final class Thumbstick {
  typealias Action = () -> Void
  var paseoCycle: (Int) -> Void = { _ in }

  private func key(_ flags: CGEventFlags, _ name: String) -> Action { { Keys.stroke(flags, name) } }

  private lazy var bindings: [String: [String: Action]] = [
    "Slack": ["Up": key(Keys.alt, "up"), "Down": key(Keys.alt, "down"),
              "Left": key(Keys.cmd, "["), "Right": key(Keys.cmd, "]")],
    "Paseo": ["Up": { [weak self] in self?.paseoCycle(-1) }, "Down": { [weak self] in self?.paseoCycle(1) },
              "Left": key([Keys.cmd, Keys.shift], "["), "Right": key([Keys.cmd, Keys.shift], "]")],
    "Google Chrome": ["Up": key([], "pageup"), "Down": key([], "pagedown"),
                      "Left": key([Keys.cmd, Keys.alt], "left"), "Right": key([Keys.cmd, Keys.alt], "right")],
    "Notion": ["Up": key([], "pageup"), "Down": key([], "pagedown"),
               "Left": key([Keys.ctrl, Keys.shift], "tab"), "Right": key(Keys.ctrl, "tab")],
    "Microsoft Outlook": ["Up": key(Keys.ctrl, "["), "Down": key(Keys.ctrl, "]"),
                          "Left": key(Keys.cmd, "1"), "Right": key(Keys.cmd, "2")],
    "default": ["Up": key([], "pageup"), "Down": key([], "pagedown"),
                "Left": key(Keys.cmd, "["), "Right": key(Keys.cmd, "]")],
  ]

  func handle(_ direction: String) {
    let app = bindings[Keys.frontAppName()] ?? bindings["default"]!
    (app[direction] ?? bindings["default"]![direction])?()
  }
}
