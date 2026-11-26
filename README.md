# Headcraft Roblox Connection

**A modular, server-authoritative admin, moderation and anti-cheat framework for Roblox – with a Cmdr-style command console, a full admin panel, the official Roblox Ban API and an optional connection to the Headcraft backend and Discord.**

Headcraft Roblox Connection is a modular, server-authoritative admin, moderation and anti-cheat framework for Roblox games. It includes a Cmdr-style console (F3) with autocomplete, an arrow-key suggestion list and Tab completion for players, durations, ranks and permissions, plus an eight-page admin panel (F2). More than 35 commands cover kick, ban/tempban via the official Roblox Ban API, mute (hides the muted player's chat), warnings, teleport, ranks and permissions. A rank system with inheritance, group ranks and per-user permissions checks every action on the server. The anti-cheat detects speed, fly, noclip, teleport and remote spam, among others; it starts in monitor mode and only punishes once enabled. Optionally, the game connects to the Headcraft backend over signed HTTPS requests (HMAC-SHA256): sessions, heartbeats, moderation, detections, remote commands from the dashboard and Discord notifications. Without a backend, everything runs offline.

> The in-game texts (command messages, admin panel, notifications) are in German.

---

## Table of contents

1. [Features at a glance](#features-at-a-glance)
2. [Installation](#installation)
3. [Quick start](#quick-start)
4. [Command console and chat commands](#command-console-and-chat-commands)
5. [Command reference](#command-reference)
6. [Argument types](#argument-types)
7. [Ranks and permissions](#ranks-and-permissions)
8. [Moderation](#moderation)
9. [Anti-cheat](#anti-cheat)
10. [Admin panel](#admin-panel)
11. [Headcraft backend and Discord](#headcraft-backend-and-discord)
12. [Configuration reference](#configuration-reference)
13. [Security model](#security-model)
14. [Architecture](#architecture)
15. [Development, building and tests](#development-building-and-tests)
16. [Known limitations](#known-limitations)

---

## Features at a glance

- **Command engine** – 37 commands with aliases, typed arguments, optional and rest arguments, multi-target selectors (`all`, `others`, `admins` …), server-side validation and per-command permissions.
- **Cmdr-style console (F3)** – live suggestions from the server, an 8-row suggestion list you can navigate with ↑/↓, Tab or click to accept, a signature hint that highlights the argument you are typing, command history and an output pane.
- **Chat commands** – every command also works in chat with the `;` prefix.
- **Admin panel (F2)** – eight pages: Overview, Players, Moderation, Anti-Cheat, Commands, Permissions, Logs and Settings.
- **Ranks and permissions** – eight built-in ranks with inheritance, custom roles, group-rank rules, fixed UserId assignments and per-player permission grants and revokes. The game owner (or group owner) is always Owner.
- **Moderation** – permanent and temporary bans through `Players:BanAsync` (the official Roblox Ban API, including alt-account handling by Roblox), kicks, warnings, mutes with automatic expiry, and a persistent moderation history.
- **Mute that really mutes** – muted players cannot send messages, and their chat window and input bar are hidden until the mute ends.
- **Anti-cheat** – 12 server-side detection modules feeding a risk score with decay, thresholds and optional automatic actions. Starts in *Monitor* mode so nothing gets punished before you have checked the results.
- **Backend connection (optional)** – signed requests to the Headcraft API: server heartbeats, player sessions, moderation and detection sync, events, remote commands from the web dashboard, remote configuration and version checks. Discord notifications are sent by the backend, so no Discord token ever lives in your game.
- **Studio installer** – versioned and idempotent, creates a backup before every update, keeps your configuration and rolls back automatically if something fails.
- **Offline first** – without HTTP or a project ID the framework simply runs locally.

---

## Installation

You can install the framework in two ways.

### Option A: the model / Creator Store package

1. Insert the `HeadcraftConnection` model. It lands in `Workspace` and **does nothing there** – the server bootstrap only starts inside `ServerScriptService`.
2. Drag the three folders to their destinations:

   | Package folder | Destination |
   |---|---|
   | `ServerScriptService/Headcraft` | `ServerScriptService` |
   | `ReplicatedStorage/Headcraft` | `ReplicatedStorage` |
   | `StarterPlayer/StarterPlayerScripts/HeadcraftClient` | `StarterPlayer › StarterPlayerScripts` |

3. Delete the now-empty `HeadcraftConnection` folder from `Workspace`.

### Option B: the installer from this repository

1. Open `dist/HeadcraftInstaller.luau` and run its contents in the Studio command bar. For very large scripts, run the parts in `dist/chunks/01.luau` … `NN.luau` one after another instead.
2. The installer:
   - verifies every file with an FNV-1a checksum,
   - builds the new version in a staging folder first,
   - moves an existing installation to `ServerStorage.HeadcraftBackups` (the 3 newest backups are kept),
   - carries over your `Configuration`, `Configuration/Ranks` and the shared configuration,
   - rolls back automatically if inserting fails,
   - prints a report (installed files, HTTP state, next steps).
3. Running it again with the same version changes nothing. To repair an installation, set `_G.HEADCRAFT_INSTALL_FORCE = true` before running it.

---

## Quick start

1. Install the framework (see above) and start a playtest.
2. As the owner of the place you automatically have the **Owner** rank.
3. Press **F2** for the admin panel or **F3** for the console, or type `;help` in chat.
4. Give your team ranks with `setrank <player> <rank>` or permanently in `ServerScriptService › Headcraft › Configuration › Ranks`.
5. Watch the anti-cheat in *Monitor* mode for a while (`detections`, Anti-Cheat page). Switch to `anticheat Enforce` only once you are happy with the results.
6. To use the Headcraft backend, follow [Headcraft backend and Discord](#headcraft-backend-and-discord).

---

## Command console and chat commands

**Console (F3).** Type a command and get suggestions as you type:

- Suggestions come from the server and only show commands you are allowed to run.
- **↑ / ↓** move through the suggestion list. When there are no suggestions, they browse your command history.
- **Tab** or a click inserts the selected suggestion.
- **Enter** runs the command, **Escape** closes the console.
- Above the input, a signature hint such as `ban <targets> [duration] [reason]` highlights the argument you are currently typing.
- Results and errors appear in the output pane, which keeps the last 60 lines.

**Chat.** Prefix any command with `;`, for example `;kick Player123 Spamming`. Names and aliases are case-insensitive.

**Parsing rules:**

- Arguments are separated by spaces. Use quotes for arguments that contain spaces.
- A *rest* argument (usually the reason) takes the rest of the line, quotes optional.
- Optional arguments may be left out. If a word does not fit an optional argument, it moves to the next one. For example, in `ban Player123 Spamming in chat` the word "Spamming" is not a duration, so it becomes part of the reason and the ban is permanent.
- Input is limited to 500 characters.

---

## Command reference

`<arg>` is required, `[arg]` is optional, and `...` marks a rest argument.

### Player and moderation

| Command | Aliases | Arguments | Permission | Description |
|---|---|---|---|---|
| `kick` | `k` | `<targets> [reason...]` | Player.Kick | Kicks one or more online players with a reason. |
| `ban` | `b` | `<targets> [duration] [reason...]` | Player.Ban | Bans one or more players; permanent without a duration. |
| `tempban` | `tb` | `<targets> <duration> [reason...]` | Player.Ban | Bans for a finite duration (`perm` is rejected). |
| `unban` | `ub` | `<target> [reason...]` | Player.Ban | Lifts a ban by player or UserId (also offline). |
| `warn` | `w` | `<targets> <reason...>` | Moderation.Warn | Adds a permanent warning to the player's history. |
| `mute` | `m` | `<targets> [duration] [reason...]` | Moderation.Mute | Mutes players for a duration or permanently. |
| `unmute` | `um` | `<targets> [reason...]` | Moderation.Mute | Lifts a mute. |
| `freeze` | `fz` | `<targets>` | Player.Manage | Freezes players on the server (anchored, no movement). |
| `unfreeze` | `ufz` | `<targets>` | Player.Manage | Releases frozen players and restores movement. |
| `bring` | `br` | `<targets>` | Player.Teleport | Brings players to you. |
| `goto` | `gt` | `<target>` | Player.Teleport | Teleports you to a player. |
| `teleport` | `tp` | `<target> <destination...>` | Player.Teleport | Teleports a player to `x,y,z` or to another player. |
| `respawn` | `rs` | `<targets>` | Player.Manage | Reloads the players' characters. |
| `spectate` | `spec` | `[target or off]` | Admin.Panel | Starts or stops spectating a player. |

### History and profiles

| Command | Aliases | Arguments | Permission | Description |
|---|---|---|---|---|
| `viewhistory` | `vh` | `<target> [limit]` | Moderation.ViewHistory | Moderation history of a player (default 50, 1–200). |
| `viewwarnings` | `vw` | `<target>` | Moderation.ViewHistory | All warnings of a player. |
| `viewprofile` | `vp` | `<target>` | Admin.Panel | Session, rank, bans, mutes, risk and history in one view. |
| `moderationhistory` | `mh` | `[Bans, Warnings, Mutes or History]` | Moderation.ViewHistory | Most recent actions of a given kind. |

### Ranks and permissions

| Command | Aliases | Arguments | Permission | Description |
|---|---|---|---|---|
| `setrank` | `rank` | `<target> <rank>` | Admin.ManageRanks | Sets a player's rank. You cannot change your own rank or assign a rank at or above your own. |
| `removerank` | `derank` | `<target>` | Admin.ManageRanks | Removes a local rank assignment and restores the default. |
| `permissions` | `perms` | `[target]` | Admin.Panel | Shows the rank and resolved permissions (yourself if empty). |
| `grantpermission` | `grant` | `<target> <permission>` | Admin.ManagePermissions | Grants a single permission on top of the rank. |
| `revokepermission` | `revoke` | `<target> <permission>` | Admin.ManagePermissions | Revokes a single permission. |

### Anti-cheat

| Command | Aliases | Arguments | Permission | Description |
|---|---|---|---|---|
| `anticheat` | `ac` | `[Monitor or Enforce] [enabled]` | AntiCheat.Manage | Shows the status, or sets the mode and on/off. |
| `detections` | `dets` | `[target] [limit]` | AntiCheat.ViewDetections | Latest detections, optionally for one player (default 25, 1–200). |
| `detectioninfo` | `di` | `<id>` | AntiCheat.ViewDetections | All fields of one detection. |
| `whitelist` | `wl` | `<target> [true or false]` | AntiCheat.Manage | Exempts a player from the anti-cheat. |
| `blacklist` | `bl` | `<target> [true or false]` | AntiCheat.Manage | Removes a player from the whitelist. |
| `setrisk` | `sr` | `<target> <score>` | AntiCheat.Manage | Sets the risk score directly (0–10000). |
| `resetrisk` | `rr` | `<target>` | AntiCheat.Manage | Resets the risk score to zero. |

### Server and utility

| Command | Aliases | Arguments | Permission | Description |
|---|---|---|---|---|
| `announce` | `say` | `<message...>` | Server.Announce | Server-wide announcement to all players. |
| `serverinfo` | `si` | – | Admin.Panel | Uptime, player count, place and job. |
| `players` | `pl` | `[limit]` | Admin.Panel | Active players with rank, session and risk score. |
| `shutdown` | `sd` | – | Server.Shutdown | Announces and then shuts down the server. |
| `clearlogs` | `cl` | – | Logs.Manage | Clears the admin, security and system logs and the moderation history. |
| `help` | `h` | `[command]` | – | Commands you are allowed to use, or details of one command. |
| `cmds` | `commands` | `[category]` | – | Lists your allowed commands, optionally filtered by category. |

---

## Argument types

| Type | Accepts | Examples |
|---|---|---|
| player | Full name, name prefix, `@DisplayName`, UserId (also offline players), `me` | `Player123`, `Play`, `@Builder`, `156`, `me` |
| players | Everything *player* accepts, plus `all`, `others`, `random`, `admins`, `nonadmins` | `all`, `others`, `admins` |
| duration | Seconds as a plain number, unit combinations (`s m h d w`), `perm` / `permanent` | `90`, `30s`, `10m`, `2h`, `1d12h`, `1w`, `perm` |
| rank | Any built-in or custom rank (case-insensitive) | `Moderator`, `admin` |
| permission | A known permission, a family wildcard or `*` | `Moderation.Warn`, `Player.*` |
| boolean | `true/false`, `1/0`, and the German `ja/nein`, `an/aus` | `true` |
| integer | Whole numbers within the command's range | `25` |
| command | A command name or alias | `ban`, `tp` |

Invalid durations such as `10x`, `-5m` or `0` are rejected with a clear message.

---

## Ranks and permissions

### Built-in ranks

| Rank | Priority | Inherits | Adds |
|---|---|---|---|
| Player | 0 | – | – |
| TrialModerator | 40 | Player | Moderation.Warn, Moderation.Mute, Moderation.ViewHistory |
| Moderator | 50 | TrialModerator | Player.Kick, Player.Teleport, AntiCheat.ViewDetections, Admin.Panel |
| Developer | 60 | Player | Admin.Panel, Logs.View, AntiCheat.ViewDetections, Server.Announce |
| Admin | 70 | Moderator | Player.Ban, Player.Manage, AntiCheat.Manage, Server.Manage, Server.Announce, Logs.View |
| HeadAdmin | 80 | Admin | Admin.ManageRanks, Admin.ManagePermissions, Logs.Manage |
| CoOwner | 90 | HeadAdmin | Server.Shutdown |
| Owner | 100 | CoOwner | `*` (everything) |

### All permissions

`Player.Kick`, `Player.Ban`, `Player.Teleport`, `Player.Manage`, `Moderation.Warn`, `Moderation.Mute`, `Moderation.ViewHistory`, `AntiCheat.ViewDetections`, `AntiCheat.Manage`, `Admin.ManageRanks`, `Admin.ManagePermissions`, `Admin.Panel`, `Server.Manage`, `Server.Announce`, `Server.Shutdown`, `Logs.View`, `Logs.Manage`. Wildcards such as `Player.*` cover a whole family, and `*` covers everything.

### Where ranks come from

The sources are checked in this order: backend sync, then the DataStore (`Headcraft_Ranks`, written by `setrank`), then `Configuration/Ranks`. The owner of the place (or the owner of the owning group) is always Owner. Players can only act on players with a lower rank (the Owner can act on everyone), and can only assign ranks below their own.

```lua
-- ServerScriptService › Headcraft › Configuration › Ranks
UserIds = { [1234567] = "Admin" },
Groups = { { GroupId = 123456, MinRank = 250, Rank = "HeadAdmin" } },
Roles = {
    Builder = { Name = "Builder", Priority = 55, Inherits = { "Player" }, Permissions = { "Admin.Panel" }, Color = "#38BDF8" },
},
```

---

## Moderation

- **Bans** use `Players:BanAsync` (`ApplyToUniverse = true`, alt accounts included, `Duration = -1` for permanent bans), so Roblox itself keeps banned players and their alt accounts, as detected by Roblox, out of every place and server of the experience. `unban` calls `Players:UnbanAsync`. The framework also stores every ban in its own DataStore, together with the reason, moderator, duration and expiry, so it can show them in the history and the admin panel. In Studio, Roblox skips the Ban API calls; they only take effect on live servers.
- **Temporary bans** and **mutes** expire automatically, also across server restarts.
- **Mutes** block messages through `TextChatService` and hide the muted player's chat window and input bar until the mute ends. The previous chat state is restored afterwards.
- **Warnings** are permanent entries in the player's history.
- **History** – every action (who, whom, what, why, when) is written to a persistent history that `viewhistory`, `viewprofile`, `moderationhistory` and the admin panel read.
- **Self-protection** – you cannot ban yourself, and you can only act on players with a lower rank than yours.

---

## Anti-cheat

All checks run on the server. Nothing the client reports is trusted.

| Module | What it detects |
|---|---|
| Speed | Horizontal distance per time compared with the server-side allowed WalkSpeed plus tolerance. |
| Fly | Time in the air without ground contact (downward raycast), vertical speed and humanoid state; swimming, climbing, sitting and ragdoll are excluded. |
| Noclip | Raycasts between the last and the current position against colliding geometry. Parts tagged `HeadcraftNoclipIgnore` are ignored. |
| Teleport | Jumps of more than a set number of studs in one sample without a registered movement exception. |
| Jump | Infinite jump (gaining height in mid-air) and manipulated jump heights. |
| Humanoid | WalkSpeed, JumpPower, HipHeight, PlatformStand, MaxHealth and health regeneration compared with the values the server expects. |
| Physics | Implausible assembly velocities, fling spikes and abused network ownership. |
| Remote | Rate-limit and validation violations on framework remotes, plus game remotes you register. |
| Tool | Tools in the character or backpack that the server did not hand out (opt-in strict mode). |
| Character | Missing, renamed or deleted required parts compared with a baseline taken at spawn. |
| Instance | Client-created movers in the character and unanchored, network-owned parts near the player (strict movers opt-in). |
| Pattern | Several small violations from different categories within a time window. |

**Risk and actions.** Every detection adds to the player's risk score, which decays over time (`RiskDecayPerMinute`). Thresholds map the score to actions: Log, NotifyAdmin, Warn, Kick, TempBan and Ban, each with its own cooldown.

**Modes.** In **Monitor** mode (the default) detections are only logged and shown to admins. In **Enforce** mode with `AutomaticActions = true` the actions are carried out.

**Legitimate movement.** If your game teleports or speeds up players itself, register this through the `MovementExceptions` service so it is not flagged. Tools you hand out can be allowed with `DetectionManager:AllowTool(player, toolName)`.

---

## Admin panel

Press **F2**. The panel is only built for players with at least one admin permission, and every button still goes through the same server-side permission check as the commands.

| Page | Contents |
|---|---|
| Overview | Uptime, player count, detections in the last hour and a live activity feed. |
| Players | Live player list with rank, risk and account age; actions for the selected player. |
| Moderation | Bans, mutes and warnings with history. |
| Anti-Cheat | Mode, recent detections and per-player risk. |
| Commands | Every command you may use, with aliases, arguments and description, plus an input to run commands. |
| Permissions | Ranks, inheritance and individual permission grants. |
| Logs | Admin, security and system logs. |
| Settings | Anti-cheat switches (enabled, mode, automatic actions), framework status and backend connection. |

Toasts inform admins about detections, moderation actions and announcements in real time.

---

## Headcraft backend and Discord

The backend connection is optional. When enabled, the game server talks to the Headcraft API (`https://api.headcraft.cloud/roblox/v1`):

- **Authentication** – `POST /auth/verify` at startup. Every request carries `X-Project-Id`, `X-Api-Key`, `X-Timestamp` and `X-Nonce`. If your project requires signatures, an `X-Signature` (HMAC-SHA256 over timestamp, nonce, method, path and the SHA-256 of the canonical JSON body) is added as well.
- **Server heartbeats** with the current player list every 30 seconds.
- **Player sessions**, **moderation actions**, **detections** and **events** are queued and sent in batches, with retries, exponential backoff, `Retry-After` handling and a circuit breaker.
- **Remote commands** – the server polls the dashboard for commands (kick, ban, tempban, unban, warn, mute, unmute, announce, setrank, kill, heal, settime, setgravity, cleanup, shutdown) and acknowledges each one with its result.
- **Remote configuration** is fetched every 5 minutes, and version checks report the installed framework version.
- **Bans from the dashboard** are enforced in game through the Roblox Ban API.
- **Discord** – notifications are sent by the backend. The game never holds a Discord token.

### Setup

1. Create a project in the Headcraft dashboard and copy the project ID (`prj_…`).
2. Set `ProjectId` in `ServerScriptService › Headcraft › Configuration`.
3. Store the API key in the **Creator Hub → your experience → Secrets** as `headcraft_api_key`. Never paste it into a script.
4. Turn on **Game Settings → Security → Allow HTTP Requests**.
5. If the dashboard enforces signatures, set `Credentials.SigningSecret` in the server configuration. This file is never replicated to clients.

For Studio testing only, `Credentials.FallbackApiKey` can hold a key. It is ignored outside Studio – leave it empty before you publish.

---

## Configuration reference

`ServerScriptService › Headcraft › Configuration` (server only):

| Key | Default | Meaning |
|---|---|---|
| `ProjectId` | `"YOUR_PROJECT_ID"` | Headcraft project ID. |
| `Credentials.SecretName` | `"headcraft_api_key"` | Name of the Roblox secret that holds the API key. |
| `Credentials.FallbackApiKey` | `nil` | Studio-only test key. |
| `Credentials.SigningSecret` | `nil` | Only needed when signatures are enforced. |
| `Backend.Enabled` | `true` | Turns the backend connection on or off. |
| `Backend.BaseURL` | `https://api.headcraft.cloud/roblox/v1` | API endpoint. |
| `Backend.TimeoutSeconds` / `MaxRetries` | `10` / `3` | Request timeout and retries. |
| `Backend.SyncIntervalSeconds` | `15` | How often queues are sent. |
| `Backend.HeartbeatSeconds` | `30` | Heartbeat interval. |
| `Backend.CommandPollSeconds` | `10` | Remote command polling interval. |
| `Backend.ConfigRefreshSeconds` | `300` | Remote configuration refresh. |
| `Backend.DetectionBatchSize` / `MaxQueue` | `25` / `500` | Batch size and queue limit. |
| `Backend.Events` | server lifecycle on, player events off | Which of the 11 event types are also sent to `/events`. |
| `AntiCheat.Enabled` | `true` | Master switch. |
| `AntiCheat.DetectionMode` | `"Monitor"` | `Monitor` or `Enforce`. |
| `AntiCheat.AutomaticActions` | `false` | Carry out actions when thresholds are reached. |
| `AntiCheat.RiskDecayPerMinute` | `2` | Risk decay. |
| `AntiCheat.Thresholds` | 0 / 10 / 20 / 40 / 70 / 100 | Log, NotifyAdmin, Warn, Kick, TempBan, Ban. |
| `AntiCheat.Actions` | cooldowns, TempBan 24 h | Per-action switches, cooldowns and durations. |
| `AntiCheat.Modules` | all on | Per-module switches; `Tool.Strict` and `Instance.StrictMovers` are opt-in. |
| `Admin.Prefix` | `";"` | Chat command prefix. |
| `Logging.Level` / `MaxEntries` | `"Info"` / `1000` | Log level and size. |

`ReplicatedStorage › Headcraft › Shared › Configuration` (visible to clients, so never put secrets here): `Admin.Prefix`, `Interface.Enabled`, `Interface.Theme`, `Interface.ToggleKey` (`F2`) and `Interface.ConsoleKey` (`F3`).

---

## Security model

- **Server-authoritative.** Every command, panel action and autocomplete request is validated on the server: types, ranges, permissions, rank hierarchy and rate limits. Hiding UI is never the only protection.
- **No secrets in replicated code.** API key and signing secret stay on the server, preferably in Roblox Secrets. The shared configuration contains no credentials.
- **No dynamic code.** No `loadstring`, no downloaded code, no remote requires.
- **Rate-limited remotes** – violations are reported to the anti-cheat's Remote module.
- **Signed backend requests** with a timestamp and nonce against replay attacks.
- **Persistence** – bans, mutes, warnings, history, ranks and the whitelist are stored in DataStores and read again after server restarts.

---

## Architecture

```
ServerScriptService/Headcraft
├── Bootstrap            starts the framework (only inside ServerScriptService)
├── Configuration        server configuration + Ranks
├── Core                 Framework, ModuleLoader, DataService, EventService, PermissionService,
│                        PlayerService, RemoteService, AdminRequests
├── Commands             CommandParser, CommandExecutor, CommandRegistry, TypeRegistry,
│                        PermissionChecker, Definitions/ (Player, Moderation, Permissions,
│                        AntiCheat, Server, Utility)
├── Moderation           BanService, KickService, MuteService, WarnService, HistoryService
├── AntiCheat            DetectionManager, RiskManager, DetectionLogger, MovementExceptions,
│                        Detections/ (12 modules)
└── Backend              APIClient, Authentication, Crypto, SyncManager, UpdateManager
ReplicatedStorage/Headcraft
├── Client               AdminUI (+ 8 pages), Console, CommandClient, ChatControl,
│                        Notifications, Interface (Theme, Components)
├── Shared               Constants, Types, Configuration, Utilities
└── Remotes              Command, Request, Autocomplete (RemoteFunction); Push, ClientReport (RemoteEvent)
StarterPlayer/StarterPlayerScripts/HeadcraftClient
```

Each service is a module with `Name`, `Dependencies`, `Init`, `Start` and `Destroy`. The module loader sorts the services by their dependencies, initializes them and then starts them. A failing optional service is logged without taking the rest down. The full integration contract is in [`docs/CONTRACT.md`](docs/CONTRACT.md), and the backend API is documented in [`docs/BACKEND_API.md`](docs/BACKEND_API.md).

---

## Development, building and tests

| Path | Purpose |
|---|---|
| `src/` | Source code in Rojo layout (`.server.luau` = Script, `.client.luau` = LocalScript, `.luau` = ModuleScript, `init.luau` = folder module). |
| `tools/build_installer.py` | Builds `dist/HeadcraftInstaller.luau`, `dist/chunks/` and the manifest. `--force` builds a repair installer. |
| `tools/build_package.py` | Builds `dist/package/`, which creates the publishable `Workspace.HeadcraftConnection` package from `src/` only. It aborts if anything looks like a secret. |
| `tools/studio_push.py` | Sends Luau files to a running Studio through the Studio MCP server. |
| `tools/smoke.ps1`, `tools/ui_check.ps1` | Automated smoke tests and admin panel checks in a playtest. |
| `tools/scan_hidden.py` | Scans the sources for hidden Unicode and suspicious patterns. |
| `tests/commands_test.luau` | 128 command test cases: every command, argument type, duration, reason, permission and failure path, including the effects in the services. |
| `tests/crypto_vectors.luau`, `tests/crypto_reference.py` | SHA-256, HMAC and request-signature test vectors, checked against Python. |
| `tests/smoke_server.luau`, `tests/smoke_client.luau`, `tests/ui_probe.luau` | Server, client and UI smoke tests. |

```powershell
python tools/build_installer.py
python tools/build_package.py
```

---

## Known limitations

- `BanAsync` / `UnbanAsync` are skipped by Roblox in Studio; bans only take real effect on live servers (the framework's own ban records work everywhere).
- Commands that need a second player (`bring`, `goto` towards someone else) can only be tested fully with several players, for example with Studio's multi-client test or on a live server.
- The in-game interface is German.
