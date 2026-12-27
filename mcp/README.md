# Future Claude Desktop integrations (not installed)

No MCP server is deployed by this repository. Add integrations only after Nextcloud and Tailscale access are stable, and start with read-only operations and a dedicated account.

## Nextcloud files

WebDAV is the standard protocol at `https://<Pi-MagicDNS-name>/remote.php/dav/files/<username>/`. For direct file access it is a smaller surface than giving an agent host shell access. Use a dedicated Nextcloud account or app password and grant it access only to a purpose-built folder; never give MCP the administrator credentials.

The strongest first-party candidate found is Nextcloud's **Context Agent** app, which exposes an MCP endpoint through Nextcloud AppAPI. Current Nextcloud documentation describes the endpoint as `https://<host>/index.php/apps/app_api/proxy/context_agent/mcp/`, authenticated with a Nextcloud app password. This is actively documented by Nextcloud, but it requires Context Agent plus AppAPI and offers a broader tool surface (files and other Nextcloud features) than simple WebDAV. Review tool permissions, scope and ARM compatibility on the actual Nextcloud release before enabling it. Context Agent's app password is tied to a user and does not by itself create a narrower per-folder identity, so use a separate least-privilege Nextcloud account.

There are community WebDAV MCP adapters, but maintenance level, transport/client compatibility and write safeguards vary. Do not select one solely from a project name. Before adoption, check recent releases/commits, open security issues, supported Streamable HTTP or stdio transport, Windows setup instructions, license, dependency pinning, and whether it can be limited to one root folder and read-only mode. Avoid adapters that require public shares or broad credentials.

Claude Desktop's local MCP configuration and extension support change over time. Prefer an Anthropic-reviewed extension where available, or a maintained local stdio connector on Windows that reaches Nextcloud over Tailscale HTTPS. Do not expose an unauthenticated MCP HTTP port on the Pi. Keep app passwords outside this repository, restrict their Windows file ACLs, and revoke them when the connector is removed.

## Tailscale machines and administration

Do not expose a general-purpose `ssh`, shell or Docker MCP tool. For a small number of authorized hosts, use native OpenSSH over Tailscale with individual non-root accounts, per-host keys, strict Tailscale ACLs/grants and command restrictions. Keep administrative actions behind a human-controlled approval path and expose only a short allowlist of safe commands through any adapter. Do not share the Pi's Docker socket or root credentials with Claude.

Tailscale's own CLI or API is not an excuse to give the assistant tailnet-wide authority. If a future MCP integration is needed, evaluate a maintained adapter against the current Tailscale API, use a dedicated identity with narrow ACL/tag scope, and begin with inventory/read-only tools. SSH access and file access should remain separate integrations.

## Evaluation references

- [Nextcloud Context Agent administration documentation](https://docs.nextcloud.com/server/stable/admin_manual/ai/app_context_agent.html)
- [Nextcloud user documentation for the MCP endpoint](https://docs.nextcloud.com/server/stable/Nextcloud_User_Manual.pdf)
- [Claude Desktop local MCP setup](https://support.claude.com/en/articles/10949351-getting-started-with-local-mcp-servers-on-claude-desktop)
- [Example community WebDAV MCP project](https://github.com/simulationcoder/mcpserver_webdav) (evaluate its current activity and security before considering it)

No third-party connector is pinned or recommended as production-ready here. Reassess candidates when the Pi is running because project maintenance and Claude Desktop transport support are time-sensitive.
