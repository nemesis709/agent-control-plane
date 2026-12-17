import AppKit
import ApplicationServices

// Keys -> Paseo and Paseo state -> key colours, ported from agent_control.lua.
// Paseo stays the runtime: this only sends text and permission answers for
// the session on screen and reads agent state.
final class Control {
  struct Slot { let button: String; let key: Int }
  struct Decision { let allow: Bool; let text: String }

  let slots = (1...5).map { Slot(button: String($0), key: $0) }
  let holdSeconds = 1.0
  let quickReplies = [
    "12": "판단이 안 서. 선택지와 장단점을 비교해서 다시 제안해",
    "14": "판단할 근거가 없어. 확인해서 근거와 함께 짧게 보고해",
  ]
  let decisions = [
    "11": Decision(allow: false, text: "반대. 그 방법은 하지 말고 멈춰"),
    "13": Decision(allow: true, text: "동의. 그대로 진행해"),
  ]
  let statusColors: [String: RGB] = [
    "running": RGB(r: 0, g: 0, b: 255),
    "decision": RGB(r: 255, g: 255, b: 0),
    "done": RGB(r: 0, g: 255, b: 0),
    "idle": .off,
  ]
  // Every key in this colour while Secure Event Input blocks the keypad.
  let blockedColor = RGB(r: 255, g: 0, b: 255)
  let voiceButton = "20"

  let config: KeypadConfig
  let device: Tartarus
  let cli: PaseoCLI
  let bridge: Bridge?
  let notice = Notice()
  let system = SystemActions()
  let thumbstick = Thumbstick()

  // Pins live in Hammerspoon's settings domain (hs.settings key
  // agentControlPlane.slots), so a rollback keeps them and hq-rotate.py
  // reads one place: button -> agent id, or EMPTY for a cleared slot.
  static let pinsDomain = "org.hammerspoon.Hammerspoon", pinsKey = "agentControlPlane.slots"
  static let EMPTY = "none"
  private let pinsDefaults = UserDefaults(suiteName: Control.pinsDomain)
  private var pins: [String: String]

  private var lastAgents: [Agent] = []
  private var pendingRequests: [Permission] = []
  private var stateAt = Date.distantPast
  private var slotTarget: [String: String] = [:]
  private var slotPending: [String: [String]] = [:]
  private var lastKeyStates: [Int: String] = [:]
  private var blinking = Set<Int>()
  private var sessionOrder: [String] = []
  private var currentSession: String?
  private var firstSeen: [String: Int] = [:]
  private var seenCounter = 0
  private var workspaceRank: [String: Int] = [:]
  private var archivedWorkspaces = Set<String>()
  private var lastWorkspaceRefresh = Date.distantPast
  private var pinChecks = Set<String>()
  private var polling = false
  private var holdWork: [String: DispatchWorkItem] = [:]
  private var held: [String: Bool] = [:]
  private var secureHolder: Int32?
  private var timers: [Timer] = []

  init(config: KeypadConfig, device: Tartarus, cli: PaseoCLI, bridge: Bridge?) {
    self.config = config
    self.device = device
    self.cli = cli
    self.bridge = bridge
    let stored = UserDefaults(suiteName: Control.pinsDomain)?.dictionary(forKey: Control.pinsKey) ?? [:]
    pins = stored.compactMapValues { $0 as? String }
  }

  private var leads: [Lead] { config.leads ?? [] }

  // Lifecycle -----------------------------------------------------------------

  func start() {
    device.onButton = { [weak self] name, action in self?.onButton(name, action) }
    device.onAttach = { [weak self] in self?.deviceReady() }
    thumbstick.paseoCycle = { [weak self] delta in self?.cycleSession(delta) }
    bridge?.onState = { [weak self] agents, permissions in self?.applyState(agents, permissions) }
    bridge?.start()
    every(3) { [weak self] in self?.poll() }
    every(60) { [weak self] in self?.refreshWorkspaceRank() }
    every(0.5) { [weak self] in self?.checkSecureInput() }
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
      log("wake")
      after(2) { self?.deviceReady() }
    }
    refreshWorkspaceRank()
    poll()
    log("started leads=\(leads.count) pins=\(pins.count) bridge=\(bridge != nil)")
  }

  func stop() {
    system.switcher.close()
    bridge?.stop()
    device.restore()
    log("stopped")
  }

  private func every(_ seconds: Double, _ block: @escaping () -> Void) {
    let timer = Timer(timeInterval: seconds, repeats: true) { _ in block() }
    RunLoop.main.add(timer, forMode: .common)
    timers.append(timer)
  }

  // Suppress factory output and repaint on attach, re-attach and wake.
  private func deviceReady() {
    device.suppress(true)
    device.setKeyColors(Dictionary(uniqueKeysWithValues: lastKeyStates.map { ($0.key, statusColors[$0.value] ?? .off) }))
  }

  // Secure Event Input stops every app, this one included, from seeing the
  // keypad (tested 2026-12-08). Show it on the keys and name the holder.
  private func checkSecureInput() {
    let holder = secureInputPID()
    guard holder != secureHolder else { return }
    secureHolder = holder
    if let holder {
      let name = NSRunningApplication(processIdentifier: holder)?.localizedName ?? "pid \(holder)"
      log("secure input on holder=\(name)")
      device.override = blockedColor
      notice.show("보안 입력 중이라 키패드가 막혔어: \(name)", seconds: 4)
    } else {
      log("secure input off")
      device.override = nil
    }
  }

  private func secureInputPID() -> Int32? {
    let root = IORegistryGetRootEntry(kIOMainPortDefault)
    guard let users = IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0)?
      .takeRetainedValue() as? [[String: Any]] else { return nil }
    for user in users {
      if let pid = user["kCGSSessionSecureInputPID"] as? Int, pid != 0 { return Int32(pid) }
    }
    return nil
  }

  // Input ---------------------------------------------------------------------

  private func onButton(_ name: String, _ action: String) {
    log("event button=\(name) action=\(action)")
    system.handle(name, action)
    if name == voiceButton {
      if action == "pressed" { Keys.voice(true) }
      if action == "released" { Keys.voice(false) }
    }
    if let slot = slots.first(where: { $0.button == name }) {
      tapOrHold(slot, action)
    } else if action == "pressed" {
      if let decision = decisions[name] { decide(decision) }
      if let text = quickReplies[name] { quickReply(text) }
      if ["Up", "Down", "Left", "Right"].contains(name) { thumbstick.handle(name) }
    }
  }

  // Hold fires once holdSeconds pass with the key still down; release before
  // that is a tap.
  private func tapOrHold(_ slot: Slot, _ action: String) {
    let b = slot.button
    if action == "pressed" {
      held[b] = false
      holdWork[b]?.cancel()
      holdWork[b] = after(holdSeconds) { [weak self] in
        self?.held[b] = true
        self?.holdSlot(slot)
      }
    } else if action == "released" {
      holdWork[b]?.cancel(); holdWork[b] = nil
      if held[b] != true { openSlot(b) }
    }
  }

  // Paseo ---------------------------------------------------------------------

  func openAgent(_ agentId: String) {
    guard let server = config.serverId else { notice.show("serverId 설정이 비어 있어"); return }
    let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
    let s = server.addingPercentEncoding(withAllowedCharacters: allowed) ?? server
    let a = agentId.addingPercentEncoding(withAllowedCharacters: allowed) ?? agentId
    if let url = URL(string: "paseo://h/\(s)/agent/\(a)") { NSWorkspace.shared.open(url) }
  }

  private func cycleSession(_ delta: Int) {
    guard !sessionOrder.isEmpty else { return }
    let index = sessionOrder.firstIndex(where: { $0 == currentSession }) ?? -1
    let next = ((index + delta) % sessionOrder.count + sessionOrder.count) % sessionOrder.count
    currentSession = sessionOrder[next]
    openAgent(sessionOrder[next])
  }

  // Opens a slot's session. Pressed again while that session (or one of its
  // waiting descendants) is on screen, it steps to the next descendant that
  // waits for a decision and finally back to the session itself.
  private func openSlot(_ button: String) {
    guard let target = slotTarget[button] else {
      notice.show("이 키에는 세션이 없어. 세션을 열고 길게 눌러 꽂아줘")
      return
    }
    let pending = slotPending[button] ?? []
    var nextId = target
    if !pending.isEmpty, let onScreen = visibleSession() {
      if onScreen == target {
        nextId = pending[0]
      } else if let i = pending.firstIndex(of: onScreen) {
        nextId = i + 1 < pending.count ? pending[i + 1] : target
      }
    }
    currentSession = nextId
    openAgent(nextId)
  }

  // Hold on a slot:
  //   empty slot, session on screen  -> pin it (white blink)
  //   another session on screen      -> refuse, keep the pin (red blink)
  //   slot's own session / no Paseo  -> clear the slot (red blink)
  // A cleared slot stays empty, without the lead fallback, until pinned again.
  private func holdSlot(_ slot: Slot) {
    let agentId = visibleSession()
    let target = slotTarget[slot.button]
    let red = RGB(r: 255, g: 0, b: 0)
    if let agentId, target == nil {
      setPin(slot.button, agentId)
      slotTarget[slot.button] = agentId
      log("slot=\(slot.button) pinned")
      blink(slot.key, RGB(r: 255, g: 255, b: 255))
    } else if let agentId, agentId != target {
      log("slot=\(slot.button) occupied, pin refused")
      blink(slot.key, red)
    } else if target != nil {
      setPin(slot.button, Control.EMPTY)
      slotTarget[slot.button] = nil
      log("slot=\(slot.button) cleared")
      blink(slot.key, red)
    } else {
      notice.show("꽂을 세션을 Paseo에서 먼저 열어줘")
    }
  }

  private func setPin(_ button: String, _ value: String?) {
    pins[button] = value
    pinsDefaults?.set(pins, forKey: Control.pinsKey)
    pinsDefaults?.synchronize()
  }

  // One flash, then the slot shows its state again.
  private func blink(_ key: Int, _ color: RGB) {
    blinking.insert(key)
    device.setKeyColors([key: color])
    after(0.6) { [weak self] in
      guard let self else { return }
      self.blinking.remove(key)
      self.lastKeyStates[key] = nil
      self.applyState(self.lastAgents, self.pendingRequests)
    }
  }

  // The Paseo window title is the name of the session on screen. A name shared
  // by several open agents prefers the session last opened from the keypad,
  // then the HQ lead; otherwise it refuses to guess.
  private func visibleSession() -> String? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.localizedName == "Paseo" else { return nil }
    let element = AXUIElementCreateApplication(app.processIdentifier)
    var window: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
          let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
    var title: CFTypeRef?
    guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success,
          let title = title as? String, !title.isEmpty else { return nil }
    let matches = lastAgents.filter { $0.name == title && $0.status != "closed" }
    if matches.count == 1 { return matches[0].id }
    if let current = matches.first(where: { $0.id == currentSession }) { return current.id }
    let leadMatches = matches.filter { $0.labels["role"] == "lead" }
    return leadMatches.count == 1 ? leadMatches[0].id : nil
  }

  // Sends the text to the session on screen. A person can only steer, which
  // joins a running turn without cancelling it.
  private func quickReply(_ text: String) {
    guard let agentId = visibleSession() else {
      notice.show("어느 세션인지 모르겠어. Paseo에서 세션을 열어줘")
      return
    }
    let done: (Bool) -> Void = { [weak self] ok in
      if !ok { self?.notice.show("보내지 못했어") }
      log("quick reply ok=\(ok)")
      if ok { self?.poll() }
    }
    if let bridge, bridge.live {
      bridge.command(["cmd": "send", "agentId": agentId, "text": text]) { ok, _ in done(ok) }
    } else {
      cli.run(["send", "--no-wait", "--behavior", "steer", agentId, text]) { ok, _ in done(ok) }
    }
  }

  // Answers the pending permission of the session on screen, or sends the
  // decision as a reply when there is none. Only a request id from fresh
  // state is sent: the daemon also reports success for unknown ids.
  private func decide(_ decision: Decision) {
    guard let agentId = visibleSession() else {
      notice.show("어느 세션인지 모르겠어. Paseo에서 세션을 열어줘")
      return
    }
    let fresh = (bridge?.live ?? false) || Date().timeIntervalSince(stateAt) < 10
    guard fresh else {
      notice.show("상태가 오래됐어. 잠시 뒤 다시 눌러줘")
      poll()
      return
    }
    guard let request = pendingRequests.first(where: { $0.agentId == agentId }) else {
      quickReply(decision.text)
      return
    }
    let verb = decision.allow ? "allow" : "deny"
    let done: (Bool) -> Void = { [weak self] ok in
      if !ok { self?.notice.show((decision.allow ? "허용" : "거부") + "하지 못했어") }
      log("permit \(verb) ok=\(ok)")
      if ok { self?.poll() }
    }
    if let bridge, bridge.live {
      bridge.command(["cmd": "permit", "agentId": request.agentId, "requestId": request.id, "allow": decision.allow]) { ok, _ in done(ok) }
    } else {
      cli.run(["permit", verb, request.agentId, request.id]) { ok, _ in done(ok) }
    }
  }

  // State ---------------------------------------------------------------------

  private func poll() {
    if bridge?.live == true || polling { return }
    polling = true
    cli.run(["ls", "-g", "--json"]) { [weak self] okAgents, agentsOut in
      self?.cli.run(["permit", "ls", "--json"]) { okPermits, permitsOut in
        guard let self else { return }
        self.polling = false
        guard okAgents, let list = decodeArray(agentsOut) else { return }
        let agents = list.filter { $0["archivedAt"] == nil || $0["archivedAt"] is NSNull }.compactMap(Agent.init)
        let permissions = (okPermits ? decodeArray(permitsOut) : nil)?.compactMap { json -> Permission? in
          guard let id = json["id"] as? String, let agentId = json["agentId"] as? String else { return nil }
          return Permission(id: id, agentId: agentId)
        } ?? []
        self.applyState(agents, permissions)
      }
    }
  }

  private func refreshWorkspaceRank() {
    cli.run(["workspace", "ls", "--json"]) { [weak self] ok, out in
      guard let self, ok, let list = decodeArray(out) else { return }
      var rank: [String: Int] = [:]
      for (i, ws) in list.enumerated() { if let id = ws["workspaceId"] as? String { rank[id] = i } }
      self.workspaceRank = rank
      self.archivedWorkspaces = Set(self.lastAgents.compactMap { $0.workspaceId }.filter { rank[$0] == nil })
    }
  }

  // An agent the keypad shows: not closed and not in an archived workspace. An
  // agent in a workspace not seen yet counts as shown and triggers a refresh.
  private func isShown(_ agent: Agent) -> Bool {
    if agent.status == "closed" { return false }
    guard let ws = agent.workspaceId else { return true }
    if archivedWorkspaces.contains(ws) { return false }
    if workspaceRank[ws] == nil && Date().timeIntervalSince(lastWorkspaceRefresh) > 5 {
      lastWorkspaceRefresh = Date()
      refreshWorkspaceRank()
    }
    return true
  }

  private func seen(_ id: String) -> Int {
    if let n = firstSeen[id] { return n }
    seenCounter += 1
    firstSeen[id] = seenCounter
    return seenCounter
  }

  private func isLead(_ agent: Agent, _ hq: String) -> Bool {
    agent.labels["role"] == "lead" && agent.labels["hq"] == hq
  }

  // decision: a permission is pending; running: working; done: idle with a
  // reply waiting; idle: nothing to show.
  private func stateOf(_ agents: [Agent], _ waiting: Set<String>) -> String {
    if agents.contains(where: { waiting.contains($0.id) }) { return "decision" }
    if agents.contains(where: { $0.status == "running" }) { return "running" }
    return agents.contains(where: { $0.status == "idle" }) ? "done" : "idle"
  }

  private func render(_ key: Int, _ state: String) {
    if blinking.contains(key) || lastKeyStates[key] == state { return }
    lastKeyStates[key] = state
    device.setKeyColors([key: statusColors[state] ?? .off])
    log("key=\(key) state=\(state)")
  }

  private func applyState(_ agents: [Agent], _ permissions: [Permission]) {
    pendingRequests = permissions
    lastAgents = agents
    stateAt = Date()
    let waiting = Set(permissions.map(\.agentId))

    // Session order: leads first (config order), then the other open agents
    // grouped by workspace, each keeping the position it had when first seen.
    var order: [String] = [], inOrder = Set<String>()
    for lead in leads {
      for agent in agents where isLead(agent, lead.hq) && isShown(agent) && !inOrder.contains(agent.id) {
        order.append(agent.id); inOrder.insert(agent.id)
      }
    }
    var workspaces: [String] = [], byWorkspace: [String: [String]] = [:]
    for agent in agents where isShown(agent) && !inOrder.contains(agent.id) {
      _ = seen(agent.id)
      let ws = agent.workspaceId ?? ""
      if byWorkspace[ws] == nil { byWorkspace[ws] = []; workspaces.append(ws) }
      byWorkspace[ws]!.append(agent.id)
    }
    workspaces.sort {
      let a = workspaceRank[$0] ?? Int.max, b = workspaceRank[$1] ?? Int.max
      return a != b ? a < b : $0 < $1
    }
    for ws in workspaces { order += byWorkspace[ws]!.sorted { seen($0) < seen($1) } }
    sessionOrder = order

    // Slots colour by their session plus every descendant (label
    // paseo.parent-agent-id); lead fallbacks also include the lead's hq.
    var byId: [String: Agent] = [:], children: [String: [Agent]] = [:]
    let listed = Set(agents.map(\.id))
    for agent in agents where isShown(agent) {
      byId[agent.id] = agent
      if let parent = agent.labels["paseo.parent-agent-id"] { children[parent, default: []].append(agent) }
    }
    for slot in slots {
      var id = pins[slot.button]
      let cleared = id == Control.EMPTY
      if cleared { id = nil }
      // Missing from one list is not proof the session is gone;
      // free the pin only when paseo inspect says archived or not found.
      if let pinned = id, !listed.contains(pinned) { confirmPinGone(slot.button, pinned) }
      let lead = leads.first { $0.button == slot.button }
      if id == nil, let lead, !cleared {
        // A daemon restart closes every session. Prefer an open lead, else open the
        // closed one, which Paseo still shows and resumes on the next message.
        id = agents.first { isLead($0, lead.hq) && byId[$0.id] != nil }?.id
          ?? agents.first { isLead($0, lead.hq) }?.id
      }
      slotTarget[slot.button] = id

      var family: [Agent] = [], inFamily = Set<String>()
      func add(_ agent: Agent?) {
        guard let agent, inFamily.insert(agent.id).inserted else { return }
        family.append(agent)
        for child in children[agent.id] ?? [] { add(child) }
      }
      if let id { add(byId[id]) }
      if id != nil, let lead, pins[slot.button] == nil {
        for agent in agents where byId[agent.id] != nil && agent.labels["hq"] == lead.hq { add(agent) }
      }
      var pending = family.filter { $0.id != id && waiting.contains($0.id) }.map(\.id)
      if let id, waiting.contains(id) { pending.insert(id, at: 0) }
      slotPending[slot.button] = pending
      render(slot.key, family.isEmpty ? "idle" : stateOf(family, waiting))
    }
  }

  private func confirmPinGone(_ button: String, _ agentId: String) {
    guard pinChecks.insert(agentId).inserted else { return }
    cli.run(["inspect", agentId, "--json"]) { [weak self] ok, out in
      guard let self else { return }
      self.pinChecks.remove(agentId)
      var gone = false
      if ok {
        if let info = (try? JSONSerialization.jsonObject(with: Data(out.utf8))) as? [String: Any] {
          gone = info["Archived"] as? Bool == true || (info["ArchivedAt"] != nil && !(info["ArchivedAt"] is NSNull))
        }
      } else {
        gone = out.contains("AGENT_NOT_FOUND")
      }
      if gone && self.pins[button] == agentId {
        self.setPin(button, nil)
        self.slotTarget[button] = nil
        log("slot=\(button) freed")
      }
    }
  }

  var debugState: String {
    "bridge=\(bridge?.summary ?? "none") agents=\(lastAgents.count) pending=\(pendingRequests.count) targets=\(slotTarget) device=\(device.connected) paints=\(device.paints)"
  }
}
