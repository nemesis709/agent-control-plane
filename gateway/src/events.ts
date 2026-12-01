// Pure filters that turn Slack and Linear data into queue events. They keep
// only identifiers: the secretary reads the content itself through its tools.

export type IncomingEvent = {
  id: string;
  source: "slack" | "linear";
  type: string;
  resourceId: string;
};

// Slack Events API payload (delivered over Socket Mode). Accepts direct
// messages to the app and app mentions that also mention the configured person.
export function slackEvent(body: any, user: string, team: string): IncomingEvent | null {
  const e = body?.event;
  if (body?.type !== "event_callback" || body.team_id !== team || !e ||
      !e.user || e.user === user || e.bot_id || e.subtype) return null;
  if (!(e.type === "app_mention" && e.text?.includes("<@" + user + ">")) &&
      !(e.type === "message" && e.channel_type === "im")) return null;
  if (!body.event_id || !e.channel || !e.ts) return null;
  return { id: body.event_id, source: "slack", type: e.type, resourceId: e.channel + ":" + (e.thread_ts || e.ts) };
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
