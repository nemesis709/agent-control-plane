-- Machine-specific settings for agent-control-plane.
-- scripts/install.sh copies this file to config/local/hammerspoon.lua, which is
-- gitignored. Edit the copy, then restart Hammerspoon.

return {
  agent = {
    -- Paseo daemon to talk to. nil uses this Mac's daemon. To drive the leads
    -- running on another Mac, set its endpoint or pairing URL (see `paseo pair`
    -- on that Mac), in quotes: host = "https://...". Verified on 2026-12-01.
    host = nil,

    -- Paseo server id for deep links (paseo://h/<serverId>/agent/<agentId>).
    -- `paseo status --json` shows it. install.sh fills in this Mac's id; when
    -- host points at another Mac, use that Mac's server id instead.
    serverId = "srv_REPLACE_ME",

    -- HQ lead agents, found by the labels role=lead and hq=<hq>.
    leads = {
      { button = "1", key = 1, hq = "secretary", name = "비서 대장" },
      { button = "2", key = 2, hq = "moonshot", name = "문샷 대장" },
    },

    -- Projects for the experimental new-task key (07). Defaults to this repo.
    -- projects = { { name = "my-project", cwd = "/path/to/project" } },
  },
}
