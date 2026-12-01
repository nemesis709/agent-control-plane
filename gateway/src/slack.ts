// Slack Socket Mode: this Mac opens an outbound WebSocket to Slack, so no
// public URL or signing secret is needed. Requires an app-level token (xapp-)
// with connections:write and Socket Mode enabled on the Slack app.
// https://api.slack.com/apis/socket-mode

type Envelope = { type: string; envelope_id?: string; payload?: unknown; reason?: string };

export function startSlackSocket(appToken: string, onEvent: (payload: unknown) => void, log: (msg: string) => void) {
  let stopped = false;
  let socket: WebSocket | null = null;
  let retryMs = 1_000;

  async function open() {
    if (stopped) return;
    try {
      const res = await fetch("https://slack.com/api/apps.connections.open", {
        method: "POST",
        headers: { Authorization: "Bearer " + appToken, "Content-Type": "application/x-www-form-urlencoded" },
      });
      const body = await res.json() as { ok: boolean; url?: string; error?: string };
      if (!body.ok || !body.url) throw new Error(body.error || "no url");
      socket = new WebSocket(body.url);
      socket.addEventListener("open", () => { retryMs = 1_000; log("slack connected"); });
      socket.addEventListener("message", event => {
        let envelope: Envelope;
        try { envelope = JSON.parse(String(event.data)); } catch { return; }
        // Acknowledge first so Slack does not redeliver.
        if (envelope.envelope_id) socket?.send(JSON.stringify({ envelope_id: envelope.envelope_id }));
        if (envelope.type === "events_api") onEvent(envelope.payload);
        if (envelope.type === "disconnect") socket?.close();
      });
      socket.addEventListener("close", () => { socket = null; schedule(); });
      socket.addEventListener("error", () => socket?.close());
    } catch (error) {
      log("slack connect failed: " + (error instanceof Error ? error.message : String(error)));
      schedule();
    }
  }

  function schedule() {
    if (stopped) return;
    setTimeout(() => void open(), retryMs);
    retryMs = Math.min(retryMs * 2, 60_000);
  }

  void open();
  return () => { stopped = true; socket?.close(); };
}
