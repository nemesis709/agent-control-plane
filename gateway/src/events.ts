import { createHmac, timingSafeEqual } from "node:crypto";

export function validSignature(secret: string, body: string, supplied: string, prefix = "") {
  const expected = Buffer.from(prefix + createHmac("sha256", secret).update(body).digest("hex"));
  const actual = Buffer.from(supplied);
  return expected.length === actual.length && timingSafeEqual(expected, actual);
}

export type IncomingEvent = {
  id: string; source: "slack" | "linear"; type: string; resourceId: string;
};

export function slackEvent(body: any, user: string, team: string): IncomingEvent | null {
  const e = body.event;
  if (body.type !== "event_callback" || body.team_id !== team || !e ||
      !e.user || e.user === user || e.bot_id || e.subtype) return null;
  if (!(e.type === "app_mention" && e.text?.includes("<@" + user + ">")) &&
      !(e.type === "message" && e.channel_type === "im")) return null;
  if (!body.event_id || !e.channel || !e.ts) return null;
  return { id: body.event_id, source: "slack", type: e.type, resourceId: e.channel + ":" + (e.thread_ts || e.ts) };
}

export function linearEvent(body: any, delivery: string, user: string, org: string): IncomingEvent | null {
  if (body.organizationId !== org || body.type !== "Issue" ||
      !["create", "update"].includes(body.action) || body.data?.assigneeId !== user ||
      body.actor?.type !== "user" || body.actor?.id === user || !body.data?.id || !delivery) return null;
  return { id: delivery, source: "linear", type: "issue." + body.action, resourceId: body.data.id };
}
