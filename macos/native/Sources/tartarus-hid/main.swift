// Read-only PoC for the native Swift helper (openspec/changes/native-swift-paseo).
//
// Opens every HID interface of the Razer Tartarus V2 without seizing it, so
// Hammerspoon keeps working, and prints each input value with its interface,
// usage page, usage and value. It also reports Secure Event Input changes, to
// test whether IOHIDManager still sees the keypad while another app holds it.
//
//   swift run tartarus-hid [seconds]      (default 60)
//
// No suppression, no RGB, no runtime calls: those come in later PoC steps.
import Foundation
import IOKit
import IOKit.hid

let vendorID = 0x1532   // Razer
let productID = 0x022B  // Tartarus V2
let seconds = Double(CommandLine.arguments.dropFirst().first ?? "") ?? 60

func stamp() -> String {
  let f = DateFormatter()
  f.dateFormat = "HH:mm:ss.SSS"
  return f.string(from: Date())
}

func say(_ line: String) {
  print("\(stamp()) \(line)")
  fflush(stdout)
}

func intProperty(_ device: IOHIDDevice, _ key: String) -> Int {
  (IOHIDDeviceGetProperty(device, key as CFString) as? NSNumber)?.intValue ?? -1
}

func interfaceName(_ device: IOHIDDevice) -> String {
  let page = intProperty(device, kIOHIDPrimaryUsagePageKey)
  let usage = intProperty(device, kIOHIDPrimaryUsageKey)
  let size = intProperty(device, kIOHIDMaxInputReportSizeKey)
  return "if(page=\(page) usage=\(usage) report=\(size))"
}

// Secure Event Input holder, read from the IORegistry like `ioreg -l`.
func secureInputPID() -> Int? {
  let root = IORegistryGetRootEntry(kIOMainPortDefault)
  guard let users = IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0)?
    .takeRetainedValue() as? [[String: Any]] else { return nil }
  for user in users {
    if let pid = user["kCGSSessionSecureInputPID"] as? Int, pid != 0 { return pid }
  }
  return nil
}

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [
  kIOHIDVendorIDKey: vendorID,
  kIOHIDProductIDKey: productID,
] as CFDictionary)

IOHIDManagerRegisterDeviceMatchingCallback(manager, { _, _, _, device in
  say("attached \(interfaceName(device))")
}, nil)
IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, _, _, device in
  say("removed \(interfaceName(device))")
}, nil)
IOHIDManagerRegisterInputValueCallback(manager, { _, _, _, value in
  let element = IOHIDValueGetElement(value)
  let page = IOHIDElementGetUsagePage(element)
  let usage = IOHIDElementGetUsage(element)
  let device = IOHIDElementGetDevice(element)
  let v = IOHIDValueGetIntegerValue(value)
  // Keyboard arrays repeat 0/1 for unused slots; skip the noise.
  if page == 7 && (usage < 4 || usage > 0xE7) { return }
  say("input \(interfaceName(device)) page=0x\(String(page, radix: 16)) usage=0x\(String(usage, radix: 16)) value=\(v)")
}, nil)

IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
let open = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
say("open result=0x\(String(UInt32(bitPattern: open), radix: 16)) listen=\(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent).rawValue)")

var lastSecure: Int? = -1
Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
  let now = secureInputPID()
  if now != lastSecure {
    say("secure-input pid=\(now.map(String.init) ?? "none")")
    lastSecure = now
  }
}
RunLoop.current.run(until: Date().addingTimeInterval(seconds))
say("done")
