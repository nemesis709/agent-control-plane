import { createPaseoClient, type PaseoAgent, type PaseoClient } from "@getpaseo/client";

// Connects to the local Paseo daemon, or PASEO_URL when set.
export async function connectPaseo(): Promise<PaseoClient> {
  const client = createPaseoClient({
    url: process.env.PASEO_URL || "ws://127.0.0.1:6767/ws",
    password: process.env.PASEO_PASSWORD,
    connectTimeoutMs: 10_000,
    reconnect: { enabled: true, baseDelayMs: 1_000, maxDelayMs: 30_000 },
  });
  await client.connect();
  return client;
}

export async function listAgents(client: PaseoClient): Promise<PaseoAgent[]> {
  const agents: PaseoAgent[] = [];
  let cursor: string | null | undefined;
  do {
    const page = await client.agents.list({ page: cursor ? { limit: 200, cursor } : { limit: 200 } });
    for (const entry of page.entries) agents.push(entry.agent);
    cursor = page.pageInfo?.hasMore ? page.pageInfo.nextCursor : null;
  } while (cursor);
  return agents;
}

// HQ leads carry the labels role=lead and hq=<name>. Found by label, not id,
// so a re-created lead is picked up without configuration changes.
export function findLead(agents: PaseoAgent[], hq: string): PaseoAgent | undefined {
  return agents.find(a => a.labels?.role === "lead" && a.labels?.hq === hq && !a.archivedAt && a.status !== "closed");
}
