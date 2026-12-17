import XCTest
@testable import KeypadCore

final class OrcaTests: XCTestCase {
  let bot = OrcaBot(id: "b1", name: "Alpha", homeChat: "home-a")
  let other = OrcaBot(id: "b2", name: "Beta", homeChat: "home-b")

  func agent(_ session: String = "s", _ state: String = "done", _ outcome: String? = "success", unread: Bool = false,
             at: Double = 0, pane: String = "structured-agent-session-x:1") -> OrcaAgent {
    OrcaAgent(sessionId: session, paneKey: pane, state: state, outcome: outcome, unread: unread, startedAt: at)
  }
  func home(_ bot: OrcaBot, _ agents: [OrcaAgent] = []) -> OrcaWorkspace {
    OrcaWorkspace(id: "folder:\(bot.id)", path: "/bots/\(bot.id)", bot: bot.name, isBotHome: true, isActive: false, agents: agents)
  }
  func space(_ id: String, bot: String? = nil, _ agents: [OrcaAgent]) -> OrcaWorkspace {
    OrcaWorkspace(id: id, path: "/w/\(id)", bot: bot, isBotHome: false, isActive: false, agents: agents)
  }

  // Parsing

  func testParsesWorkspacesAndDropsArchived() {
    let json = """
    {"ok":true,"result":{"worktrees":[
      {"worktreeId":"folder:1","path":"/b","bot":"Alpha","botHome":true,"isActive":true,"isArchived":false,
       "agents":[{"orcaSessionId":"home-a","paneKey":"structured-agent-session-home-a:1","state":"done",
                  "stateStartedAt":1797477329885,"mainAgent":{"outcome":"failure"},"activity":{"unread":true}}]},
      {"worktreeId":"r::/w","path":"/w","isActive":false,"isArchived":false,"agents":[]},
      {"worktreeId":"r::/old","isArchived":true,"agents":[]}]}}
    """
    let rows = parseWorkspaces(Data(json.utf8))
    XCTAssertEqual(rows?.map(\.id), ["folder:1", "r::/w"])
    XCTAssertEqual(rows?[0].agents, [agent("home-a", "done", "failure", unread: true, at: 1797477329885, pane: "structured-agent-session-home-a:1")])
    XCTAssertEqual(rows?[0].isBotHome, true)
    XCTAssertNil(rows?[1].bot)
  }

  func testBadAnswersAreNotState() {
    XCTAssertNil(parseWorkspaces(Data()))
    XCTAssertNil(parseWorkspaces(Data("not json".utf8)))
    XCTAssertNil(parseWorkspaces(Data(#"{"ok":false,"error":{"code":"x"}}"#.utf8)))
    XCTAssertNil(parseWorkspaces(Data(#"{"ok":true,"result":{}}"#.utf8)))
  }

  func testBotNamesHomeChatAndTerminalHandle() {
    XCTAssertEqual(parseBotNames(Data(#"{"ok":true,"result":{"bots":[{"id":"b1","name":"Alpha"}]}}"#.utf8)), ["b1": "Alpha"])
    let chats = #"{"ok":true,"result":{"chats":[{"id":"x","home":false},{"id":"old","home":true,"closed":true},{"id":"h","home":true,"closed":false}]}}"#
    XCTAssertEqual(parseHomeChat(Data(chats.utf8)), "h")
    let one = #"{"ok":true,"result":{"terminals":[{"handle":"t1","paneKey":"a:1"},{"handle":"t2","paneKey":"b:1"}]}}"#
    XCTAssertEqual(parseTerminalHandle(Data(one.utf8), paneKey: "b:1"), "t2")
    XCTAssertNil(parseTerminalHandle(Data(one.utf8), paneKey: "c:1"))
    let two = #"{"ok":true,"result":{"terminals":[{"handle":"t1","paneKey":"a:1"},{"handle":"t2","paneKey":"a:1"}]}}"#
    XCTAssertNil(parseTerminalHandle(Data(two.utf8), paneKey: "a:1"))
  }

  func testProviderDefaultsToPaseo() {
    XCTAssertEqual(Provider(setting: nil), .paseo)
    XCTAssertEqual(Provider(setting: "Orca!"), .paseo)
    XCTAssertEqual(Provider(setting: "orca"), .orca)
  }

  // Colours

  func testWorkerWaitingBeatsEverything() {
    for state in ["waiting", "blocked"] {
      let rows = [home(bot, [agent("home-a", "done", "failure", unread: true)]), space("w", bot: "Alpha", [agent("s", state, nil)])]
      XCTAssertEqual(botState(bot, in: rows), .waiting)
    }
  }

  func testOpenQuestionStaysYellowOverEverythingUntilAnswered() {
    let read = [home(bot, [agent("home-a")])]
    let answered = [home(bot, [agent("home-a", unread: true)])]
    let working = [home(bot, [agent("home-a", "working", nil)]), space("w", bot: "Alpha", [agent("s", "working", nil)])]
    for rows in [read, answered, working] { XCTAssertEqual(botState(bot, in: rows, openQuestion: true), .waiting) }
    XCTAssertEqual(botState(bot, in: read), .idle)
    XCTAssertEqual(botState(bot, in: working), .working)
    XCTAssertEqual(botState(bot, in: [], openQuestion: true), .unavailable)
  }

  func testReadsOpenItemQuestionsLongestWaitFirst() {
    func open(_ items: String) -> [Int]? {
      parseOpenQuestions(Data(#"{"ok":true,"result":{"items":[\#(items)]}}"#.utf8), now: Date(timeIntervalSince1970: 1000))?.map(\.item)
    }
    XCTAssertEqual(open(""), [])
    XCTAssertEqual(open(#"{"number":7,"status":"needs_you","snoozedUntil":null}"#), [7])
    XCTAssertEqual(open(#"{"number":7,"status":"needs_you","snoozedUntil":1000001}"#), [])
    XCTAssertEqual(open(#"{"number":7,"status":"needs_you","snoozedUntil":999999}"#), [7])
    XCTAssertEqual(open(#"{"number":7,"status":"in_progress","snoozedUntil":null}"#), [])
    // Asked order, not item order, and by number: e99 is before e100.
    XCTAssertEqual(open(#"""
      {"number":1,"status":"needs_you"},
      {"number":2,"status":"needs_you","question":{"eventId":"e100"},"lastEventId":"e101"},
      {"number":3,"status":"needs_you","question":{"eventId":"e99"},"lastEventId":"e200"}
      """#), [3, 2, 1])
    XCTAssertNil(parseOpenQuestions(Data(#"{"ok":false}"#.utf8)))
    XCTAssertNil(parseOpenQuestions(Data()))
  }

  func testHomeAnsweredWhileWorkersRunIsFinished() {
    let rows = [home(bot, [agent("home-a", unread: true)]), space("w", bot: "Alpha", [agent("s", "working", nil)])]
    XCTAssertEqual(botState(bot, in: rows), .finished)
  }

  func testFailureAndStoppedTurns() {
    XCTAssertEqual(botState(bot, in: [home(bot, [agent("home-a", "done", "failure", unread: true)])]), .failed)
    XCTAssertEqual(botState(bot, in: [home(bot, [agent("home-a", "done", "failure", unread: false)])]), .idle)
    for outcome in ["interruption", "cancellation"] {
      XCTAssertEqual(botState(bot, in: [home(bot, [agent("home-a", "done", outcome, unread: true)])]), .idle)
    }
  }

  func testUnreadWorkerOrSecondChatDoesNotTurnTheBotGreen() {
    let rows = [home(bot, [agent("home-a"), agent("second", unread: true)]), space("w", bot: "Alpha", [agent("s", unread: true)])]
    XCTAssertEqual(botState(bot, in: rows), .idle)
  }

  func testWorkerRunningIsWorkingAndOtherBotsDoNotCount() {
    let rows = [home(bot, [agent("home-a")]), home(other), space("w", bot: "Beta", [agent("s", "working", nil)])]
    XCTAssertEqual(botState(bot, in: rows), .idle)
    XCTAssertEqual(botState(other, in: rows), .working)
  }

  func testMissingBotOrPinIsUnavailable() {
    XCTAssertEqual(botState(bot, in: []), .unavailable)
    XCTAssertEqual(botState(OrcaBot(id: "b1", name: "Alpha"), in: [home(bot)]), .unavailable)
    XCTAssertEqual(pinState("gone", in: [home(bot)]), .unavailable)
  }

  func testPinCountsAllItsAgents() {
    XCTAssertEqual(pinState("w", in: [space("w", [agent(), agent("t", unread: true)])]), .finished)
  }

  // Movement

  func testBotKeyOpensHomeFromElsewhere() {
    let rows = [home(bot), space("w", bot: "Alpha", [agent("s", "waiting", nil)])]
    let expected = Target.homeChat(workspace: "folder:b1", bot: "b1", chat: "home-a")
    XCTAssertEqual(botTarget(bot, in: rows, onScreen: nil), expected)
    XCTAssertEqual(botTarget(bot, in: rows, onScreen: "somewhere"), expected)
    XCTAssertEqual(botTarget(bot, in: [], onScreen: nil), .homeChat(workspace: nil, bot: "b1", chat: "home-a"))
    XCTAssertNil(botTarget(OrcaBot(id: "b1", name: "Alpha"), in: rows, onScreen: nil))
  }

  func testBotKeyStepsThroughWaitingLongestFirstThenHome() {
    let rows = [home(bot), space("late", bot: "Alpha", [agent("s", "waiting", nil, at: 20)]),
                space("early", bot: "Alpha", [agent("s", "blocked", nil, at: 10, pane: "tab:leaf")]),
                space("busy", bot: "Alpha", [agent("s", "working", nil, at: 1)]),
                space("foreign", bot: "Beta", [agent("s", "waiting", nil, at: 1)])]
    XCTAssertEqual(botTarget(bot, in: rows, onScreen: "folder:b1"), .workspace("early", terminalPane: "tab:leaf"))
    XCTAssertEqual(botTarget(bot, in: rows, onScreen: "early"), .workspace("late", terminalPane: nil))
    XCTAssertEqual(botTarget(bot, in: rows, onScreen: "late")?.workspaceId, "folder:b1")
    XCTAssertEqual(botTarget(bot, in: rows, onScreen: "busy")?.workspaceId, "folder:b1")
  }

  func testBotKeyStepsThroughItemsThenWaitingChatsThenHome() {
    let rows = [home(bot), space("w", bot: "Alpha", [agent("s", "waiting", nil)])]
    let old = OpenQuestion(item: 9, asked: 1), new = OpenQuestion(item: 2, asked: 5)
    func press(_ onScreen: String?, _ shown: OpenQuestion? = nil, _ questions: [OpenQuestion]? = nil) -> Target? {
      botTarget(bot, in: rows, questions: questions ?? [old, new], onScreen: onScreen, shown: shown)
    }
    func item(_ question: OpenQuestion) -> Target { .item(workspace: "folder:b1", bot: "b1", question: question) }
    let homeChat = Target.homeChat(workspace: "folder:b1", bot: "b1", chat: "home-a")
    XCTAssertEqual(press(nil), item(old))
    XCTAssertEqual(press("somewhere"), item(old))
    XCTAssertEqual(press("folder:b1", old), item(new))
    XCTAssertEqual(press("folder:b1", new), .workspace("w", terminalPane: nil))
    XCTAssertEqual(press("w"), homeChat)
    XCTAssertEqual(press("folder:b1"), item(old))
    // The shown item was answered meanwhile.
    XCTAssertEqual(press("folder:b1", old, [new]), item(new))
    XCTAssertEqual(press("folder:b1", new, []), .workspace("w", terminalPane: nil))
    XCTAssertEqual(botTarget(bot, in: [home(bot)], questions: [old], onScreen: "folder:b1", shown: old), homeChat)
    XCTAssertEqual(botTarget(bot, in: [], questions: [old], onScreen: nil), .item(workspace: nil, bot: "b1", question: old))
  }

  func testWalkSkipsEmptyAndUnopenableWorkspaces() {
    let rows = [space("z", [agent()]), space("empty", []), space("a", [agent()]), space("w", bot: "Alpha", [agent()]),
                home(other), home(bot), space("folder:plain", [agent()]), home(OrcaBot(id: "b3", name: "Gamma"), [agent()])]
    XCTAssertEqual(walkOrder(rows, bots: [bot, other]).map(\.id), ["folder:b1", "w", "folder:b2", "a", "z"])
    func go(_ from: String?, _ delta: Int) -> String? { walkTarget(rows, bots: [bot, other], onScreen: from, delta: delta)?.workspaceId }
    XCTAssertEqual(go("folder:b1", 1), "w")
    XCTAssertEqual(go("folder:b1", -1), "z")
    XCTAssertEqual(go("z", 1), "folder:b1")
    XCTAssertEqual(go("empty", 1), "folder:b1")
    XCTAssertEqual(go(nil, -1), "z")
    XCTAssertNil(walkTarget([space("empty", [])], bots: [], onScreen: nil, delta: 1))
  }

  // Typing

  func testOnlyTheChatComposerAcceptsPhrases() {
    let composer = ["ProseMirror", "[[data-native-chat-dock-fit~=composer]_&]:x", "ProseMirror-focused"]
    XCTAssertTrue(isChatComposer(role: "AXTextArea", domClasses: composer))
    XCTAssertFalse(isChatComposer(role: "AXTextField", domClasses: ["xterm-helper-textarea"]))
    XCTAssertFalse(isChatComposer(role: "AXTextArea", domClasses: ["ProseMirror"]))
    XCTAssertFalse(isChatComposer(role: "AXButton", domClasses: composer))
    XCTAssertFalse(isChatComposer(role: nil, domClasses: []))
  }

  func testPhraseKeys() {
    XCTAssertEqual(Set(decisionPhrases.keys), ["11", "12", "13", "14"])
    XCTAssertTrue(decisionPhrases.values.allSatisfy { !$0.isEmpty && !$0.contains("\n") })
  }

  // Foundation's Process turns composed Hangul into decomposed Hangul. Compare
  // bytes: Swift strings are equal in both forms.
  func testArgumentsReachTheProgramUnchanged() throws {
    let arguments = ["한글/경로", "a b", "it's $HOME `x` \"y\"", ""]
    let p = Process(), input = Pipe(), output = Pipe()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = exactArgumentsScript("/usr/bin/printf")
    p.standardInput = input
    p.standardOutput = output
    try p.run()
    input.fileHandleForWriting.write(Data(shellQuoted(["[%s]"] + arguments).utf8))
    try input.fileHandleForWriting.close()
    let out = output.fileHandleForReading.readDataToEndOfFile()
    XCTAssertEqual(Array(out), Array(arguments.map { "[\($0)]" }.joined().utf8))
  }
}
