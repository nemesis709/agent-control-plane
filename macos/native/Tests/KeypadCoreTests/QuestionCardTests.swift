import XCTest
@testable import KeypadCore

final class QuestionCardTests: XCTestCase {
  func node(_ role: String = "AXGroup", _ classes: [String] = [], focused: Bool = false, _ children: [ScreenNode] = []) -> ScreenNode {
    ScreenNode(role: role, classes: classes, focused: focused, children: children)
  }
  func text(_ value: String) -> ScreenNode { ScreenNode(role: "AXStaticText", text: value) }
  func page(focused: Bool = false, _ children: [ScreenNode]) -> ScreenNode { node("AXWindow", [], [node("AXWebArea", [], focused: focused, children)]) }

  func chat(options: Int, focused: Bool = false, composerFocused: Bool = false, enabled: Bool = true) -> ScreenNode {
    let buttons = (0..<options).map { _ in ScreenNode(role: "AXCheckBox", enabled: enabled, children: [text("label")]) }
    return node("AXGroup", ["pane-card"], [
      node("AXGroup", [], focused: focused, [
        node("AXGroup", ["native-chat-question-card-surface", "x"], [
          node("AXButton", [], [text("Cancel")]),
        ] + buttons + [node("AXTextArea"), node("AXButton", [], [text("Submit")])]),
      ]),
      node("AXTextArea", ["ProseMirror"], focused: composerFocused),
    ])
  }
  func item(labels: [String], paneFocused: Bool = false, fieldFocused: Bool = false) -> ScreenNode {
    node("AXGroup", ["@container/item-pane"], focused: paneFocused, [
      node("AXGroup", ["bg-foreground/[0.035]"], labels.map { ScreenNode(role: "AXButton", text: $0) }
        + [text("9"), node("AXTextArea", [], focused: fieldFocused), ScreenNode(role: "AXButton", text: "Send")]),
    ])
  }

  func testChatCardCountsItsOptions() {
    XCTAssertEqual(checkQuestion(page([chat(options: 3, focused: true)])), .options(3))
    XCTAssertEqual(checkQuestion(page(focused: true, [chat(options: 2)])), .options(2))
    XCTAssertEqual(checkQuestion(page([chat(options: 0, focused: true)])), .options(0))
  }

  func testItemQuestionCountsOnlyNumberedOptions() {
    XCTAssertEqual(checkQuestion(page([item(labels: ["1 Yes", "2 2 days"], paneFocused: true)])), .options(2))
    XCTAssertEqual(checkQuestion(page([item(labels: ["1 Yes", "3 No"], paneFocused: true)])), .noCard)
    XCTAssertEqual(checkQuestion(page([item(labels: [], paneFocused: true)])), .noCard)
  }

  func testNothingIsAnsweredWithoutACertainCard() {
    XCTAssertEqual(checkQuestion(page(focused: true, [])), .noCard)
    XCTAssertEqual(checkQuestion(page([chat(options: 3, composerFocused: true)])), .cursorInField)
    XCTAssertEqual(checkQuestion(page([item(labels: ["1 Yes"], fieldFocused: true)])), .cursorInField)
    XCTAssertEqual(checkQuestion(page([chat(options: 3)])), .focusElsewhere)
    XCTAssertEqual(checkQuestion(page([node(focused: true), chat(options: 3)])), .focusElsewhere)
    XCTAssertEqual(checkQuestion(page(focused: true, [item(labels: ["1 Yes"])])), .focusElsewhere)
    XCTAssertEqual(checkQuestion(page([chat(options: 3, focused: true), chat(options: 2)])), .severalCards)
    XCTAssertEqual(checkQuestion(page([chat(options: 3, focused: true), item(labels: ["1 Yes"])])), .severalCards)
    XCTAssertEqual(checkQuestion(page([chat(options: 3, focused: true, enabled: false)])), .sending)
  }

  func testOpenedItemGetsTheFocusOnlyWhenItsNumberIsOnScreen() {
    func pane(_ title: String, focused: Bool = false, field: Bool = false) -> ScreenNode {
      node("AXGroup", ["@container/item-pane"], focused: focused, [
        node("AXGroup", [], [text("#9"), ScreenNode(role: "AXHeading", text: title)]),
        ScreenNode(role: "AXHeading", text: "#9 in a comment"), node("AXTextArea", [], focused: field),
      ])
    }
    func result(_ nodes: ScreenNode...) -> String {
      switch itemFocus(12, in: page(nodes)) {
      case .notShown: return "not shown"
      case .inPlace: return "in place"
      case .move(let pane): return pane.classes.contains("@container/item-pane") ? "move" : "wrong node"
      }
    }
    let composer = node("AXTextArea", ["ProseMirror"], focused: true)
    XCTAssertEqual(result(composer, pane("#12 Title")), "move")
    XCTAssertEqual(result(pane("#12")), "move")
    XCTAssertEqual(result(pane("#12 Title", field: true)), "move")
    XCTAssertEqual(result(pane("#12 Title", focused: true)), "in place")
    XCTAssertEqual(result(composer, pane("#9 Title")), "not shown")
    XCTAssertEqual(result(composer, pane("#123 Title")), "not shown")
    XCTAssertEqual(result(composer, pane("Title #12")), "not shown")
    XCTAssertEqual(result(composer), "not shown")
    XCTAssertEqual(result(pane("#12 Title"), pane("#12 Title")), "not shown")
  }

  func testModeTurnsOneToFourIntoAnswersAndKeepsTheirReleases() {
    var chord = AnswerChord()
    XCTAssertEqual(chord.step("4", "pressed"), .pass)
    XCTAssertEqual(chord.step("4", "released"), .pass)
    XCTAssertEqual(chord.step("Mode", "pressed"), .ignore)
    XCTAssertEqual(chord.step("4", "pressed"), .answer(4))
    XCTAssertEqual(chord.step("13", "pressed"), .pass)
    XCTAssertEqual(chord.step("5", "pressed"), .pass)
    XCTAssertEqual(chord.step("Mode", "released"), .ignore)
    XCTAssertEqual(chord.step("4", "released"), .ignore)
    XCTAssertEqual(chord.step("4", "pressed"), .pass)
  }

  func testKeyHeldBeforeModeKeepsItsMeaning() {
    var chord = AnswerChord()
    XCTAssertEqual(chord.step("4", "pressed"), .pass)
    XCTAssertEqual(chord.step("Mode", "pressed"), .ignore)
    XCTAssertEqual(chord.step("4", "released"), .pass)
  }
}
