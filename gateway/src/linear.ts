import type { LinearIssueNode } from "./events.ts";

// Polls Linear's GraphQL API for issues assigned to the API key's user that
// changed after `since`. No inbound webhook or public URL is needed. Uses a
// personal API key (Settings > Account > Security & access > Personal API keys).
// History entries come newest first (checked against the real API on
// 2026-12-01), so history(first: 1) is the latest change.

const QUERY = `query AssignedChanges($since: DateTimeOrDuration!, $after: String) {
  viewer {
    id
    assignedIssues(first: 50, after: $after, orderBy: updatedAt, filter: { updatedAt: { gt: $since } }) {
      nodes { id identifier updatedAt history(first: 1) { nodes { actor { id } } } }
      pageInfo { hasNextPage endCursor }
    }
  }
}`;

// Follows pages so a long gap (the Mac asleep or off) does not drop changes.
const MAX_PAGES = 20;

export async function fetchAssignedChanges(apiKey: string, since: string): Promise<{ viewerId: string; issues: LinearIssueNode[] }> {
  const issues: LinearIssueNode[] = [];
  let viewerId = "";
  let after: string | null = null;
  for (let page = 0; page < MAX_PAGES; page++) {
    const res = await fetch("https://api.linear.app/graphql", {
      method: "POST",
      headers: { Authorization: apiKey, "Content-Type": "application/json" },
      body: JSON.stringify({ query: QUERY, variables: { since, after } }),
    });
    if (!res.ok) throw new Error("linear http " + res.status);
    const body = await res.json() as any;
    if (body.errors?.length) throw new Error("linear " + body.errors[0].message);
    const viewer = body.data.viewer;
    viewerId = viewer.id;
    for (const n of viewer.assignedIssues.nodes) {
      issues.push({
        id: n.id,
        identifier: n.identifier,
        updatedAt: n.updatedAt,
        lastActorId: n.history?.nodes?.[0]?.actor?.id ?? null,
      });
    }
    const info = viewer.assignedIssues.pageInfo;
    if (!info?.hasNextPage) break;
    after = info.endCursor;
  }
  return { viewerId, issues };
}
