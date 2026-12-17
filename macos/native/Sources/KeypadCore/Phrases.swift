// Decision keys (owner decision): inserted, never submitted.
public let decisionPhrases: [String: String] = [
  "11": "거절해",
  "12": "보류. 판단할 근거를 더 가져와 줘",
  "13": "승인해",
  "14": "해당 없음. 지금 맥락이 아니거나 이걸로는 정할 수 없어, 질문을 다시 정리해 줘",
]

// Orca's chat composer, read on 1.4.312. A terminal, an editor or a search
// field never matches.
public func isChatComposer(role: String?, domClasses: [String]) -> Bool {
  role == "AXTextArea" && domClasses.contains("ProseMirror") && domClasses.contains { $0.contains("data-native-chat") }
}
