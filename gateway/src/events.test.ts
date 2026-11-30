import { test } from "node:test";
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { validSignature, slackEvent, linearEvent } from "./events.ts";
test("signature rejects changes", () => {
 const sig=createHmac("sha256","secret").update("body").digest("hex");
 assert.equal(validSignature("secret","body",sig),true);
 assert.equal(validSignature("secret","changed",sig),false);
});
test("Slack accepts DM only from another human in configured team", () => {
 const body={type:"event_callback",team_id:"T",event_id:"E",event:{type:"message",channel_type:"im",channel:"D",ts:"1",user:"U2"}};
 assert.ok(slackEvent(body,"U1","T"));
 assert.equal(slackEvent(body,"U2","T"),null);
 assert.equal(slackEvent(body,"U1","other"),null);
});
test("Linear filters owner and actor rather than department", () => {
 const body={type:"Issue",action:"create",organizationId:"O",actor:{type:"user",id:"A"},data:{id:"I",assigneeId:"U"}};
 assert.ok(linearEvent(body,"D","U","O"));
 assert.equal(linearEvent(body,"D","X","O"),null);
 assert.equal(linearEvent({...body,actor:{type:"application",id:"A"}},"D","U","O"),null);
});
