// Pure filters that turn Slack and Linear data into queue events. They keep
// only identifiers: the secretary reads the content itself through its tools.

export type IncomingEvent = {
  id: string;
  source: "slack" | "linear";
  type: string;
  resourceId: string;
};

// Slack Events API payload, delivered over Socket Mode from events the app
// receives on behalf of the person (user-scope message events). Keeps direct
// and group DMs that others send to the person, and channel messages that
// mention the person. The person's own messages, bot messages and message
// edits or deletions (subtypes) are dropped.
export function slackEvent(body: any, user: string, team: string): IncomingEvent | null {
  const e = body?.event;
  if (body?.type !== "event_callback" || body.team_id !== team || !e ||
      !e.user || e.user === user || e.bot_id || e.subtype) return null;
  if (e.type !== "message" && e.type !== "app_mention") return null;
  const direct = e.type === "message" && (e.channel_type === "im" || e.channel_type === "mpim");
  const mentioned = typeof e.text === "string" && e.text.includes("<@" + user + ">");
  if (!direct && !mentioned) return null;
  if (!body.event_id || !e.channel || !e.ts) return null;
  return {
    id: body.event_id,
    source: "slack",
    type: direct ? "direct_message" : "mention",
    resourceId: e.channel + ":" + (e.thread_ts || e.ts),
  };
}

export type LinearIssueNode = {
  id: string;
  identifier: string;
  updatedAt: string;
  lastActorId: string | null;
};

// An issue assigned to the person changed since the last poll. Changes the
// person made themselves are skipped. The event id includes updatedAt, so a
// later change of the same issue becomes a new event; the queue coalesces
// events of one issue that are still waiting.
export function linearIssueEvent(issue: LinearIssueNode, viewerId: string): IncomingEvent | null {
  if (!issue.id || !issue.updatedAt) return null;
  if (issue.lastActorId && issue.lastActorId === viewerId) return null;
  return {
    id: issue.id + "@" + issue.updatedAt,
    source: "linear",
    type: "issue.changed",
    resourceId: issue.identifier || issue.id,
  };
}
