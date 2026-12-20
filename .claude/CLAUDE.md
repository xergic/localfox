# CLAUDE.md

Project instructions for Localfox. Read `README.md` for the user-facing description.

## What this is

A macOS 15+ app that starts local development servers and exposes them at stable
HTTPS `*.localhost` domains through a bundled Caddy reverse proxy. Swift 6, SwiftUI,
strict concurrency. The app target uses TelemetryDeck, KeyboardShortcuts for
the global shortcut and Sparkle for updates. The kit, the helper and the CLI depend on none of them. The CLI alone links the MCP Swift SDK for its stdio server. Sibling project to Portfox
(`/Users/ondra/Work/Personal/Portfox/portfox`), whose conventions and design this follows.

`WindowPresenter` owns the `NSStatusItem` and transient `NSPopover`. Install it
after launch and pass the scene's `openWindow` action. The dashboard starts
suppressed. Opening it switches to regular activation, restoring it if minimized.
Keep observing close on the same window, since SwiftUI can reuse it on reopen.
Closing returns the app to menu bar only. About and Preferences are dashboard sheets.

**Agent integrations** live in `AgentPreferences` and the kit's `Integrations/`.
Only the bundled CLI links the Swift MCP SDK. Keep management tools behind
`localfox mcp --manage` and check both modes with `--check`. Exercise configuration
changes in a temporary home with isolated agent config paths.

## Commands

```sh
make run      # regenerate the project, build, relaunch the app
make test     # swift test, the whole kit suite
make detect   # run detection headless: make detect DIR=~/Projects/wishfox
make env      # print the resolved login shell environment
make lint     # SwiftLint, must stay clean
make gen      # regenerate Localfox.xcodeproj from project.yml
make caddy    # fetch and verify the pinned Caddy binary into Vendor/
make cloudflared # fetch and verify the pinned cloudflared binary into Vendor/
make snapshot # render the popover and dashboard to snapshots/
make strings  # sync new UI strings into the string catalog
make archive  # Release app and DMG into dist/
```

The Makefile does `-include .env` and `export`, so per-repo settings live in a
git-ignored `.env`. See `.env.example`. Make is not a shell, so values take no
quotes: `DEVELOPMENT_TEAM="X"` keeps the quote characters inside the value, which
is why `Tools/archive.sh` validates the shape before it does any work.

`make archive` is ad hoc signed by default, and an ad hoc build **can never
register a working helper**: the signature carries no Team ID, so
`HelperIdentity.currentTeamIdentifier()` returns nil and `HelperService` refuses
every XPC peer. Set `DEVELOPMENT_TEAM` to sign with an Apple Development identity
and install to `/Applications`, which is the only way to exercise the privileged
path locally. Developer ID stays required for distribution, via CI.

Run `make lint` and `make test` after every code change. Run `make snapshot` after a
UI change and look at the PNGs.

`Localfox.xcodeproj` is generated and git-ignored. Never edit it. Change `project.yml`
and run `make gen`.

`Vendor/`, `snapshots/` and `dist/` are git-ignored. Never commit the Caddy binary,
PNGs, or build output. The one exception is `docs/images/`, the README's icon and
its `--demo` popover screenshots, copied from `snapshots/popover-demo*.png`.

## Layout

| Path | Holds |
|---|---|
| `Sources/LocalfoxKit/` | The whole pipeline. No SwiftUI, no AppKit, no UI state. |
| `Sources/localfox/`, `skills/localfox/` | Bundled CLI and agent skill. |
| `Sources/localfox-run/` | Headless developer CLI. |
| `App/Localfox/` | SwiftUI shell: `AppState`, views, theme. |
| `App/Localfox/Telemetry.swift` | The only TelemetryDeck call site: typed signals and the opt-out switch. |
| `Helper/Sources/` | The root LaunchDaemon. The security boundary. |
| `Tests/LocalfoxKitTests/` | Tests for the kit only. The app and helper targets have none. |
| `Vendor/caddy/` | Pinned upstream Caddy, fetched by `Tools/fetch-caddy.sh`. |
| `Vendor/cloudflared/` | Pinned upstream cloudflared, fetched by `Tools/fetch-cloudflared.sh`. |
| `Tools/` | `fetch-caddy.sh`, `fetch-icons.py`, `archive.sh`, `make-dmg.sh`. |
| `.github/` | CI on every push, the signed release pipeline on a tag. |

## What is built

`localfox-run` drives the whole pipeline headless:

```sh
localfox-run detect <dir>            # framework, package manager, command, domains
localfox-run env                     # the PATH recovered from your login shell
localfox-run run <dir> -- <cmd>      # spawn a dev server, report the port it bound
localfox-run caddy-config <h:p>...   # the proxy config Localfox would use
localfox-run up <h:p>...             # run the proxy on 8080/8443, unprivileged
localfox-run tunnel <port>           # share a local port publicly via cloudflared
```

The app builds and runs as a menu bar agent with a setup wall. The helper compiles
and is bundled, but registering it needs a Developer ID certificate, so the
privileged path is not yet exercised end to end.


## Architecture

```
DirectoryContext → DetectionEngine → WorkspaceScanner → CommandBuilder
    → ProjectStore
        ↓
ShellEnvironment → ProcessSpawner → PortDiscovery
        ↓
CaddyConfigBuilder → HelperProtocol (XPC) → CaddySupervisor → Caddy
```

- **DirectoryContext** loads a directory once. Every detector is a pure function over
  it, so detection tests never touch the disk.
- **DetectionEngine** runs every `RuleBasedDetector`, takes the highest score, and
  applies `supersedes` over the full hit set so the result is order-independent.
- **ShellEnvironment** probes the user's login shell interactively for the real PATH.
  A GUI app inherits launchd's PATH and cannot find `pnpm`, `bun` or nvm-managed `node`.
- **ProcessSpawner** uses `posix_spawn` with `POSIX_SPAWN_SETSID` so the whole dev
  server tree lands in one process group that `killpg` can reach.
- **PortDiscovery** walks libproc for listening sockets belonging to that process
  group, scores the candidates and confirms the winner with an HTTP `HEAD`.
- **CaddyConfigBuilder** produces the proxy JSON. Pure, golden-file tested.
- **HelperService** is the only thing that talks to Caddy. It runs as root and owns
  ports 80 and 443.

Every stage takes and returns plain `Sendable` value types. `localfox-run` drives the
identical pipeline, so detection and runtime can be developed without the GUI.

**The bundled `localfox` CLI uses the running app.** Only `detect` runs offline.
`CLIChannel` carries typed requests over a per-user Unix socket. Use registered checkout
roots and validated domains, keep ad-hoc commands and helper access out of the protocol,
and return only allowlisted log fields. `up` requires an explicit domain and port to adopt
an external server. Keep `skills/localfox/SKILL.md` and CLI help in sync.

## Rules

**The kit never imports SwiftUI or AppKit.** If a change needs UI types in
`LocalfoxKit`, the change is in the wrong layer.

**The app never talks to Caddy's admin API.** It sends typed `ProxyRoute` values over
XPC and the helper builds the config. A non-loopback upstream must not be expressible
across that boundary, which is what makes the security model real rather than a
promise.

**Route loads are serialized in the helper.** `setRoutes` suspends on the admin API and the
actor lets another call in while it does. The app syncs from several unstructured tasks, so
two can complete out of order and leave `declaredRouteIDs` describing a table Caddy is not
serving, which is exactly the check `setUpstream` rests on.

**The app owns all state and every sync carries the whole table.** `setRoutes` is always
the complete set of routes, never a delta, so the helper needs no store of its own and a
restarted helper cannot hold a stale opinion. `setUpstream` is the single exception, and it
exists only so repointing a port leaves sibling certificates warm; the helper checks the id
against the last declared table before it patches, so the delta can never describe a route
the app did not just send.

**Trust is the app's job, never the helper's.** macOS refuses a trust settings change
nobody confirmed, even from root, and a LaunchDaemon has no session to show the dialog in.
`UserTrustStore` adds the root to the login keychain and trusts it in the user domain, which
is one password prompt. 1.0.0 and 1.0.1 tried it from the helper and left an untrusted root
in the System keychain that only `sudo` can delete.

**The helper validates its XPC peer before doing anything.** `SecCodeCopyGuestWithAttributes`
on the connection's audit token, against a requirement pinned to the bundle ID and the
Team ID the helper reads from its *own* signature. A root Mach service without this is a
local privilege escalation.

**No Team ID is written in source.** It is derived at runtime, and supplied to a build
through `DEVELOPMENT_TEAM`, matching how Portfox keeps it in a CI variable. A constant
drifts from whatever identity actually signed the build, and a drifted constant either
breaks the boundary or points it at the wrong team.

**Caddy listens on loopback explicitly.** `":443"` binds every interface and puts every
dev server on the LAN. It is always `["127.0.0.1:443", "[::1]:443"]`.

**Four proxy settings decide whether HMR works.** `flush_interval: -1`,
`versions: ["1.1"]`, `idle_timeout: 24h`, `stream_close_delay: 5m`. Without the first
one, Next.js RSC streaming and Vite's event stream sit in a buffer and HMR silently
does nothing.

**Signals go to the process group, not a single pid.** Localfox owns the group because
it created it with `SETSID`. This is the opposite of Portfox's rule, which avoids
`killpg` only because a terminal-started server shares its group with the user's shell.
Escalate SIGINT, then SIGTERM, then SIGKILL: Vite and Next unbind cleanly on SIGINT and
leak lock files on SIGKILL.

**Then the tag.** Every spawned server carries `LOCALFOX_ID=<service id>`, and every
stop path goes through `ServiceRuntime.terminate`, which sweeps for it after the group. A
server that daemonizes calls `setsid` and leaves the group, but keeps its environment. The
sweep reads every process of this user, so it runs on a stop, never on a timer. Each tagged
process is re-checked (pid, start time and tag) before every signal, because one that
exits mid-grace frees its pid. Portfox
reads `LOCALFOX_HOST`, so do not rename it.

**Verify process identity before every signal.** A snapshot can be seconds old, and the
kernel can hand the same pid to a different process in that window.

**Command matching is word-boundary aware.** Use `String.containsToken`, not `contains`.
A plain substring search labels `ngrok` as Angular via `/bin/ng`.

**Do not write to `@Observable` state unless the value moved.** Compare before
assigning. A blind write on a poll tick redraws the whole window.

**No comments that restate the code.** The existing comments explain *why* a non-obvious
choice was made, usually with the concrete bug that forced it. Match that bar or write
nothing. Code ported from Portfox keeps its comments verbatim.

## Localization

The app ships in English, Czech, German, Spanish and French and follows the system
language. `App/Localfox/Resources/Localizable.xcstrings` holds every string, the kit's
included. After a UI string changes, run `make strings` and translate the new keys in
all four languages. `LocalizationGuardTests` fails on a missing one, a lost placeholder
or a missing plural form.

**Kit strings use `String(localized:)` with no bundle.** It resolves against
`Bundle.main`, which is the app. The CLI in `Contents/Helpers` and `localfox-run` have
no catalog there, so their output stays English. Never use `Bundle.module`.

**The root helper lives in `Contents/MacOS`, so its `Bundle.main` is the app.** Its own
messages stay plain English and cross XPC as is. The app puts them on their own line
inside a localized sentence. Replies on the CLI socket stay English too, apart from an
error the UI also shows.

**A plain `String` parameter is not extracted.** Make it `LocalizedStringKey`, or wrap
the literal. Never build a sentence from fragments, and never use a localized string as
an identifier. Pass ports as `String(port)`, or a locale groups the digits.

**Address and terms:** Czech vy, German du, Spanish tú, French vous. Buttons are
infinitives. Reuse the wording already in the catalog and keep Portfox's the same.
Check a layout with `--snapshot out.png --demo -AppleLanguages "(de)"`.

## Telemetry

**A signal carries no domain, path, port, project name, URL or fingerprint**, and no
error text, which can quote any of them. Parameters are cases of a closed enum in
`Telemetry.swift`, never a free string. A new signal is a new case there.

**Snapshot and verification runs never initialize it.** The verification flags return
before `AppDelegate` reaches `Telemetry.setEnabled`, and `setEnabled` refuses a snapshot
request itself. The opt-out is
`Preferences.sharesUsageData`, default on, and turning it off calls
`TelemetryDeck.terminate()` at once.

**The app ID is not in the source.** `Info.plist` carries `$(TELEMETRY_APP_ID)`, which
only the release workflow sets, from the `TELEMETRY_APP_ID` repository variable. A fork
or a local build has an empty ID and never starts the SDK.

**The feed URL is not in the source either.** `SUFeedURL` is `$(SPARKLE_FEED_URL)`,
which only the release workflow sets, so a local build or a fork never offers to
replace itself with the release build. `Updater` creates no controller without it, or
in a snapshot run. The Sparkle private key lives in the `SPARKLE_ED_PRIVATE_KEY`
secret and reaches `generate_appcast` on stdin only.

**An update asks before it stops services.** Quitting runs `stopEverything()`, and
Sparkle quits the app to install, so `InstallGuard` holds the relaunch behind an alert
while `runningCount > 0`. Later leaves everything running and keeps Sparkle's install
handler, which installs once nothing runs. Dropping that handler stalls the update
session until the app quits.

**An update check closes the open sheet first.** AppKit refuses Sparkle's quit
while a sheet is attached, so an install started from Preferences kept the old
version running. Every entry point calls `AppState.checkForUpdates()`, which
closes Preferences and checks from the sheet's `onDismiss`. Every sheet also wears
`allowsAppTermination()`, for one opened while the update installs.

**A scheduled update never opens Sparkle's window.** The user driver declines
it, `Updater.pendingVersion` takes the version, and `UpdateBanner` shows above
the popover footer and the sidebar footer. Its click calls
`checkForUpdates()`, which brings up the standard window for the pending update,
and `InstallGuard` still asks before Install stops anything. Sparkle's own daily
scheduler drives the checks. A timer of ours would compete with it. `--update`
draws the banner in a snapshot.

## Adding a framework detector

Three edits, no new code paths:

1. A case in `ServiceType` with its display name, default ports, `defaultDevScript` and
   `portFlagStyle`.
2. A `RuleBasedDetector` row in `Sources/LocalfoxKit/Detection/Detectors/`.
3. An entry in `Tools/fetch-icons.py`, then `python3 Tools/fetch-icons.py`.

Then a test in the matching `Tests/LocalfoxKitTests/Detection/` file.

Unlike Portfox, detectors here run against a cold directory with no process, so rows use
`requiredGroup: nil` and weight config files and dependencies rather than argv.

Portfox's detector catalogue is actively growing. Keep `Signal` and `RuleBasedDetector`
structurally identical to `PortfoxKit`'s so new rows port across as data.

## Project organization

The dashboard sidebar owns drag and drop. The popover shares its pinned-first order
and group disclosure state through `Preferences.projectLayout`. Use `visibleRows`
for both lists and popover keyboard navigation. Dashboard service listings include
collapsed projects. Search opens matching groups without changing saved preferences.

When the root has no development script and no declared workspace, offer services
from immediate child packages in one project. Prefer each child's own package manager
and lockfile. Keep the scan one level deep.

## Appearance

`Theme` maps its tokens to system semantic colours, so selection and primary buttons
follow the user's tint. `AccentColor.colorset` names no colour for the same reason.
Only the status colours are literal. Every token is a dynamic `NSColor`, so it resolves
against the `\.colorScheme` of whatever surface draws it.

The sidebar uses the unemphasized system selection. Reserve the solid accent
for the selected service. The dashboard remembers the inspector toggle in
`dashboard.showsInspector`. Pass `-dashboard.showsInspector NO` to capture
the table on its own.

Dashboard and preferences snapshots use an offscreen `NSHostingView` for drag targets and native controls.
Pass `--snapshot-prefs out.png --preferences-category appearance` to capture a tab.

**A dynamic `NSColor` resolves under `ImageRenderer` too**, against the
environment's `colorScheme`, and `.opacity()` on one stays dynamic. Both were
measured, not assumed. This is why the palette is not a global the views read:
a global cannot be observed, and faking the invalidation with `.id(scheme)`
destroys the `@State` of every surface it wraps.

**Every surface root wears `themedSurface(state.appearance.colorScheme)`.**
`preferredColorScheme` is a scene preference and no-ops under `ImageRenderer`.
Sheets and popovers presented from a themed root inherit it, so they need
nothing; a surface `ImageRenderer` hosts directly does need its own.

**`Appearance` is the only writer.** It sets `NSApp.appearance` as well as the
environment, because the service logos are asset appearance variants and
`NSImage(named:)` resolves those against `NSApp.effectiveAppearance`.
`setAppearance:` re-enters through its own `effectiveAppearance` observer before
the property reads back, so `apply()` carries a reentrancy flag. Without it the
process recurses until the stack runs out.

**`NSApp` is nil while the scene builds its state**, so the AppKit half waits on
`didFinishLaunching`. The snapshot entry points build a second `AppState` from
inside that callback, where the notification has already fired, which is why
`Appearance.init` carries both branches.

**The dashboard is a source list, a sortable table and an inspector.** `DashboardScope`
and the requested dashboard sheet live on `AppState`, because the popover sets both before the
window exists. The table is hand-built: `Table` renders blank under `ImageRenderer`.

**Context menus and Command-K read one list,** `AppState.actions(for:)`. A new service
action goes there.

**Text on a selected service is `onAccent`.** `selectedRow` is solid, so every text, dot and
glyph in a selected row switches colour. A status with no port (Stopped, Failed,
Waiting) is plain tinted text in the port slot, not a pill.

**Compact rows fall back per row, never by dropping content.** With "Compact rows"
on, a row tries one line inside `ViewThatFits` and takes two when that line does
not fit at its ideal width. The one-line variant is `fixedSize` horizontally, so it
is never chosen and then squeezed into truncating the domain. The share badge is
never dropped for room: a forgotten public tunnel is the failure it marks.

**A native control stands in for anything SwiftUI draws as a placeholder.** `Menu` renders
as a broken box under `ImageRenderer`, and `make snapshot` is the design review path. The
"+" buttons are `IconButton`s that pop an `NSMenu`. `TextField` also renders as its
placeholder there, which is why `snapshots/add-route-demo.png` shows empty fields.

## Sharing

Public sharing has three modes, all driven by `TunnelRuntime` from a single `TunnelPlan`.
A quick Cloudflare tunnel, a named Cloudflare tunnel run from a token, and an SSH reverse
forward to a machine the user owns. This is the only part of Localfox that reaches past
loopback, so every rule here exists to keep it bounded.

**A tunnel is never persisted.** No field on `Service`, nothing in `projects.json`, so the
store needs no field for it. A share that came back after a relaunch would be a public URL
nobody remembers opening, which is the one failure this feature cannot have.

**A tunnel never outlives its port.** `AppState.setStatus` tears it down the moment a
service leaves `.running`, including a restart, because Auto can bind a different port the
second time. `stopEverything()` closes tunnels before servers.

**cloudflared dials the port directly, never the proxy.** Routing through Caddy would need
`--no-tls-verify` and a `LocalDomain` that cannot express a public host anyway. Direct
also means Share works before the helper is installed.

**The run is isolated from `~/.cloudflared/config.yml` with `--config /dev/null`.** A
developer who has ever run `cloudflared tunnel login` has one, and its keys merge in
silently. An `ingress:` block there overrides `--url` outright, which would publish a URL
pointing at a service the user never shared. This was measured, not assumed.

**Failures are matched by signal, not by log level.** `--config /dev/null` logs one benign
`ERR Configuration file was empty` on every healthy start, so treating `ERR` as fatal fails
every tunnel.

**The `Host` header is rewritten to `localhost:<port>` by default.** Vite and Next reject
an unknown host outright. It is a preference rather than a constant because Django's
`ALLOWED_HOSTS` and any OAuth callback need the real public name instead.

**Cloudflare publishes the SHA-256 of the extracted binary, not the archive**, despite
listing it under the archive's filename. `Tools/fetch-cloudflared.sh` therefore pins both:
a self-computed archive hash gates the extraction, and Cloudflare's published hash anchors
the result. A straight copy of `fetch-caddy.sh`, which hashes the archive, fails on the
first run.

**Quick tunnels do not support SSE**, and cap at 200 in-flight requests. Both are Cloudflare
limits, and both are why the named mode exists. Say so rather than working around them.

**A named tunnel needs a fixed port.** A tunnel run from a token is managed remotely, so
Cloudflare owns the origin and the `Host` header and cloudflared ignores `--url` and
`--http-host-header` outright. The port is therefore written down in the dashboard, and
`AppState.shareNamed` refuses an Auto service rather than publishing whatever last held it.

**The tunnel token lives in the Keychain and travels in `TUNNEL_TOKEN`.** Never in
`projects.json`, which is meant to be copied between machines, and never in argv, which is
world-readable through `ps`. The hostname beside it is a `UserDefaults` key for the same
reason `SharingPreferences` is: it is a fact about the user's Cloudflare account, not about
the project directory.

**Every difference between the three modes lives on `TunnelPlan`.** How the process is
spawned, how the share proves itself ready, and what a failure means. `TunnelRuntime` is
spawn, drain, poll, hold and tear down, and knows nothing about which mode it is running. A
mode-specific `if case` in the runtime is the smell that something belongs on the plan.

**The runtime holds a `TunnelReader`, not the plan.** A plan carries the Cloudflare token,
which is needed once at spawn and never again. Keeping the whole plan on the running record
would hold a bearer credential for as long as the share and capture it again in the watch
task's closure.

**Everything about a tunnel is guarded by its generation**, including the output drain. A
teardown clears the record before it signals, so an old cloudflared genuinely overlaps its
replacement, and its shutdown banner would otherwise land in the new tunnel's log and be
read as the new tunnel's verdict.

**A named tunnel is live when a connection registers, not when a URL appears.** There is no
banner to read, because the hostname is the one the user typed. Reporting it before
`Registered tunnel connection` hands out an address that answers 502 from the edge.

**SSH runs in `BatchMode`, never `StrictHostKeyChecking=accept-new`.** Accepting a new key
unattended trusts whatever answers first. Batch mode fails instead, and the message says to
connect once from Terminal. This is the one place Localfox is deliberately less convenient
than the tools it borrowed from.

**An SSH share is proved by probing, not by reading the log.** `ssh -N` says nothing at all
when it works, so `PublicReachability` asks the address itself. That is also what catches
the common failure, a remote `sshd` without `GatewayPorts yes`, which binds the forward to
the server's own loopback and reports no error anywhere.

**`PublicReachability` is not `HTTPProbe`.** `HTTPProbe` refuses anything that is not
loopback and has to keep refusing it, because that guard is what stops a dev server walking
the app off the machine with a redirect. The probe for a share only ever uses an address the
user typed and follows no redirects.

## Port routes

A port route is a `Service` of kind `.portRoute`. It has a domain and a fixed port and no
command. `PortRouteWatcher` follows its port and `AppState+Routes.swift` holds the
lifecycle, which also keeps `AppState.swift` under SwiftLint's 600-line `file_length`
warning.

**A route is watched, not owned.** It has no process group, so no signal ever goes to
whatever holds its port.

**Waiting has no route.** A route to a closed port serves 502 under a domain that looks
configured. `syncProxy` takes a port from the status, and `.waiting` carries none.

**The probe dials `127.0.0.1` because Caddy does.** A `::1`-only server is reported as
Waiting on purpose. Probing both would show Running for a route that answers 502.

**Status events travel on one ordered `AsyncStream`.** `PortRouteWatcher.events` feeds a
single consumer loop in `AppState+Routes.swift`. A callback per event was rejected, because
separate main-actor tasks can land `.running` after `.stopped`, and that order decides
whether a route exists.

**Quitting awaits an empty route table, and launch syncs the table once.** A route's server
outlives Localfox, so a route left in Caddy would keep serving a domain with nothing on
screen to stop it. `clearProxy()` is awaited because the app exits right after it.

**Routes are not shareable yet.** Tunnel teardown keys on the origin process group, which a
route does not have.

**Store version 2.** `save` writes 2 only when a service is a port route or a directory is
nil, and 1 otherwise, because a file without those is valid for 1.x. The version is what
stops a 1.x build reading a route as an empty command. `ProjectStore` refuses to save after a failed load, so a refused file is
never overwritten. That guard protects only builds from this version on, because shipped
1.2.0 lacks it and overwrites a file it failed to load.

**Routes draw `arrow.left.arrow.right`, and the header counts waiting separately.** A
waiting route is not running and not failed, so folding it into either count misleads.

## Adopted services

Start on a `.command` service first looks for a server of the user's that already runs in
the service's folder, such as one a coding agent started. `ExistingServerMatcher` is the
pure rule and `ExistingServerFinder` reads the machine. A hit asks Route It, Start Another
Copy or Cancel through an `NSAlert`, for the reason `confirmsPublicShare` gives.

**An adopted service is a port route wearing a command service's row.** Route It adds the id
to `adoptedServiceIDs` and starts `PortRouteWatcher`. Nothing is spawned or saved, and Stop
only stops the watch, so no signal ever reaches a process Localfox did not start.

**Adopted goes to stopped, not waiting.** A route to a closed port waits for it to return.
The server here was somebody else's, so `handle(_:)` ends the adoption on the first
`.waiting`. There is no Restart for it: a restart would spawn the second copy this exists to avoid.

**The walk up from a listener stops at a bare shell or a terminal.** `ProcessRole.boundary`
is the same rule `logicalRoot` uses. `zsh -c` is a wrapper and is walked through, which is
how an agent's `claude` → `zsh -c` → `pnpm` → `node` chain still resolves to the project.

**Localfox's own groups are excluded** by process group, so a service it started never
reads as already running.

## Worktrees

A registered project's linked git worktrees are discovered, never configured.
`GitWorktreeReader` runs `git worktree list --porcelain` and `WorktreeServices` derives each
worktree's services. `Worktrees` holds the result in memory and `AppState+Worktrees.swift` the
lifecycle.

**Discovery runs on CLI requests and when a surface comes forward.** The popover's and the
dashboard's `.task`, and the dashboard's `didBecomeActive`. Never on the status tick, and git is
spawned off the main actor.

**Domains are flat, `<project>-<branch>.localhost`.** Nested under the project's domain, a
cookie for `wishfox.localhost` would reach every worktree, and a branch named `api` would take
`api.wishfox.localhost`. The naming goes through `ProjectDomains.hosts` so the rule stays in one
place.

**A derived id is a hash of the parent id and the worktree path.** Status, the runtime, the
proxy and tunnels key by service id, so a random id would orphan a running server on the next
discovery.

**A live worktree service keeps the value it started with.** `rederive` puts back every active
or transitioning service as it was, domain included, even when its worktree is gone. Its own
live domains are excluded from the clash check, or a running worktree would move to `-2` on the
next open. Anything that iterates services for routing or lookups goes through `allServices` or
`service(id:)`, never `projects` alone.

**A server inside a nested worktree is not the project's own.** `ExistingServerMatcher` takes
the worktree directories as exclusions, or Start on the main project would offer to route its
domain to an agent's server in `.claude/worktrees/`.

## Requests

**Access logging is one file, not one per route.** Every entry carries its `Host`, so
`AccessLogEntry` filters by that. A per-route logger would need `logger_names`, whose shape
has changed between Caddy releases, for no gain.

**Both header maps are deleted by a `filter` encoder.** `should_log_credentials` is not
enough on its own: Caddy redacts only Cookie, Set-Cookie, Authorization and
Proxy-Authorization, so an `X-API-Key` would sit in a root-owned file. `request>headers` and
`resp_headers` are dropped outright, which is what lets the preference say headers are never
recorded. The URL is kept whole, query string included, so say that too rather than calling
it a path.

**The default log excludes what the access log includes.** Caddy sends an entry to every log
whose filters accept it, so without the exclusion every request also lands in `caddy.log`
and the diagnostics pane fills with traffic instead of proxy events.

**Off means absent.** A config built with recording off carries no logger, no exclusion and
no filename, which is what the golden test asserts.

**A `Host` loses its port before it is matched.** Caddy records the header verbatim and a
browser includes the port whenever it is not the scheme's default, so an entry from
`localfox-run up` on 8443 would never match its own route.

**The panel polls only while it is on screen.** The access log is read over XPC, because the
storage root is `0700 root:admin`, so a dashboard nobody is looking at must not pay for it.

**The helper filters by host and reads backwards.** One log holds every route, so shipping
the whole tail across the boundary would send six services' traffic to draw one. The tail is
read in 64 KB chunks from the end until it has enough lines, not as a fixed multi-megabyte
window: this runs every two seconds in the root daemon.

**The parse happens off the main actor.** `AppState` is `@MainActor`, and decoding a hundred
JSON objects there on a timer is a visible hitch for a panel that is only ever read.

## Ports and privilege

Binding 80 and 443 requires root, so the app registers an `SMAppService.daemon` that
launchd runs as root. There is **no unprivileged fallback in the app**: a `:8443` URL
would break the one promise the product makes, and users would hardcode it. Until the
helper is approved, the app shows a setup wall.

`localfox-run up` serves on 8080 and 8443 so the whole path stays developable without
root. That is a CLI affordance only; the app has no such fallback.

## Releases

Push a `vMAJOR.MINOR.PATCH` tag. `.github/workflows/release.yml` archives, signs with
Developer ID, notarizes, staples, builds the DMG and publishes it. `CHANGELOG.md` must
have a `## [X.Y.Z]` section first: it is the GitHub release body and the Sparkle release
notes, and the job fails in its first minute without it.

The release carries three assets: `Localfox-X.Y.Z.dmg`, a version-less `Localfox.dmg`
that the site's `/download` redirect serves, and a one-item `appcast.xml` that
`localfox.kandera.cz/appcast.xml` redirects to. Both go through
`releases/latest/download/`, so a release never needs a site deploy. Appcast enclosures
always use the versioned URL.

**Test an upgrade before shipping it.** A `vX.Y.Z-rc.N` tag publishes a prerelease,
which `releases/latest` skips and the `tap` job ignores. Point an installed build at it
with `defaults write net.kandera.Localfox UpdateFeedOverride
https://github.com/xergic/localfox/releases/download/vX.Y.Z-rc.N/appcast.xml`, which
`InstallGuard` honours for `https` only, and delete the key afterwards. An update swaps
the bundle under a running helper, so check the helper version, the proxy and the CA
before tagging the final release.

**An update replaces the helper without a click.** `HelperClient.refresh` tries `retire`
first, and when the old helper refuses the new app or its replacement never answers, it
runs the Reinstall Helper cycle once per launch. `HelperIdentity.currentTeamIdentifier`
is a `static let` because a live lookup after the binary is replaced on disk can return
nil, and a nil team refuses every client. Up to 1.6.2 every update ended on the setup wall.

A second `tap` job then sets `version` and `sha256` in `Casks/localfox.rb` of
`xergic/homebrew-tap` and pushes. It runs on its own runner with the
`HOMEBREW_TAP_TOKEN` secret, a fine-grained PAT with contents write on the tap
only, so that token never shares a machine with the signing identity.

Signing is inside-out and never uses `--deep`: caddy, then the helper, then the app.
`--deep` is fine for `--verify` only.

The vendored binaries must be signed **after** they land in the bundle, which is what
`attributes: [CodeSignOnCopy]` on each `sources` entry does. The `codeSign: true` key works
on a *dependency* entry, like the helper's, and is silently ignored on a `sources` one:
Caddy carried the ad hoc signature from `fetch-caddy.sh` into the bundle until this was
fixed. `release.yml` now fails the build if either binary is still ad hoc signed.

The daemon plist is sealed into the bundle, so changing it needs a re-sign *and* an
`unregister()`/`register()` cycle or launchd keeps the stale copy.

Both the app and the DMG get notarized and stapled. A ticket stapled to the DMG alone
leaves the copied app waiting on an online check at first launch.

## Git

Conventional Commits, single short sentence, no body, no co-author trailer.
Work on `main` unless the change is large enough to want review in isolation.
