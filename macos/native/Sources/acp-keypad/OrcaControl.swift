import AppKit
import ApplicationServices
import IOKit.hid
import KeypadCore

// Keys -> Orca and Orca state -> key colours
// (openspec/changes/keypad-orca-adapter). Orca stays the runtime: this opens
// views through the public CLI and Orca's own links, polls `worktree ps` for
// state, and types only into the composer or question the person is looking at.
final class OrcaControl: KeypadControl {
  static let bundleId = "com.stablyai.orca"
  static let pinsKey = "agentControlPlane.slots.orca"
  let pinButtons = ["4", "5"]
  let holdSeconds = 1.0, pollSeconds = 5.0, questionSeconds = 15.0, staleSeconds = 20.0
  let blinkSeconds = 30.0, secureInputSeconds = 3.0
  let colors: [SlotState: RGB] = [
    .unavailable: RGB(r: 255, g: 255, b: 255),
    .waiting: RGB(r: 255, g: 255, b: 0),
    .failed: RGB(r: 255, g: 0, b: 0),
    .finished: RGB(r: 0, g: 255, b: 0),
    .working: RGB(r: 0, g: 0, b: 255),
    .idle: .off,
  ]

  private let device: Tartarus
  private let cli: PaseoCLI
  private let notice = Notice()
  private let system = SystemActions()
  private let thumbstick = Thumbstick()
  private let botKeys: [BotKey]
  private let defaults = UserDefaults(suiteName: Control.pinsDomain)
  private var pins: [String: String]
  private var timers: [Timer] = []

  private var bots: [String: OrcaBot] = [:]  // by bot id
  private var questions: [String: [OpenQuestion]] = [:]  // by bot id, longest wait first
  private var workspaces: [OrcaWorkspace] = []
  private var lastGoodPoll = Date.distantPast
  private var workspacesReadAt = Date.distantPast  // when the shown poll started
  private var pollStarted: Date?
  private var pollWaiters: [(Bool) -> Void] = []
  private var pollAgain = false

  private var opening = false
  private var nextOpen: Target?
  private var opened: (workspace: String, at: Date)?
  private var shownItem: (bot: String, question: OpenQuestion)?  // the last view opened, when it was an item

  private var states: [String: SlotState] = [:]
  private var waitingSince: [String: Date] = [:]
  private var flashes: [String: RGB] = [:]
  private var sent: [Int: RGB] = [:]
  private var blinkOn = true
  private var resendAt = Date.distantPast, resendDelay = 5.0

  private var locked = false
  private var holder: (pid: Int32, since: Date)?
  private var holdWork: [String: DispatchWorkItem] = [:]
  private var typing = 0  // changes on every key press, so a late retry is dropped
  private var chord = AnswerChord()

  init(config: KeypadConfig, device: Tartarus, cli: PaseoCLI) {
    self.device = device
    self.cli = cli
    botKeys = (config.bots ?? []).filter { ["1", "2", "3"].contains($0.button) }.sorted { $0.button < $1.button }
    let stored = UserDefaults(suiteName: Control.pinsDomain)?.dictionary(forKey: Self.pinsKey) ?? [:]
    pins = stored.compactMapValues { $0 as? String }
  }

  // Lifecycle -----------------------------------------------------------------

  func start() {
    device.onButton = { [weak self] name, action in self?.onButton(name, action) }
    device.onAttach = { [weak self] in self?.resume() }
    every(pollSeconds) { [weak self] in self?.poll(); self?.resendFrame() }
    every(questionSeconds) { [weak self] in self?.readQuestions() }
    every(60) { [weak self] in self?.refreshBots() }
    every(0.5) { [weak self] in self?.tick() }
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
      log("wake")
      after(2) { self?.resume() }
    }
    if !canListen { notice.show("키패드를 읽을 수 없어. 시스템 설정에서 ACP Keypad의 입력 모니터링을 켜줘", seconds: 6) }
    if botKeys.isEmpty { log("no bots in config/local/keypad.json") }
    refreshBots()
    readQuestions()
    poll()
    render()
    log("started bots=\(botKeys.count) pins=\(pins.count)")
  }

  func stop() {
    system.switcher.close()
    device.restore()
    log("stopped")
  }

  private func every(_ seconds: Double, _ block: @escaping () -> Void) {
    let timer = Timer(timeInterval: seconds, repeats: true) { _ in block() }
    RunLoop.main.add(timer, forMode: .common)
    timers.append(timer)
  }

  // Attach, wake and unlock: the device may have lost its colours and the
  // state is old.
  private func resume() {
    device.suppress(true)
    chord = AnswerChord()
    sent = [:]
    for button in waitingSince.keys { waitingSince[button] = Date() }
    render()
    refreshBots()
    readQuestions()
    poll(again: true)
  }

  private func tick() {
    let nowLocked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    if nowLocked != locked {
      locked = nowLocked
      log("screen locked=\(locked)")
      if !locked { resume() }
    }
    checkSecureInput()
    blinkOn.toggle()
    render()
  }

  // Password fields hold Secure Event Input for seconds and the lock screen as
  // long as it is up; only a longer hold by an app is worth showing.
  private func checkSecureInput() {
    let pid = secureInputPID()
    let app = pid.flatMap { NSRunningApplication(processIdentifier: $0) }
    guard let pid, !locked, app?.bundleIdentifier != "com.apple.loginwindow" else {
      holder = nil
      if device.override != nil { log("secure input off"); device.override = nil }
      return
    }
    if holder?.pid != pid { holder = (pid, Date()) }
    guard device.override == nil, let holder, Date().timeIntervalSince(holder.since) > secureInputSeconds else { return }
    let name = app?.localizedName ?? "pid \(pid)"
    log("secure input on holder=\(name)")
    chord = AnswerChord()  // a release of Mode may be lost now
    device.override = RGB(r: 255, g: 0, b: 255)
    notice.show("보안 입력 중이라 키패드가 막혔어: \(name)", seconds: 4)
  }

  private var canListen: Bool { IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted }

  private func resendFrame() {
    guard device.unsent, device.connected, canListen else { resendDelay = 5; return }
    guard Date() >= resendAt else { return }
    resendDelay = min(resendDelay * 2, 60)
    resendAt = Date().addingTimeInterval(resendDelay)
    device.paintNow()
  }

  // Input ---------------------------------------------------------------------

  private func onButton(_ name: String, _ action: String) {
    log("event button=\(name) action=\(action)")
    if action == "pressed" { typing += 1 }
    switch chord.step(name, action) {
    case .answer(let number): answer(number); return
    case .ignore: return
    case .pass: break
    }
    switch name {
    case "1", "2", "3":
      if action == "pressed" { openBot(name) }
    case "4", "5":
      tapOrHold(name, action)
    case "6":
      if action == "pressed" { acceptSuggestion() }
    case "10":
      if action == "pressed" { Keys.stroke(Keys.cmd, "t") }
    case "11", "12", "13", "14":
      if action == "pressed", let phrase = decisionPhrases[name] { insert(phrase) }
    case "20":
      if action == "pressed" { Keys.voice(true) }
      if action == "released" { Keys.voice(false) }
    case "Up", "Down", "Left", "Right":
      if action == "pressed" { move(name) }
    default:
      system.handle(name, action)
    }
  }

  // Left and Right step through the open chats and tabs of the workspace or bot
  // on screen, Up and Down through workspaces.
  private func move(_ direction: String) {
    guard orcaInFront else { thumbstick.handle(direction); return }
    switch direction {
    case "Left": Keys.stroke([Keys.cmd, Keys.shift], "[")
    case "Right": Keys.stroke([Keys.cmd, Keys.shift], "]")
    default:
      guard fresh else { stateTooOld(); return }
      if let target = walkTarget(workspaces, bots: orderedBots, onScreen: onScreen, delta: direction == "Up" ? -1 : 1) { open(target) }
    }
  }

  private func tapOrHold(_ button: String, _ action: String) {
    if action == "pressed" {
      holdWork[button]?.cancel()
      holdWork[button] = after(holdSeconds) { [weak self] in
        self?.holdWork[button] = nil
        self?.holdPin(button)
      }
    } else if action == "released", let work = holdWork.removeValue(forKey: button) {
      work.cancel()
      openPin(button)
    }
  }

  // Slots ---------------------------------------------------------------------

  private var orderedBots: [OrcaBot] { botKeys.compactMap { bots[$0.id] } }
  private var fresh: Bool { Date().timeIntervalSince(lastGoodPoll) < staleSeconds }

  private func stateTooOld() {
    notice.show("Orca 상태를 아직 못 읽었어. 잠시 뒤 다시 눌러줘")
    poll(again: true)
  }

  private func openBot(_ button: String) {
    guard let key = botKeys.first(where: { $0.button == button }) else { notice.show("이 키에 연결된 봇이 없어"); return }
    guard launchIfNeeded() else { return }
    // A Home Chat id stays valid, so it opens even on old state.
    guard let bot = bots[key.id], let target = botTarget(
      bot, in: fresh ? workspaces : [], questions: questions[key.id] ?? [], onScreen: orcaInFront ? onScreen : nil,
      shown: shownItem?.bot == key.id ? shownItem?.question : nil) else {
      notice.show("봇의 홈 채팅을 찾지 못했어")
      refreshBots()
      return
    }
    open(target)
  }

  private func openPin(_ button: String) {
    guard let pin = pins[button] else { notice.show("작업 공간을 열고 이 키를 길게 눌러 꽂아줘"); return }
    guard launchIfNeeded() else { return }
    guard fresh else { stateTooOld(); return }
    guard let workspace = workspaces.first(where: { $0.id == pin }), let target = target(for: workspace, bots: orderedBots) else {
      notice.show("꽂아 둔 작업 공간이 없어졌어. 길게 눌러 비워줘")
      return
    }
    open(target)
  }

  // Hold clears a pin, or pins the workspace on screen to an empty key.
  private func holdPin(_ button: String) {
    if pins[button] != nil {
      setPin(button, nil)
      log("slot=\(button) cleared")
      flash(button, RGB(r: 255, g: 0, b: 0))
      return
    }
    guard orcaInFront, !opening else { notice.show("꽂을 작업 공간을 Orca에서 먼저 열어줘"); return }
    poll { [weak self] ok in
      guard let self else { return }
      guard ok, let workspace = self.workspaces.first(where: \.isActive), target(for: workspace, bots: self.orderedBots) != nil else {
        self.notice.show("이 화면은 꽂을 수 없어")
        self.flash(button, RGB(r: 255, g: 0, b: 0))
        return
      }
      self.setPin(button, workspace.id)
      log("slot=\(button) pinned")
      self.flash(button, RGB(r: 255, g: 255, b: 255))
    }
  }

  private func setPin(_ button: String, _ id: String?) {
    pins[button] = id
    defaults?.set(pins, forKey: Self.pinsKey)
    defaults?.synchronize()
  }

  // Opening -------------------------------------------------------------------

  private var orcaInFront: Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.bundleId }
  private var orcaRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleId).isEmpty }

  // The workspace on screen: the one just opened until a poll that started
  // after it, then what Orca says.
  private var onScreen: String? {
    if let opened, opening || workspacesReadAt < opened.at { return opened.workspace }
    return workspaces.first(where: \.isActive)?.id
  }

  private func bringOrcaForward() {
    guard !orcaInFront, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleId) else { return }
    let options = NSWorkspace.OpenConfiguration()
    options.activates = true
    NSWorkspace.shared.openApplication(at: url, configuration: options)
  }

  // A key on a closed Orca only starts it.
  private func launchIfNeeded() -> Bool {
    if orcaRunning { return true }
    notice.show("Orca를 켜는 중이야. 켜지면 다시 눌러줘", seconds: 3)
    bringOrcaForward()
    return false
  }

  // One open at a time; of the presses made meanwhile only the last one counts.
  private func open(_ target: Target) {
    bringOrcaForward()
    nextOpen = target
    if case .item(_, let bot, let question) = target { shownItem = (bot, question) } else { shownItem = nil }
    opened = target.workspaceId.map { ($0, Date()) }
    if !opening { runNextOpen() }
  }

  private func runNextOpen() {
    guard let target = nextOpen else { return }
    nextOpen = nil
    opening = true
    let args: [String]
    var pane: String?
    switch target {
    case .item(_, let bot, let question):
      openItem(question.item, of: bot)
      return
    case .homeChat(_, let bot, let chat):
      args = ["bot", "chats", "open", chat, "--bot", bot, "--focus", "--json"]
    case .workspace(let id, let terminalPane):
      args = ["worktree", "activate", "--worktree", "id:\(id)", "--json"]
      pane = terminalPane
    }
    cli.run(args, timeout: 8) { [weak self] ok, _ in
      guard let self else { return }
      if ok, let pane, self.nextOpen == nil {
        self.showTerminal(pane) { self.finishOpen(true) }
      } else {
        self.finishOpen(ok)
      }
    }
  }

  // The CLI has no command that shows an item; Orca's own link does.
  private func openItem(_ item: Int, of bot: String) {
    guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleId),
          let link = URL(string: "orca://bot/\(bot)?botItem=\(item)") else { finishOpen(false); return }
    let options = NSWorkspace.OpenConfiguration()
    options.activates = true
    let started = Date()
    NSWorkspace.shared.open([link], withApplicationAt: app, configuration: options) { [weak self] _, error in
      // The link is taken at once but the item shows a little later; until then
      // an answer would still go to the question that was on screen before.
      after(0.7) {
        guard let self else { return }
        if error == nil { self.focusItem(item, openedAt: started) }
        self.finishOpen(error == nil)
      }
    }
  }

  // Orca leaves the focus in the chat composer when an item pane was already
  // open, and then Mode with 1-4 is refused. Only the item a bot key just opened
  // gets the focus, and only when its number is the one on screen. Someone who
  // started to type meanwhile keeps the cursor.
  private func focusItem(_ item: Int, openedAt started: Date) {
    guard nextOpen == nil, let window = frontWindow() else { log("item focus skipped"); return }
    switch itemFocus(item, in: window) {
    case .notShown: log("item focus not confirmed")
    case .inPlace: log("item focus in place")
    case .move(let pane):
      let sinceKey = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
      guard let element = pane.element, orcaInFront, sinceKey > Date().timeIntervalSince(started) else { log("item focus left, typing"); return }
      let result = AXUIElementSetAttributeValue(element as! AXUIElement, kAXFocusedAttribute as CFString, kCFBooleanTrue)
      log("item focus moved ok=\(result == .success)")
    }
  }

  private func showTerminal(_ pane: String, _ done: @escaping () -> Void) {
    cli.run(["terminal", "list", "--json"], timeout: 8) { [weak self] ok, out in
      guard let self, ok, let handle = parseTerminalHandle(Data(out.utf8), paneKey: pane) else { done(); return }
      self.cli.run(["terminal", "switch", "--terminal", handle, "--json"], timeout: 8) { _, _ in done() }
    }
  }

  private func finishOpen(_ ok: Bool) {
    opening = false
    log("open ok=\(ok)")
    if nextOpen != nil { runNextOpen(); return }
    if let workspace = opened?.workspace { opened = ok ? (workspace, Date()) : nil }
    if !ok {
      shownItem = nil
      notice.show("Orca에서 열지 못했어")
      refreshBots()
    }
    poll(again: true)
    readQuestions()
  }

  // Typing into the composer in front -----------------------------------------

  private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
  }

  // The focused chat composer of Orca, only while Orca is in front.
  private func composer() -> AXUIElement? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == Self.bundleId else { return nil }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    guard let focused = attribute(root, kAXFocusedUIElementAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() else {
      // Electron builds its accessibility tree only when asked; ready for the
      // next press.
      AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
      return nil
    }
    let element = focused as! AXUIElement
    let classes = attribute(element, "AXDOMClassList") as? [String] ?? []
    return isChatComposer(role: attribute(element, kAXRoleAttribute) as? String, domClasses: classes) ? element : nil
  }

  private func composerForTyping() -> AXUIElement? {
    if !opening, let composer = composer() { return composer }
    notice.show(opening ? "화면을 여는 중이야. 잠시 뒤 다시 눌러줘" : "Orca 채팅 입력창을 먼저 눌러줘")
    log("typing refused opening=\(opening)")
    return nil
  }

  // Inserts and never submits. A Korean syllable still being composed swallows
  // the event (design.md Appendix C): when the composer did not change, Right
  // ends the composition and the phrase goes in once more.
  private func insert(_ phrase: String) {
    guard let composer = composerForTyping() else { return }
    let before = attribute(composer, kAXValueAttribute) as? String
    Keys.type(phrase)
    guard let before else { return }
    let press = typing
    func check(_ left: Int) {
      after(0.1) { [weak self] in
        guard let self, self.typing == press, let now = self.composer(), CFEqual(now, composer),
              self.attribute(now, kAXValueAttribute) as? String == before else { return }
        if left > 1 { check(left - 1); return }
        log("phrase retried")
        Keys.stroke([], "right")
        after(0.1) { if self.typing == press, self.composer() != nil { Keys.type(phrase) } }
      }
    }
    check(5)
  }

  // Without a suggestion Tab moves the focus to the next button; put it back.
  private func acceptSuggestion() {
    guard composerForTyping() != nil else { return }
    let press = typing
    Keys.stroke([], "tab")
    after(0.2) { [weak self] in
      guard let self, self.typing == press, self.orcaInFront, self.composer() == nil else { return }
      Keys.stroke(Keys.shift, "tab")
      self.notice.show("받을 제안이 없어")
    }
  }

  // Answering the question in front -------------------------------------------

  // Mode with 1-4 presses the number Orca shows on that option. It submits, so
  // it goes out only when the tree says one question on screen takes it now.
  private func answer(_ number: Int) {
    guard !opening else { notice.show("화면을 여는 중이야. 잠시 뒤 다시 눌러줘"); return }
    guard orcaInFront, let window = frontWindow() else {
      log("answer refused front=\(orcaInFront)")
      notice.show("답할 질문이 화면에 없어")
      return
    }
    let check = checkQuestion(window)
    log("answer key=\(number) check=\(check)")
    switch check {
    case .options(let count) where number <= count:
      Keys.stroke([], String(number))
      after(1) { [weak self] in self?.readQuestions(); self?.poll(again: true) }
    case .options(let count): notice.show(count == 0 ? "고를 선택지가 없어" : "선택지는 \(count)번까지야")
    case .noCard: notice.show("답할 질문이 화면에 없어")
    case .severalCards: notice.show("질문이 둘 이상 보여서 고르지 않았어")
    case .cursorInField: notice.show("커서가 입력 칸에 있어. 질문 카드를 먼저 눌러줘")
    case .focusElsewhere: notice.show("질문 카드를 먼저 눌러줘")
    case .sending: notice.show("답을 보내는 중이야")
    }
  }

  // Orca's focused window as the accessibility tree shows it at this moment.
  private func frontWindow() -> ScreenNode? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == Self.bundleId else { return nil }
    return readFocusedWindow(of: app.processIdentifier)
  }

  // State ---------------------------------------------------------------------

  // again: the state was changed just now, so a poll already running is not
  // enough. done runs after a poll that started after this call.
  private func poll(again: Bool = false, _ done: ((Bool) -> Void)? = nil) {
    if let started = pollStarted, Date().timeIntervalSince(started) < 10 {
      if let done { pollWaiters.append(done) }
      pollAgain = pollAgain || again || done != nil
      return
    }
    guard !locked, orcaRunning else { done?(false); render(); return }
    var waiters = pollWaiters
    pollWaiters = []
    if let done { waiters.append(done) }
    let started = Date()
    pollStarted = started
    cli.run(["worktree", "ps", "--limit", "500", "--json"], timeout: 4) { [weak self] ok, out in
      guard let self, self.pollStarted == started else { waiters.forEach { $0(false) }; return }
      self.pollStarted = nil
      let parsed = ok ? parseWorkspaces(Data(out.utf8)) : nil
      if let parsed {
        self.workspaces = parsed
        self.workspacesReadAt = started
        self.lastGoodPoll = Date()
      }
      self.render()
      waiters.forEach { $0(parsed != nil) }
      if self.pollAgain || !self.pollWaiters.isEmpty {
        self.pollAgain = false
        self.poll()
      }
    }
  }

  // Names change and Home Chats can be replaced; bot ids do not.
  private func refreshBots() {
    guard !locked, orcaRunning, !botKeys.isEmpty else { return }
    cli.run(["bot", "list", "--json"], timeout: 8) { [weak self] ok, out in
      guard let self, ok, let names = parseBotNames(Data(out.utf8)) else { return }
      for key in self.botKeys {
        guard let name = names[key.id] else { self.bots[key.id] = nil; continue }
        self.bots[key.id] = OrcaBot(id: key.id, name: name, homeChat: self.bots[key.id]?.homeChat)
        self.cli.run(["bot", "chats", "--bot", key.id, "--json"], timeout: 8) { [weak self] ok, out in
          guard let self, ok, let chat = parseHomeChat(Data(out.utf8)) else { return }
          self.bots[key.id]?.homeChat = chat
          self.render()
        }
      }
    }
  }

  // Item questions are one command per bot, so they are read less often than
  // `worktree ps`. A failed read keeps the last answer: dropping the yellow would
  // hide a question nobody answered.
  private func readQuestions() {
    guard !locked, orcaRunning else { return }
    for key in botKeys {
      cli.run(["bot", "item", "list", "--bot", key.id, "--status", "needs-you", "--limit", "100", "--json"], timeout: 8) { [weak self] ok, out in
        guard let self, ok, let open = parseOpenQuestions(Data(out.utf8)) else { return }
        self.questions[key.id] = open
        self.render()
      }
    }
  }

  private func state(of button: String) -> SlotState {
    if !fresh { return .unavailable }
    if pinButtons.contains(button) { return pins[button].map { pinState($0, in: workspaces) } ?? .idle }
    guard let key = botKeys.first(where: { $0.button == button }), let bot = bots[key.id] else { return .unavailable }
    return botState(bot, in: workspaces, openQuestion: questions[key.id]?.isEmpty == false)
  }

  // A new yellow blinks for a while, because a steady one is easy to miss.
  private func render() {
    var changes: [Int: RGB] = [:]
    for key in 1...5 {
      let button = String(key)
      let state = state(of: button)
      if states[button] != state {
        states[button] = state
        waitingSince[button] = state == .waiting ? Date() : nil
        log("key=\(button) state=\(state.rawValue)")
      }
      var color = colors[state] ?? .off
      if let since = waitingSince[button], Date().timeIntervalSince(since) < blinkSeconds, !blinkOn { color = .off }
      if let flash = flashes[button] { color = flash }
      if sent[key] != color { sent[key] = color; changes[key] = color }
    }
    if !changes.isEmpty { device.setKeyColors(changes) }
  }

  private func flash(_ button: String, _ color: RGB) {
    flashes[button] = color
    render()
    after(0.6) { [weak self] in
      self?.flashes[button] = nil
      self?.render()
    }
  }

  var debugState: String {
    "orca running=\(orcaRunning) fresh=\(fresh) workspaces=\(workspaces.count) bots=\(bots.count) pins=\(pins.count) locked=\(locked) device=\(device.connected) unsent=\(device.unsent) paints=\(device.paints)"
  }
}
