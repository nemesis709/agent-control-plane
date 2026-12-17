import ApplicationServices
import KeypadCore

// Reads an app's focused window into ScreenNode. nil when there is no window or
// the app does not answer; Electron builds its tree only when asked, so a first
// read may come back without page content.
func readFocusedWindow(of pid: pid_t) -> ScreenNode? {
  let app = AXUIElementCreateApplication(pid)
  AXUIElementSetMessagingTimeout(app, 1)
  AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
  var window: CFTypeRef?, focused: CFTypeRef?
  guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
        let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
  AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused)
  return read(window as! AXUIElement, focused: focused)
}

private let names = [kAXRoleAttribute, "AXDOMClassList", kAXValueAttribute, kAXTitleAttribute, kAXEnabledAttribute, kAXChildrenAttribute] as CFArray

private func read(_ element: AXUIElement, focused: CFTypeRef?) -> ScreenNode {
  var values: CFArray?
  guard AXUIElementCopyMultipleAttributeValues(element, names, [], &values) == .success, let values = values as? [Any], values.count == 6 else {
    return ScreenNode(role: "")
  }
  let value = values[2] as? String ?? ""
  return ScreenNode(
    role: values[0] as? String ?? "", classes: values[1] as? [String] ?? [], text: value.isEmpty ? values[3] as? String ?? "" : value,
    enabled: values[4] as? Bool ?? true, focused: focused.map { CFEqual($0, element) } ?? false,
    children: (values[5] as? [AXUIElement] ?? []).map { read($0, focused: focused) }, element: element)
}
