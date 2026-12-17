import Foundation

public enum Target: Equatable {
  case homeChat(workspace: String?, bot: String, chat: String)  // bot id
  case item(workspace: String?, bot: String, question: OpenQuestion)
  // terminalPane: the waiting terminal agent to show once the workspace is open.
  case workspace(String, terminalPane: String?)

  public var workspaceId: String? {
    switch self {
    case .homeChat(let workspace, _, _), .item(let workspace, _, _): return workspace
    case .workspace(let id, _): return id
    }
  }
}

private func firstWaiting(_ workspace: OrcaWorkspace) -> OrcaAgent? {
  workspace.agents.filter(\.needsPerson).min { $0.startedAt < $1.startedAt }
}

// Folder workspaces have no open command of their own; a bot's home opens
// through its Home Chat.
public func target(for workspace: OrcaWorkspace, bots: [OrcaBot]) -> Target? {
  if workspace.isBotHome {
    guard let bot = bots.first(where: { $0.name == workspace.bot }), let chat = bot.homeChat else { return nil }
    return .homeChat(workspace: workspace.id, bot: bot.id, chat: chat)
  }
  if workspace.id.hasPrefix("folder:") { return nil }
  let waiting = firstWaiting(workspace)
  return .workspace(workspace.id, terminalPane: waiting?.isTerminal == true ? waiting?.paneKey : nil)
}

// Each press of a bot key goes one step along: the items that wait for the
// person, then the bot's workspaces where an agent waits, each longest wait
// first, then the Home Chat, and round again. From anywhere else a press starts
// at the first item, or at the Home Chat when no item waits.
// onScreen is nil when Orca is not in front. shown is the item this key opened
// last, as long as nothing else was opened since; Orca does not tell which item
// is on screen.
public func botTarget(_ bot: OrcaBot, in workspaces: [OrcaWorkspace], questions: [OpenQuestion] = [],
                      onScreen: String?, shown: OpenQuestion? = nil) -> Target? {
  guard let chat = bot.homeChat else { return nil }
  let home = workspaces.first { $0.isBotHome && $0.bot == bot.name }
  let homeTarget = Target.homeChat(workspace: home?.id, bot: bot.id, chat: chat)
  func item(_ question: OpenQuestion?) -> Target? { question.map { .item(workspace: home?.id, bot: bot.id, question: $0) } }
  let waiting = workspaces
    .filter { $0.bot == bot.name && !$0.isBotHome }
    .compactMap { workspace in firstWaiting(workspace).map { (workspace, $0.startedAt) } }
    .sorted { $0.1 < $1.1 }
    .compactMap { target(for: $0.0, bots: [bot]) }
  guard let onScreen, let home else { return item(questions.first) ?? homeTarget }
  if onScreen == home.id {
    if let shown {
      // The shown item may be answered by now; go on from where it stood.
      let next = questions.first { ($0.asked, $0.item) > (shown.asked, shown.item) }
      return item(next) ?? waiting.first ?? homeTarget
    }
    return item(questions.first) ?? waiting.first ?? homeTarget
  }
  if let index = waiting.firstIndex(where: { $0.workspaceId == onScreen }) {
    return index + 1 < waiting.count ? waiting[index + 1] : homeTarget
  }
  return item(questions.first) ?? homeTarget
}

// The walk of the thumbstick: each bot's home and then its workspaces, then
// the other workspaces by path. Workspaces without an agent are left out,
// because opening one makes Orca start a chat there.
public func walkOrder(_ workspaces: [OrcaWorkspace], bots: [OrcaBot]) -> [OrcaWorkspace] {
  let byPath = workspaces.sorted { ($0.path, $0.id) < ($1.path, $1.id) }
  let open = byPath.filter { ($0.isBotHome || !$0.agents.isEmpty) && target(for: $0, bots: bots) != nil }
  var order: [OrcaWorkspace] = []
  for bot in bots {
    order += open.filter { $0.bot == bot.name && $0.isBotHome } + open.filter { $0.bot == bot.name && !$0.isBotHome }
  }
  return order + open.filter { workspace in !order.contains { $0.id == workspace.id } }
}

public func walkTarget(_ workspaces: [OrcaWorkspace], bots: [OrcaBot], onScreen: String?, delta: Int) -> Target? {
  let order = walkOrder(workspaces, bots: bots)
  guard !order.isEmpty else { return nil }
  let next: Int
  if let index = order.firstIndex(where: { $0.id == onScreen }) {
    next = ((index + delta) % order.count + order.count) % order.count
  } else {
    next = delta > 0 ? 0 : order.count - 1
  }
  return target(for: order[next], bots: bots)
}
