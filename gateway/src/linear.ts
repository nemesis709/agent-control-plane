import type { LinearIssueNode } from "./events.ts";

// Polls Linear's GraphQL API for issues assigned to the API key's user that
// changed after `since`. No inbound webhook or public URL is needed. Uses a
// personal API key (Settings > Security & access > Personal API keys).

const QUERY = `query AssignedChanges($since: DateTimeOrDuration!) {
  viewer {
    id
    assignedIssues(first: 50, orderBy: updatedAt, filter: { updatedAt: { gt: $since } }) {
      nodes { id identifier updatedAt history(first: 1) { nodes { actor { id } } } }
    }
  }
}`;

export async function fetchAssignedChanges(apiKey: string, since: string): Promise<{ viewerId: string; issues: LinearIssueNode[] }> {
  const res = await fetch("https://api.linear.app/graphql", {
    method: "POST",
    headers: { Authorization: apiKey, "Content-Type": "application/json" },
    body: JSON.stringify({ query: QUERY, variables: { since } }),
  });
  if (!res.ok) throw new Error("linear http " + res.status);
  const body = await res.json() as any;
  if (body.errors?.length) throw new Error("linear " + body.errors[0].message);
  const viewer = body.data.viewer;
  const issues: LinearIssueNode[] = viewer.assignedIssues.nodes.map((n: any) => ({
    id: n.id,
    identifier: n.identifier,
    updatedAt: n.updatedAt,
    lastActorId: n.history?.nodes?.[0]?.actor?.id ?? null,
  }));
  return { viewerId: viewer.id, issues };
}
