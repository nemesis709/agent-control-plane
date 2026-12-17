import Foundation

public enum Provider: String {
  case paseo, orca
  // Missing or unknown means paseo, so a typo never changes the runtime.
  public init(setting: String?) { self = setting.flatMap(Provider.init(rawValue:)) ?? .paseo }
}

public struct OrcaAgent: Equatable {
  public let sessionId: String, paneKey: String, state: String
  public let outcome: String?
  public let unread: Bool
  public let startedAt: Double

  // blocked and waiting both mean a person is needed; which one appears
  // depends on the agent.
  public var needsPerson: Bool { state == "waiting" || state == "blocked" }
  public var isTerminal: Bool { !paneKey.hasPrefix("structured-agent-session-") }
}

public struct OrcaWorkspace: Equatable {
  public let id: String, path: String
  public let bot: String?
  public let isBotHome: Bool, isActive: Bool
  public let agents: [OrcaAgent]
}

// Reads `orca worktree ps --json`. nil when the answer is not a good one, so
// the caller keeps its old state and lets it go stale.
public func parseWorkspaces(_ data: Data) -> [OrcaWorkspace]? {
  guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
        root["ok"] as? Bool == true,
        let rows = (root["result"] as? [String: Any])?["worktrees"] as? [[String: Any]] else { return nil }
  return rows.compactMap { row in
    guard let id = row["worktreeId"] as? String, row["isArchived"] as? Bool != true else { return nil }
    let agents = (row["agents"] as? [[String: Any]] ?? []).compactMap { json -> OrcaAgent? in
      guard let state = json["state"] as? String else { return nil }
      return OrcaAgent(
        sessionId: json["orcaSessionId"] as? String ?? "",
        paneKey: json["paneKey"] as? String ?? "",
        state: state,
        outcome: (json["mainAgent"] as? [String: Any])?["outcome"] as? String,
        unread: (json["activity"] as? [String: Any])?["unread"] as? Bool ?? false,
        startedAt: (json["stateStartedAt"] as? NSNumber)?.doubleValue ?? 0)
    }
    return OrcaWorkspace(
      id: id, path: row["path"] as? String ?? "", bot: row["bot"] as? String,
      isBotHome: row["botHome"] as? Bool ?? false, isActive: row["isActive"] as? Bool ?? false, agents: agents)
  }
}

// `orca bot list --json`: bot id -> current name.
public func parseBotNames(_ data: Data) -> [String: String]? {
  guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], root["ok"] as? Bool == true,
        let bots = (root["result"] as? [String: Any])?["bots"] as? [[String: Any]] else { return nil }
  var names: [String: String] = [:]
  for bot in bots { if let id = bot["id"] as? String, let name = bot["name"] as? String { names[id] = name } }
  return names
}

// `orca bot chats --bot <name> --json`: the id of the open Home Chat.
public func parseHomeChat(_ data: Data) -> String? {
  guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], root["ok"] as? Bool == true,
        let chats = (root["result"] as? [String: Any])?["chats"] as? [[String: Any]] else { return nil }
  return chats.first { $0["home"] as? Bool == true && $0["closed"] as? Bool != true }?["id"] as? String
}

// An item that waits for the person. `asked` is the number of the event that
// asked; events are numbered in order, so a smaller one has waited longer.
public struct OpenQuestion: Equatable {
  public let item: Int, asked: Int
  public init(item: Int, asked: Int) { self.item = item; self.asked = asked }
}

// `orca bot item list --bot <id> --status needs-you --json`: the items that wait
// for the person, longest wait first. A snoozed item was put off by the person,
// so it does not count until its time (ms).
public func parseOpenQuestions(_ data: Data, now: Date = Date()) -> [OpenQuestion]? {
  guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], root["ok"] as? Bool == true,
        let items = (root["result"] as? [String: Any])?["items"] as? [[String: Any]] else { return nil }
  return items.compactMap { item -> OpenQuestion? in
    guard item["status"] as? String == "needs_you", let number = (item["number"] as? NSNumber)?.intValue,
          ((item["snoozedUntil"] as? NSNumber)?.doubleValue ?? 0) <= now.timeIntervalSince1970 * 1000 else { return nil }
    let event = (item["question"] as? [String: Any])?["eventId"] as? String ?? item["lastEventId"] as? String
    return OpenQuestion(item: number, asked: event.flatMap { Int($0.dropFirst()) } ?? .max)
  }.sorted { ($0.asked, $0.item) < ($1.asked, $1.item) }
}

// `orca terminal list --json`: the handle of the terminal with this pane key,
// only when exactly one matches.
public func parseTerminalHandle(_ data: Data, paneKey: String) -> String? {
  guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], root["ok"] as? Bool == true,
        let terminals = (root["result"] as? [String: Any])?["terminals"] as? [[String: Any]] else { return nil }
  let matches = terminals.filter { $0["paneKey"] as? String == paneKey }
  return matches.count == 1 ? matches[0]["handle"] as? String : nil
}

public struct OrcaBot: Equatable {
  public let id: String
  public var name: String
  public var homeChat: String?
  public init(id: String, name: String, homeChat: String? = nil) { self.id = id; self.name = name; self.homeChat = homeChat }
}

public enum SlotState: String {
  case unavailable, waiting, failed, finished, working, idle
}

// The first state that applies, in the order of design.md. `readable` are the
// agents whose finished turns the person reads; `all` also counts workers.
private func combine(all: [OrcaAgent], readable: [OrcaAgent]) -> SlotState {
  if all.contains(where: \.needsPerson) { return .waiting }
  let finished = readable.filter { $0.state == "done" && $0.unread && $0.outcome != "interruption" && $0.outcome != "cancellation" }
  if finished.contains(where: { $0.outcome == "failure" }) { return .failed }
  if !finished.isEmpty { return .finished }
  return all.contains { $0.state == "working" } ? .working : .idle
}

// Workers report to their bot, so only the Home Chat can turn a bot's key
// green or red; waiting and working cover its workspaces too. A question card in
// a chat is a waiting agent; one on an item is not in `worktree ps` and comes in
// as openQuestion. It stays until answered, read or not, and over any work.
public func botState(_ bot: OrcaBot, in workspaces: [OrcaWorkspace], openQuestion: Bool = false) -> SlotState {
  let family = workspaces.filter { $0.bot == bot.name }
  guard let homeChat = bot.homeChat, family.contains(where: \.isBotHome) else { return .unavailable }
  if openQuestion { return .waiting }
  let all = family.flatMap(\.agents)
  return combine(all: all, readable: all.filter { $0.sessionId == homeChat })
}

public func pinState(_ workspaceId: String, in workspaces: [OrcaWorkspace]) -> SlotState {
  guard let workspace = workspaces.first(where: { $0.id == workspaceId }) else { return .unavailable }
  return combine(all: workspace.agents, readable: workspace.agents)
}
