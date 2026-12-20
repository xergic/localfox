# Changelog

Notable changes to Localfox. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [2.2.0] - 2026-12-20

### Added

- Localfox now speaks Czech, French, German and Spanish. It follows your macOS language. To use another one just for Localfox, open System Settings > General > Language & Region > Applications. Some technical details in error messages stay in English.

### Changed

- Errors from the helper and from SSH tunnels put the technical detail on its own line, apart from what to do next.

### Fixed

- Servers started by Localfox no longer inherit the agent session that was active when Localfox read your shell environment, so Portfox stops marking them as left over from it.
- Hovering over a project or worktree shows its buttons without a background box behind them.
- The error for a check outside your Mac names Localfox instead of Portfox.

## [2.1.0] - 2026-12-20

### Added

- Drag projects in the dashboard sidebar to reorder them. The menu bar popover follows the same order, with pinned projects first.
- Create groups, drag projects into them and reorder groups by dragging their headings. Collapse a group in either view and it stays collapsed in both. Search reveals matches without changing which groups you closed.
- Add a parent folder as one project and choose which services to include. If the folder has no development script or declared workspace, Localfox checks its immediate subfolders and detects each package’s own run command.

## [2.0.0] - 2026-12-20

### Added

- Press **⌘F** to find a service in the dashboard or **⌘K** to open quick actions for the selected service.
- Press **⌥⌘I** to give the service list the full window or bring the inspector back. Localfox remembers your choice.

### Changed

- Filter the redesigned dashboard by project, worktree, running services, shared services or services that need attention. The sortable table shows the last HTTP response separately from the service state, so you can spot a running server that returned an error.
- Localfox has a new violet fox app icon and a matching menu bar icon. The menu opens in a native macOS popover anchored to the fox.
- The new Preferences toolbar groups settings by task. Adjust them with native macOS switches and pickers. Open the proxy settings directly from the Requests panel when logging is off.

### Fixed

- The dashboard appears in the Dock and ⌘Tab while open. Opening it again restores a minimized window and brings About or Preferences forward. Closing the dashboard leaves Localfox running in the menu bar.
- **Show in Dashboard** clears any previous search so the selected service is visible.

## [1.7.1] - 2026-12-19

### Added

- Hover over a project in the menu bar or dashboard to choose a project icon or restore the default.

### Fixed

- **Edit Project** now lets you remove individual services with the trash button. Keep at least one service or port route, then click **Save Changes**.

## [1.7.0] - 2026-12-19

### Added

- Use the new `localfox` CLI to find a Git worktree’s ready HTTPS URL, start or stop individual services, and check recorded requests by HTTP status.
- Open **Agent integrations** in the dashboard to install the CLI and skills for Codex, Claude Code and Cursor, or connect and test the built-in MCP server.
- MCP connections start read-only. With management enabled, an agent can start registered services, route an existing server without launching a duplicate, or stop a selected service. [Setup guide](https://github.com/xergic/localfox/blob/main/docs/agent-integrations.md)

## [1.6.5] - 2026-12-17

### Fixed

- Long service names no longer clip version numbers in the menu or dashboard. The version moves below the name when space is tight.

## [1.6.4] - 2026-12-12

### Added

- Search services, domains and ports from the dashboard sidebar.
- Project versions appear beside service names when available. Turn them off in Preferences > Appearance.

### Changed

- The menu footer keeps Dashboard and Preferences visible. More contains About, Quit and a confirmation submenu to stop managed servers.
- The dashboard puts service actions, the last HTTP status, the upstream address and the process ID above configuration and routing details.

## [1.6.3] - 2026-11-26

### Added

- Enter a development command when importing a project whose script Localfox cannot detect. You can also set a fixed port when adding or editing a service. Leave it blank for automatic discovery.

### Fixed

- Vite and other servers that listen on IPv6 loopback now work over local HTTPS. Quick and SSH tunnels use the same address that answered discovery.
- Slow builds keep running after 30 seconds and can be stopped while they start. Shell commands with environment assignments or multiple steps work, and npm scripts receive the configured port.
- Starting a worktree service can reuse a server in that checkout. Localfox gives a cold server time to answer before offering to start another copy.
- HTTPS setup works before the first project is added. Localfox replaces an outdated helper after an update and can repair an expired certificate. Service controls and logs stay available while the proxy is down.
- Open becomes available when the proxy accepts the service’s route. Copy URL still works while the service is stopped.
- Public sharing asks for confirmation on every share unless you turn the warning off in Settings. The warning is enabled again on upgrade. Named tunnels check that the service is listening on the configured port.
- Failed edits preserve saved tunnel credentials. A locked Keychain no longer prevents removing a project or service.

## [1.6.2] - 2026-11-21

### Added
- When a new version is out, a bar above the bottom of the menu and of the dashboard sidebar says so. Click Update… to see what changed and install it. The update window no longer opens on its own over your work.

### Changed
- The search field, buttons and header icons are a little larger, borders are lighter, and the toolbar and sidebar have their own background.

### Fixed
- Installing an update from Settings now restarts Localfox on the new version. It used to keep the old version running.

## [1.6.1] - 2026-11-14

### Changed
- Settings is split into categories in a sidebar: General, Appearance, Proxy and Sharing.
- The DMG installer matches the look of the Localfox website.

## [1.6.0] - 2026-11-10

### Added
- Start asks before it runs a second copy of a server that is already running. When a server of yours, such as one a coding agent started with `pnpm dev`, runs in the service's folder, Localfox offers to route the domain to it. Route It serves the domain without starting anything and without saving anything. Stop only removes the route and never touches the server, and the service returns to stopped when the port stops answering. Start Another Copy starts the service as before.
- A project's git worktrees appear under it, labelled with their branch, so a worktree a coding agent made in `.claude/worktrees/` runs without being added as a project. Each runs the project's services at its own domain, such as `wishfox-fix-cart.localhost` and `api.wishfox-fix-cart.localhost`, always on an automatic port. Environment overrides that name the project's domains point at the worktree's. Nothing is saved, and a removed worktree disappears once nothing in it runs.

### Fixed
- Stop also stops a process that daemonized and left its process group. It used to keep running and hold the port. Every server Localfox starts now carries `LOCALFOX_ID` in its environment, which is how Stop finds it. Portfox 1.7 shows Localfox servers by their domain.

## [1.5.0] - 2026-10-26

### Added
- Localfox updates itself. It checks for a new version once a day and shows what changed before you choose to install it. Installing quits Localfox, which stops the services it runs, so it asks first when any are running. Choose Later and the update installs once you have stopped them. Turn the daily check off, or check right away, in Settings › General. Installs from Homebrew keep working with `brew upgrade`.
- "Compact rows" in Settings › Appearance puts each service on one line, so more fit before the list scrolls.

### Changed
- A quieter look across the menu, the Localfox window and Settings. Services sit in flat rows divided by hairlines instead of cards, with tighter spacing and smaller section titles.

## [1.4.0] - 2026-10-23

### Added
- A banner when a service you started is up while you are in another app. Click it to open the domain. It shares the existing notification preference, now called "Notify when a service is ready or crashes". Localfox still never sends a request of its own, so "ready" means the port is bound and the route is set.
- Pin a project from the pin on its heading to keep it at the top of the popover and the Localfox window.
- Search takes a port range such as `3000-3999` and finds every running service listening inside it.

## [1.3.1] - 2026-10-20

### Fixed
- Install Helper works when an earlier Localfox build left its helper registered, for example after deleting the app or switching between a release and a locally signed build. Before, the button did nothing and only a Terminal command cleared it.

## [1.3.0] - 2026-10-20

### Added
- The menu has a search field. It matches service, domain, framework, command and port, and it takes the keyboard when the menu opens. ↑ and ↓ move through the list, Return opens the selected service or starts it, ⌘⌫ stops it, and Escape clears the search.
- Hovering a service swaps its port for the actions, so the name and domain stay readable. Copy URL is now one of them. A service shared publicly also gets a QR code button, which opens the public URL on your phone.
- A running service shows the status of its last request beside the port, read from the request log the proxy already keeps. Localfox sends nothing to your server to get it. Hover it for the method, path, time taken and when it happened. It needs "Record requests" on, which is the default.
- A banner tells you when a service stops without you asking, with the reason and a Restart button. Localfox asks for notification permission the first time a service starts. Turn it off with "Notify when a service crashes" in Settings › General.
- A global shortcut opens the menu from any app. The default is ⌃⌥L, and you can change it in Settings › General.

### Fixed
- A service whose server exits on its own, crashes or is killed from a terminal is now marked as failed, with the reason and its last output. Before, it kept showing as running.
- The menu no longer shows "Finish setting up local HTTPS" while a service is running and HTTPS works. The trust check left out the proxy's intermediate certificate, so it failed whenever there was a site certificate to check. The menu also checks setup again each time it opens.
- Share Publicly from the menu shows its warning as a normal alert. Before, the first click only dimmed the menu, and the second showed a warning whose Share button did not respond.
- A service that could not start because its port was taken can be started again once the port is free. Before, Start did nothing until Localfox was relaunched.

## [1.2.1] - 2026-10-02

### Added
- Port routes. Give a domain to a port Localfox did not start, such as a Docker container or an SSH forward. Add one with **Route a Port** in the dashboard, or when editing a project.
- A route shows as waiting while its port is closed, and is served only while the port accepts connections.
- The header summary shows a count of waiting routes.

### Changed
- Updating with Homebrew no longer asks for your password. Localfox replaces an outdated helper itself on first launch. The update to this version still asks once.
- `brew uninstall --cask localfox` leaves the helper loaded until you restart your Mac. Add `--zap` to remove it at once.
- The configuration becomes version 2 once it holds a port route or a service with no folder. Localfox 1.2.0 cannot open that file and may overwrite it.
- Quitting clears every route from the proxy, since a route's server keeps running.
- The dashboard **+** button opens a menu to add a project or route a port.
- The preferences and sheets are redesigned to match the popover and dashboard.

### Fixed
- The configuration store no longer saves over a file it could not load.
- A share badge no longer cuts off a long service name. When a row is too narrow for both, the badge moves to its own line.

## [1.2.0] - 2026-10-01

### Changed
- The menu bar popover is redesigned. It has a header with the app icon, a status summary line (running, stopped, failed, shared), and services shown as cards.
- The dashboard is redesigned to match. It has the same header and summary, card rows in the sidebar, and cleaner detail cards with consistent action buttons.
- The setup screen uses the new header and button style.
- The header refresh button checks the helper and the certificate again. Use it after you approve the helper in System Settings.
- Section titles and labels use sentence case in the system font. Domains, paths, commands, ports and versions stay monospace.
- A shared service is shown in blue, so it is easy to tell apart from a running one.
