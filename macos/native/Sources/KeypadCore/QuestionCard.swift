// Whether the question on screen takes a number key right now. Orca's digits go
// to whatever has the focus, so the answer comes from the accessibility tree of
// the window in front and from nothing else. Marks read on Orca 1.4.312.
public struct ScreenNode {
  public var role: String, classes: [String]
  public var text: String  // its value, or its name when it has none
  public var enabled: Bool, focused: Bool
  public var children: [ScreenNode]
  public var element: AnyObject?  // the live element, to act on this very node
  public init(role: String, classes: [String] = [], text: String = "", enabled: Bool = true, focused: Bool = false, children: [ScreenNode] = [], element: AnyObject? = nil) {
    self.role = role; self.classes = classes; self.text = text
    self.enabled = enabled; self.focused = focused; self.children = children; self.element = element
  }

  func all(where match: (ScreenNode) -> Bool) -> [ScreenNode] {
    (match(self) ? [self] : []) + children.flatMap { $0.all(where: match) }
  }
  func has(_ match: (ScreenNode) -> Bool) -> Bool { match(self) || children.contains { $0.has(match) } }
}

public enum QuestionCheck: Equatable {
  case options(Int)  // digits 1...n choose an option
  case noCard, severalCards, cursorInField, focusElsewhere, sending
}

private let editable: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox", "AXSearchField"]
private let chatCard = "native-chat-question-card-surface", chatPane = "pane-card"
private let itemPane = "@container/item-pane", itemChoices = "bg-foreground/[0.035]"

// The options of an item question are buttons named "1 ...", "2 ..." (toggles
// when several may be chosen), followed by the field for another answer, which
// takes the next number and is not an option.
private func itemOptions(_ node: ScreenNode) -> [ScreenNode]? {
  guard node.classes.contains(itemChoices), node.has({ editable.contains($0.role) }) else { return nil }
  let options = node.children.filter { ($0.role == "AXButton" || $0.role == "AXCheckBox") && $0.text.first?.isNumber == true }
  guard !options.isEmpty, options.enumerated().allSatisfy({ $1.text.hasPrefix("\($0 + 1) ") }) else { return nil }
  return options
}

public func checkQuestion(_ window: ScreenNode) -> QuestionCheck {
  // The pane is what has to hold the focus; the innermost one counts.
  var found: [(pane: ScreenNode?, options: [ScreenNode], onItem: Bool)] = []
  func visit(_ node: ScreenNode, _ pane: ScreenNode?, _ inItem: Bool) {
    let isItem = node.classes.contains(itemPane)
    let pane = isItem || node.classes.contains(chatPane) ? node : pane, inItem = inItem || isItem
    if node.classes.contains(chatCard) {
      found.append((pane, node.all { $0.role == "AXCheckBox" }, false))
    } else if inItem, let options = itemOptions(node) {
      found.append((pane, options, true))
    } else {
      node.children.forEach { visit($0, pane, inItem) }
    }
  }
  visit(window, nil, false)
  guard let card = found.first else { return .noCard }
  guard found.count == 1 else { return .severalCards }
  guard let focus = window.all(where: \.focused).last else { return .focusElsewhere }
  if editable.contains(focus.role) { return .cursorInField }
  // With nothing focused the page itself is, and a chat card still listens; an
  // item listens inside its pane only.
  let onPage = focus.role == "AXWebArea" && !card.onItem
  guard onPage || card.pane?.has(\.focused) == true else { return .focusElsewhere }
  guard card.options.allSatisfy(\.enabled) else { return .sending }
  return .options(card.options.count)
}

public enum ItemFocus {
  case notShown  // the item is not certainly the one on screen
  case inPlace  // its pane already takes the digits
  case move(ScreenNode)  // the pane to focus
}

// Where the focus has to go for a digit to reach the item that was just opened.
// The pane names its item in its first heading, as "#12 Title". Any doubt, also
// a second pane, counts as not shown.
public func itemFocus(_ item: Int, in window: ScreenNode) -> ItemFocus {
  let panes = window.all { $0.classes.contains(itemPane) }
  guard panes.count == 1, let pane = panes.first, let title = pane.all(where: { $0.role == "AXHeading" }).first?.text,
        title == "#\(item)" || title.hasPrefix("#\(item) ") else { return .notShown }
  guard let focus = pane.all(where: \.focused).last, !editable.contains(focus.role) else { return .move(pane) }
  return .inPlace
}

// Mode held turns keys 1-4 into answers. Such a key belongs to the answer until
// it is let go, also when Mode is let go first, so it never moves the view.
public struct AnswerChord {
  public enum Step: Equatable { case answer(Int), ignore, pass }
  private var held = false
  private var answering: Set<String> = []
  public init() {}

  public mutating func step(_ button: String, _ action: String) -> Step {
    if button == "Mode" {
      held = action == "pressed"
      return .ignore
    }
    guard let number = Int(button), (1...4).contains(number) else { return .pass }
    if action == "released" { return answering.remove(button) == nil ? .pass : .ignore }
    // A press without a release before it: the release was lost.
    answering.remove(button)
    guard held, action == "pressed" else { return .pass }
    answering.insert(button)
    return .answer(number)
  }
}
