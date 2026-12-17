import Foundation
import IOKit
import IOKit.hid

struct RGB: Equatable {
  var r: UInt8, g: UInt8, b: UInt8
  static let off = RGB(r: 0, g: 0, b: 0)
}

// Owns the Razer Tartarus V2: reads keys through IOHIDManager (not seized, so
// the normal keyboard and mouse are untouched), stops the keys typing their
// factory characters with a hidutil UserKeyMapping on this ProductID only,
// and sets per-key RGB with Razer feature reports on the mouse interface.
// Unlike hs.razer this keeps one handle open, so RGB calls do not leak USB
// connections (PoC 2026-12-08).
final class Tartarus {
  static let vendorID = 0x1532, productID = 0x022B

  // Keyboard usages (page 7) of keys 1-20 and the thumbstick, as reported by
  // the device in its factory layout (checked on the device 2026-12-07).
  static let keyNames: [Int: String] = {
    let usages = [0x1E, 0x1F, 0x20, 0x21, 0x22, 0x2B, 0x14, 0x1A, 0x08, 0x15,
                  0x39, 0x04, 0x16, 0x07, 0x09, 0xE1, 0x1D, 0x1B, 0x06, 0x2C]
    var names: [Int: String] = [:]
    for (i, usage) in usages.enumerated() { names[usage] = String(i + 1) }
    names[0x52] = "Up"; names[0x51] = "Down"; names[0x50] = "Left"; names[0x4F] = "Right"
    // The Mode button above the thumbstick reports Left Option (checked
    // 2026-12-09); suppressed like the rest and named as hs.razer named it.
    names[0xE2] = "Mode"
    return names
  }()

  // name, action: pressed / released, or up / down for the wheel turning.
  var onButton: (String, String) -> Void = { _, _ in }
  var onAttach: () -> Void = {}

  private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
  private var control: IOHIDDevice?
  private var down = Set<String>()
  private var attachWork: DispatchWorkItem?
  private var paintWork: DispatchWorkItem?
  private(set) var keyColors: [Int: RGB] = [:]
  private(set) var paints = 0
  // The last frame did not reach the keypad; the Orca provider sends it again.
  private(set) var unsent = false
  // All keys in one colour (Secure Input warning); nil shows keyColors.
  var override: RGB? { didSet { if override != oldValue { schedulePaint() } } }

  func start() -> IOReturn {
    IOHIDManagerSetDeviceMatching(manager, [
      kIOHIDVendorIDKey: Self.vendorID, kIOHIDProductIDKey: Self.productID,
    ] as CFDictionary)
    let context = Unmanaged.passUnretained(self).toOpaque()
    IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
      Unmanaged<Tartarus>.fromOpaque(context!).takeUnretainedValue().attached(device)
    }, context)
    IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
      Unmanaged<Tartarus>.fromOpaque(context!).takeUnretainedValue().removed(device)
    }, context)
    IOHIDManagerRegisterInputValueCallback(manager, { context, _, _, value in
      Unmanaged<Tartarus>.fromOpaque(context!).takeUnretainedValue().input(value)
    }, context)
    IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    return IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
  }

  var connected: Bool { control != nil }

  private func intProperty(_ device: IOHIDDevice, _ key: String) -> Int {
    (IOHIDDeviceGetProperty(device, key as CFString) as? NSNumber)?.intValue ?? -1
  }

  private func attached(_ device: IOHIDDevice) {
    if intProperty(device, kIOHIDMaxFeatureReportSizeKey) >= 90 { control = device }
    // The keypad attaches as three interfaces; act once they are all in.
    attachWork?.cancel()
    attachWork = after(0.5) { [weak self] in
      guard let self else { return }
      log("device attached control=\(self.control != nil)")
      self.onAttach()
    }
  }

  private func removed(_ device: IOHIDDevice) {
    if let control, CFEqual(control, device) {
      self.control = nil
      down.removeAll()
      log("device removed")
    }
  }

  private func input(_ value: IOHIDValue) {
    let element = IOHIDValueGetElement(value)
    let page = IOHIDElementGetUsagePage(element)
    let usage = Int(IOHIDElementGetUsage(element))
    let v = IOHIDValueGetIntegerValue(value)
    switch page {
    case 7:
      guard let name = Self.keyNames[usage] else { return }
      key(name, v != 0)
    case 1 where usage == 0x38:
      if v > 0 { onButton("Scroll Wheel", "up") } else if v < 0 { onButton("Scroll Wheel", "down") }
    case 9 where usage == 3:
      key("Scroll Wheel", v != 0)
    default:
      return
    }
  }

  // One pressed and one released per physical press, whichever interface
  // reports it.
  private func key(_ name: String, _ isDown: Bool) {
    if isDown {
      if down.insert(name).inserted { onButton(name, "pressed") }
    } else if down.remove(name) != nil {
      onButton(name, "released")
    }
  }

  // Suppression ---------------------------------------------------------------

  func suppress(_ on: Bool) {
    let usages = Self.keyNames.keys.sorted()
    let mapping = on ? usages.map {
      "{\"HIDKeyboardModifierMappingSrc\":\(0x700000000 + $0),\"HIDKeyboardModifierMappingDst\":\(0x700000000)}"
    }.joined(separator: ",") : ""
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
    p.arguments = ["property", "--matching", "{\"ProductID\":\(Self.productID)}", "--set", "{\"UserKeyMapping\":[\(mapping)]}"]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do {
      try p.run()
      p.waitUntilExit()
      log("suppress \(on) exit=\(p.terminationStatus)")
    } catch {
      log("error suppress \(on): \(error)")
    }
  }

  // RGB -----------------------------------------------------------------------

  private func report(_ cls: UInt8, _ id: UInt8, _ args: [UInt8], size: UInt8) -> [UInt8] {
    var r = [UInt8](repeating: 0, count: 90)
    r[1] = 0x1F
    r[5] = size
    r[6] = cls; r[7] = id
    for (i, a) in args.enumerated() { r[8 + i] = a }
    var crc: UInt8 = 0
    for i in 2...87 { crc ^= r[i] }
    r[88] = crc
    return r
  }

  private func reopenControl() {
    let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
    control = devices.first { intProperty($0, kIOHIDMaxFeatureReportSizeKey) >= 90 }
    if let control { IOHIDDeviceOpen(control, IOOptionBits(kIOHIDOptionsTypeNone)) }
  }

  // Sends a feature report and checks the answer (status 0x02). A handle that
  // went stale (seen once in the PoC) is reopened and the report retried once.
  @discardableResult
  private func send(_ r: [UInt8]) -> Bool {
    for attempt in 0..<2 {
      if attempt == 1 { reopenControl() }
      guard let d = control else { continue }
      let set = r.withUnsafeBufferPointer { IOHIDDeviceSetReport(d, kIOHIDReportTypeFeature, 0, $0.baseAddress!, 90) }
      usleep(1000)
      var back = [UInt8](repeating: 0, count: 90)
      var length: CFIndex = 90
      let get = back.withUnsafeMutableBufferPointer { IOHIDDeviceGetReport(d, kIOHIDReportTypeFeature, 0, $0.baseAddress!, &length) }
      if set == kIOReturnSuccess && get == kIOReturnSuccess && back[0] == 0x02 { return true }
      log("rgb report failed set=0x\(String(UInt32(bitPattern: set), radix: 16)) get=0x\(String(UInt32(bitPattern: get), radix: 16)) status=0x\(String(back[0], radix: 16)) attempt=\(attempt)")
    }
    return false
  }

  // Grid slot (1-24, 4 rows x 6) of key 1-20, as hs.razer numbers them: rows
  // 1-3 use five slots, keys 16-19 are slots 19-22, the thumb key 20 is slot 24
  // and slot 23 is the wheel.
  static func slot(forKey key: Int) -> Int {
    if key == 20 { return 24 }
    return (key - 1) / 5 * 6 + (key - 1) % 5 + 1
  }

  func setKeyColors(_ changes: [Int: RGB]) {
    for (key, color) in changes { keyColors[key] = color }
    schedulePaint()
  }

  // Coalesces colour changes into one frame (five reports, about 10 ms).
  private func schedulePaint() {
    if paintWork != nil { return }
    paintWork = after(0.05) { [weak self] in
      self?.paintWork = nil
      self?.paintNow()
    }
  }

  func paintNow() {
    guard control != nil else { unsent = true; return }
    var keyForSlot: [Int: Int] = [:]
    for key in 1...20 { keyForSlot[Self.slot(forKey: key)] = key }
    var ok = true
    for row in 0..<4 {
      var args: [UInt8] = [0x00, 0x00, UInt8(row), 0x00, 5]
      for col in 0..<6 {
        let slot = row * 6 + col + 1
        let color = override ?? keyForSlot[slot].flatMap { keyColors[$0] } ?? .off
        args += [color.r, color.g, color.b]
      }
      ok = send(report(0x0F, 0x03, args, size: 0x47)) && ok
    }
    ok = send(report(0x0F, 0x02, [0x00, 0x00, 0x08], size: 0x0C)) && ok
    unsent = !ok
    paints += 1
    if !ok || paints % 100 == 0 { log("rgb paint ok=\(ok) paints=\(paints)") }
  }

  // Keys type their factory characters again and the lights go off.
  func restore() {
    suppress(false)
    keyColors = [:]
    override = nil
    paintWork?.cancel(); paintWork = nil
    paintNow()
  }
}
