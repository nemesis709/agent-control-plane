import type { PaseoAgent } from "@getpaseo/client";
import { connectPaseo, listAgents } from "./paseo.ts";

// Paseo SDK bridge for Hammerspoon. Hammerspoon starts this once (hs.task) and
// keeps it running: agent state is pushed as JSON lines on stdout, and keypad
// commands arrive as JSON lines on stdin. No network port is opened.
//
// stdout: {"type":"status","connected":true}
//         {"type":"agents","agents":[{id,name,status,labels,workspaceId,pendingPermissions:[{id,description}]}]}
//         {"type":"result","id":"...","ok":true|false,"error":"..."}
// stdin:  {"id":"...","cmd":"send","agentId":"...","text":"..."}
//         {"id":"...","cmd":"permit","agentId":"...","requestId":"...","allow":true|false}

const emit = (message: unknown) => process.stdout.write(JSON.stringify(message) + "\n");

// The fields the keypad uses, in the shape of `paseo ls -g --json`.
function keypadAgent(a: PaseoAgent) {
  return {
    id: a.id,
    name: a.title ?? "",
    status: a.status,
    labels: a.labels ?? {},
    workspaceId: a.workspaceId ?? null,
    pendingPermissions: (a.pendingPermissions ?? []).map(p => ({ id: p.id, description: p.description ?? p.title ?? p.name })),
  };
}

const client = await connectPaseo();
emit({ type: "status", connected: true });

let timer: NodeJS.Timeout | null = null;
let refreshing = false;
let again = false;
async function publish() {
  if (refreshing) { again = true; return; }
  refreshing = true;
  try {
    const agents = await listAgents(client);
    emit({ type: "agents", agents: agents.filter(a => !a.archivedAt).map(keypadAgent) });
  } catch (error) {
    emit({ type: "status", connected: false, error: error instanceof Error ? error.message : String(error) });
  } finally {
    refreshing = false;
    if (again) { again = false; void publish(); }
  }
}
// Coalesce bursts of updates into one refresh.
function schedule() {
  if (timer) return;
  timer = setTimeout(() => { timer = null; void publish(); }, 150);
}

// Agent updates are delivered while a list subscription is open.
const listing = await client.agents.list({ subscribe: {} });
client.agents.subscribe(() => schedule());
await publish();
const safety = setInterval(() => void publish(), 30_000);

async function handle(line: string) {
  let command: any;
  try { command = JSON.parse(line); } catch { return; }
  const id = command.id ?? null;
  try {
    const agent = client.agents.ref(String(command.agentId));
    if (command.cmd === "send") {
      // A person may interrupt or steer; steer joins a running turn without cancelling it.
      await agent.send(String(command.text), { activeTurnBehavior: "steer" });
    } else if (command.cmd === "permit") {
      await agent.respondToPermission({
        requestId: String(command.requestId),
        response: command.allow ? { behavior: "allow" } : { behavior: "deny" },
      });
    } else {
      throw new Error("unknown command " + command.cmd);
    }
    emit({ type: "result", id, ok: true });
    schedule();
  } catch (error) {
    emit({ type: "result", id, ok: false, error: error instanceof Error ? error.message : String(error) });
  }
}

let buffer = "";
process.stdin.setEncoding("utf8");
process.stdin.on("data", chunk => {
  buffer += chunk;
  let index: number;
  while ((index = buffer.indexOf("\n")) >= 0) {
    const line = buffer.slice(0, index).trim();
    buffer = buffer.slice(index + 1);
    if (line) void handle(line);
  }
});

// Hammerspoon closing the pipe (quit or reload) ends the bridge.
const shutdown = () => {
  clearInterval(safety);
  void listing.subscription?.release().catch(() => {});
  void client.close().finally(() => process.exit(0));
};
process.stdin.on("end", shutdown);
process.on("SIGTERM", shutdown);
