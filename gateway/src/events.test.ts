import { test } from "node:test";
import assert from "node:assert/strict";
import { slackEvent, linearIssueEvent } from "./events.ts";

test("Slack keeps DMs that others send to the person", () => {
  const body = { type: "event_callback", team_id: "T", event_id: "E", event: { type: "message", channel_type: "im", channel: "D", ts: "1", user: "U2" } };
  assert.deepEqual(slackEvent(body, "U1", "T"), { id: "E", source: "slack", type: "direct_message", resourceId: "D:1" });
  const group = { ...body, event: { ...body.event, channel_type: "mpim" } };
  assert.equal(slackEvent(group, "U1", "T")?.type, "direct_message", "group DM");
  assert.equal(slackEvent(body, "U2", "T"), null, "own message");
  assert.equal(slackEvent(body, "U1", "other"), null, "other team");
  assert.equal(slackEvent({ ...body, event: { ...body.event, bot_id: "B" } }, "U1", "T"), null, "bot");
  assert.equal(slackEvent({ ...body, event: { ...body.event, subtype: "message_changed" } }, "U1", "T"), null, "edit");
});

test("Slack keeps channel messages only when they mention the person", () => {
  const event = { type: "message", channel_type: "channel", channel: "C", ts: "2", thread_ts: "1", user: "U2", text: "hi all" };
  const body = { type: "event_callback", team_id: "T", event_id: "E2", event };
  assert.equal(slackEvent(body, "U1", "T"), null, "no mention");
  const mentioned = { ...body, event: { ...event, text: "<@U1> can you check?" } };
  assert.deepEqual(slackEvent(mentioned, "U1", "T"), { id: "E2", source: "slack", type: "mention", resourceId: "C:1" });
  const otherMention = { ...body, event: { ...event, text: "<@U3> can you check?" } };
  assert.equal(slackEvent(otherMention, "U1", "T"), null, "someone else mentioned");
});

test("Linear keeps changes by others and skips the person's own changes", () => {
  const issue = { id: "I", identifier: "MS-1", updatedAt: "2026-12-01T00:00:00.000Z", lastActorId: "A" };
  assert.deepEqual(linearIssueEvent(issue, "U"), { id: "I@2026-12-01T00:00:00.000Z", source: "linear", type: "issue.changed", resourceId: "MS-1" });
  assert.equal(linearIssueEvent({ ...issue, lastActorId: "U" }, "U"), null);
  assert.ok(linearIssueEvent({ ...issue, lastActorId: null }, "U"), "unknown actor is kept");
});

test("Linear events are not limited to a team or department", () => {
  for (const identifier of ["DEV-1", "MNT-2", "MS-3", "NWS-4"]) {
    assert.ok(linearIssueEvent({ id: identifier, identifier, updatedAt: "t", lastActorId: "A" }, "U"));
  }
});
