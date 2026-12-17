// PoC step 2 for the native Swift helper (openspec/changes/native-swift-paseo):
// suppress the keypad's factory key output and set per-key RGB through Razer
// feature reports over IOHIDDevice, instead of hs.razer's USB control calls.
//
//   swift run tartarus-control [seconds]   (default 60)
//
// Run only while Hammerspoon is closed: exactly one program may own the
// keypad. The program switches the keypad to driver mode (keys stop typing),
// paints a test pattern, logs inputs, and always restores normal mode on exit,
// Ctrl+C or SIGTERM.
//
// Report layout (90 bytes, Razer protocol as documented by the openrazer
// project; written from the format, no code copied):
//   0 status, 1 transaction id, 2-3 remaining packets, 4 protocol type,
//   5 data size, 6 command class, 7 command id, 8-87 arguments,
//   88 CRC (XOR of bytes 2...87), 89 reserved.
import Foundation
import IOKit
import IOKit.hid

let vendorID = 0x1532, productID = 0x022B
let transactionID: UInt8 = 0x1F
let rows = 4, cols = 6
let firstArg = CommandLine.arguments.dropFirst().first ?? ""
let restoreOnly = firstArg == "restore"
let seconds = Double(firstArg) ?? 60

func stamp() -> String {
  let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f.string(from: Date())
}
func say(_ line: String) { print("\(stamp()) \(line)"); fflush(stdout) }
func prop(_ d: IOHIDDevice, _ k: String) -> Int { (IOHIDDeviceGetProperty(d, k as CFString) as? NSNumber)?.intValue ?? -1 }

func report(_ cls: UInt8, _ id: UInt8, _ args: [UInt8], size: UInt8? = nil) -> [UInt8] {
  var r = [UInt8](repeating: 0, count: 90)
  r[1] = transactionID
  r[5] = size ?? UInt8(args.count)
  r[6] = cls; r[7] = id
  for (i, a) in args.enumerated() { r[8 + i] = a }
  var crc: UInt8 = 0
  for i in 2...87 { crc ^= r[i] }
  r[88] = crc
  return r
}

var control: IOHIDDevice?

// Sends a report and reads the answer; status 0x02 means success.
@discardableResult
func send(_ r: [UInt8], _ what: String) -> Bool {
  guard let d = control else { say("\(what): no control interface"); return false }
  let set = r.withUnsafeBufferPointer { IOHIDDeviceSetReport(d, kIOHIDReportTypeFeature, 0, $0.baseAddress!, 90) }
  usleep(1000)
  var back = [UInt8](repeating: 0, count: 90)
  var len: CFIndex = 90
  let get = back.withUnsafeMutableBufferPointer { IOHIDDeviceGetReport(d, kIOHIDReportTypeFeature, 0, $0.baseAddress!, &len) }
  let ok = set == kIOReturnSuccess && get == kIOReturnSuccess && back[0] == 0x02
  say("\(what): set=0x\(String(UInt32(bitPattern: set), radix: 16)) get=0x\(String(UInt32(bitPattern: get), radix: 16)) status=0x\(String(back[0], radix: 16)) \(ok ? "ok" : "FAILED")")
  return ok
}

// Device mode: 0x03 driver (no factory key output), 0x00 normal.
func setMode(_ driver: Bool) { send(report(0x00, 0x04, [driver ? 0x03 : 0x00, 0x00]), "mode \(driver ? "driver" : "normal")") }

// One custom frame row (class 0x0F id 0x03), then show the custom frame (0x0F 0x02).
func paint(_ color: (Int, Int) -> (UInt8, UInt8, UInt8)) {
  for row in 0..<rows {
    var args: [UInt8] = [0x00, 0x00, UInt8(row), 0x00, UInt8(cols - 1)]
    for col in 0..<cols { let c = color(row, col); args += [c.0, c.1, c.2] }
    send(report(0x0F, 0x03, args, size: 0x47), "frame row \(row)")
  }
  send(report(0x0F, 0x02, [0x00, 0x00, 0x08], size: 0x0C), "show custom frame")
}

// Factory key output is blocked the way hs.razer does it: hidutil remaps the
// keypad's keys (this ProductID only) to a usage that produces no key event.
// IOHIDManager still reports the original usages.
let keyUsages: [Int] = [0x1E, 0x1F, 0x20, 0x21, 0x22, 0x2B, 0x14, 0x1A, 0x08, 0x15,
  0x39, 0x04, 0x16, 0x07, 0x09, 0xE1, 0x1D, 0x1B, 0x06, 0x2C, 0x4F, 0x50, 0x51, 0x52]
func suppress(_ on: Bool) {
  let mapping = on ? keyUsages.map { "{\"HIDKeyboardModifierMappingSrc\":\(0x700000000 + $0),\"HIDKeyboardModifierMappingDst\":\(0x700000000)}" }.joined(separator: ",") : ""
  let p = Process()
  p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
  p.arguments = ["property", "--matching", "{\"ProductID\":\(productID)}", "--set", "{\"UserKeyMapping\":[\(mapping)]}"]
  p.standardOutput = FileHandle.nullDevice
  try? p.run(); p.waitUntilExit()
  say("suppress \(on) exit=\(p.terminationStatus)")
}

func restore() {
  suppress(false)
  paint { _, _ in (0, 0, 0) }
  setMode(false)
}

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: vendorID, kIOHIDProductIDKey: productID] as CFDictionary)
IOHIDManagerRegisterInputValueCallback(manager, { _, _, _, value in
  let e = IOHIDValueGetElement(value)
  let page = IOHIDElementGetUsagePage(e), usage = IOHIDElementGetUsage(e)
  if page == 7 && (usage < 4 || usage > 0xE7) { return }
  say("input page=0x\(String(page, radix: 16)) usage=0x\(String(usage, radix: 16)) value=\(IOHIDValueGetIntegerValue(value))")
}, nil)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))

let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
control = devices.first { prop($0, kIOHIDMaxFeatureReportSizeKey) >= 90 }
say("interfaces=\(devices.count) control=\(control != nil)")

for sig in [SIGINT, SIGTERM] {
  signal(sig, SIG_IGN)
  let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
  src.setEventHandler { say("signal \(sig), restoring"); restore(); exit(0) }
  src.resume()
  _ = Unmanaged.passRetained(src)
}

if restoreOnly { restore(); exit(0) }
suppress(true)
say("step 1: all red for 15s")
paint { _, _ in (255, 0, 0) }
RunLoop.current.run(until: Date().addingTimeInterval(15))
say("step 2: rows red/green/blue/white")
// Test pattern: row 0 red, row 1 green, row 2 blue, row 3 white.
let palette: [(UInt8, UInt8, UInt8)] = [(255, 0, 0), (0, 255, 0), (0, 0, 255), (255, 255, 255)]
paint { row, _ in palette[row] }

RunLoop.current.run(until: Date().addingTimeInterval(max(0, seconds - 15)))
say("time up, restoring")
restore()
say("done")
