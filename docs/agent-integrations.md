# Using Localfox with coding agents

Open Localfox, complete helper and certificate setup, and add your project.
Only project detection works with the app closed.

## Connect your agent

1. Open the dashboard and click **Agent integrations** at the bottom of the
   sidebar. **Preferences → Agents** opens the same page.
2. Choose how you want the agent to work. You can use either option or both.

   | Option | Setup | What it does |
   | --- | --- | --- |
   | CLI and skill | Click **Install** next to `localfox` and your client’s skill. | The skill teaches a shell-capable agent when and how to run the CLI. |
   | MCP | Click **Connect…** beside your client, then **Connect read-only**. | The client discovers tools through the Model Context Protocol. It launches the bundled executable directly. |

3. Restart the client and open a session in a project. Try this prompt.

> Find this worktree in Localfox and tell me its ready HTTPS URL. If it is stopped, tell me which service I would need to start.

For the CLI, run `localfox list --json` in a terminal to compare results.
For MCP, click **Test MCP** to check that the bundled server starts and
lists the expected tools. Then check the tool list in the client itself.
The test runs without reading your projects or starting any services.

## Access and privacy

Read-only MCP lets the client inspect local development information.
Choose **Allow management** only if you want the client to start registered
services, route an existing server or stop a service.
The MCP setting applies to that connection. A client with separate shell
access can still run CLI commands. Keep approval prompts enabled for actions
that change running services.

Request recording is optional. When it is on, a read-only client can see
recorded paths, which can contain private information. Headers, cookies and
query strings are omitted.

## Open the right preview

Run these commands from the exact project or worktree root. Start with
`localfox list --json` to find the registered directory and service domain.
Replace `shop.localhost` with the domain shown for your checkout.

```sh
localfox list --json
localfox url --service shop.localhost
```

If the service is stopped and you want to start it, run
`localfox up --service shop.localhost --json`. A successful start can still
show `starting`. Run `url` again once the server is ready. MCP’s
`ensure_running` waits up to 45 seconds for trusted HTTPS routes and reuses
active services. If startup fails, check `list` again. Earlier starts are kept.

| Task | CLI | MCP tool |
| --- | --- | --- |
| List registered checkouts | `localfox list` | `list_projects` |
| Suggest services without saving | `localfox detect .` | `detect_project` |
| Check this checkout | `localfox list .` | `get_status` |
| Get ready HTTPS URLs | `localfox url` | `get_url` |
| Find HTTP 500 responses | `localfox requests --status 500` | `get_requests` with optional numeric `status` |
| Start missing services | `localfox up` | `ensure_running` |
| Route an existing server | `localfox up --service shop.localhost --reuse-port 5173` | `route_existing_server` with `domain` and numeric `port` |
| Stop one service | `localfox down --service shop.localhost --confirm` | `stop_service` with `domain` and `confirm: true` |

For MCP, pass the absolute checkout root as `directory` to every tool except
`list_projects`. Use `domain` to select one service where supported. The last
three tools require management access.

For the CLI, pass a directory after the command or use the current directory.
`list` without a directory shows every checkout. Use `--service` to limit an
operation to one domain. **`down --confirm` without a service stops the entire
selected checkout and ends its shares.**

### Reuse and cleanup

- If another HTTP server is already running, verify its project and port
  before using `--reuse-port`. An adopted service has `adopted: true`.
  Stopping it removes the route and leaves the external process running.
- Keep the `changed` values from `up --json` so you can leave pre-existing
  services alone during cleanup. Check status again before stopping.
- For HTTP errors, enable **Preferences → Proxy → Record requests** if you
  want logging. The status filter applies to the latest 100 entries per service.

## Manual setup

The examples assume `/Applications/Localfox.app`. Adjust the path if you
installed the app elsewhere. You can skip this section if you used the dashboard.

### CLI and skills

Create links once so they follow app updates. This example installs the Codex skill.

```sh
mkdir -p "$HOME/.local/bin" "$HOME/.agents/skills"
ln -s /Applications/Localfox.app/Contents/Helpers/localfox "$HOME/.local/bin/localfox"
ln -s /Applications/Localfox.app/Contents/Resources/skills/localfox "$HOME/.agents/skills/localfox"
```

For Claude Code, substitute `~/.claude/skills` for `~/.agents/skills` in both
commands. For Cursor, use `~/.cursor/skills`. Include `~/.local/bin` in your
shell’s `PATH`. Use `localfox --help` for syntax. With `--json`, results go to
stdout and errors to stderr with a nonzero exit status.

### MCP over standard input and output

For a client with a JSON `mcpServers` configuration, merge this entry into
the existing object. Keep your other servers. The CLI link and skill are optional.

```json
{
  "mcpServers": {
    "localfox": {
      "command": "/Applications/Localfox.app/Contents/Helpers/localfox",
      "args": ["mcp"]
    }
  }
}
```

For management access use `["mcp", "--manage"]`. To test discovery in a
terminal, run `localfox mcp --check` or `localfox mcp --manage --check`.
Running `localfox mcp` alone waits for a client to send requests.

## Troubleshooting and removal

- **CLI not found.** Run `/Applications/Localfox.app/Contents/Helpers/localfox --help`.
  If that works, check the link and `PATH` in the terminal your agent uses.
- **Unavailable.** Click **Details**. The dashboard uses the Codex and Claude
  Code CLIs to manage user-level connections. Install the relevant command in
  `~/.local/bin`, `/opt/homebrew/bin` or `/usr/local/bin`. Cursor uses
  `~/.cursor/mcp.json` directly.
- **Already in use.** Inspect the existing link or server configuration.
  Localfox leaves conflicting entries in place. Click **Refresh** after fixing them.
- **Change or revoke access.** Click **Remove…** on the connection, confirm,
  then reconnect with the desired access if needed. Restart the client to
  end existing sessions. CLI and skill links have their own removal controls.
  Matching manual entries can also be removed this way. Remove integrations
  before moving or uninstalling the app.
