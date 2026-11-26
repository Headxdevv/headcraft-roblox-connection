# Headcraft Roblox Connection – Integrations-Vertrag (verbindlich für alle Agenten)

Dieses Dokument ist die einzige Quelle für Schnittstellen zwischen den Arbeitspaketen.
Wer ein Paket umsetzt, hält sich exakt an Namen, Pfade und Signaturen. Abweichungen nur,
wenn sie hier vorher ergänzt werden.

## 1. Dateilayout (Rojo-kompatibel, Quelle unter `src/`)

| Dateiname                 | Roblox-Instanz                          |
|---------------------------|-----------------------------------------|
| `Name.luau`               | ModuleScript `Name`                     |
| `Name.server.luau`        | Script `Name` (RunContext Legacy)       |
| `Name.client.luau`        | LocalScript `Name`                      |
| `Ordner/init.luau`        | ModuleScript `Ordner`, Geschwister werden Kinder |
| `Ordner/` ohne init       | Folder `Ordner`                         |

```
src/ReplicatedStorage/Headcraft/
  Shared/Types.luau  Constants.luau  Configuration.luau  Utilities/{Signal,Maid,Log,RateLimiter,Ring,Util}.luau
  Client/AdminUI/...  CommandClient/...  Notifications/...  Interface/{Theme,Components...}
src/ServerScriptService/Headcraft/
  Bootstrap.server.luau
  Configuration/{init.luau (ServerConfig), Ranks.luau}
  Core/{Framework,ModuleLoader,PermissionService,PlayerService,EventService,DataService,RemoteService}.luau
  Backend/{APIClient,Authentication,RequestManager,SyncManager,UpdateManager}.luau
  Commands/{CommandRegistry,CommandParser,CommandExecutor,PermissionChecker,TypeRegistry}.luau
  Commands/Definitions/{Player,Server,AntiCheat,Moderation,Permissions}.luau
  Moderation/{BanService,WarnService,KickService,MuteService,HistoryService}.luau
  AntiCheat/{DetectionManager,RiskManager,MovementExceptions,DetectionLogger}.luau
  AntiCheat/Detections/{Speed,Fly,Noclip,Teleport,Jump,Humanoid,Physics,Remote,Tool,Character,Pattern,Instance}.luau
  Tests/...  (TestRunner + Specs)
src/StarterPlayer/StarterPlayerScripts/HeadcraftClient.client.luau
```
Es gibt keinen Inhalt in StarterGui: Die Admin-GUI wird vom Client-Code nur für berechtigte
Spieler aufgebaut (in `PlayerGui`), damit Nicht-Admins die UI gar nicht erhalten.

Sprache: Luau mit `--!strict` wo praktikabel. Kommentare/UI-Texte deutsch mit echten Umlauten (UTF-8).
Keine `loadstring`, kein `require(assetId)`, keine HTTP-Downloads von Code.

## 2. Server-Modulvertrag

Jedes Modul unter `ServerScriptService/Headcraft/{Core,Backend,Commands,Moderation,AntiCheat}`
(außer reinen Hilfsmodulen und `Definitions/*`, `Detections/*`) ist ein **Service**:

```lua
local Service = {
    Name = "BanService",                 -- eindeutig, = Dateiname
    Dependencies = { "DataService", "EventService" }, -- Init-Reihenfolge
}
function Service:Init(framework) end   -- nicht yielden länger als nötig, keine Spieler-Events feuern
function Service:Start() end           -- darf yielden (wird in task.spawn aufgerufen)
function Service:Destroy() end         -- optional, räumt Verbindungen auf
return Service
```

`Framework` (Core/Framework.luau):
```lua
Framework.Version : string               -- "1.0.0" (aus Constants.Version)
Framework:GetService(name: string): any  -- error wenn unbekannt
Framework:TryGetService(name): any?
Framework.Config                          -- gemergte Server-Konfiguration (siehe §4)
Framework.Log                             -- Shared/Utilities/Log Instanz, Log:Info/Warn/Error/Debug(tag, msg, data?)
Framework.Started : boolean
Framework:Start()                         -- idempotent; zweiter Aufruf = no-op + Warnung
```
`ModuleLoader` lädt alle Services aus den genannten Ordnern, sortiert topologisch nach
`Dependencies`, ruft `Init` in Reihenfolge, dann `Start` je in `task.spawn`. Fehler eines
Services werden geloggt, das Framework läuft weiter (Service als `Failed` markiert).
`Framework:GetStatus()` → `{ [name]: "Ok" | "Failed" | "Disabled" }`.

Bootstrap.server.luau: `require(Core.Framework):Start()` – mehr nicht. Guard gegen Doppelstart
über Attribut `HeadcraftStarted` an `ServerScriptService.Headcraft`.

## 3. Kernservices (Paket A)

**EventService** – serverinterner Bus:
```lua
EventService:Fire(eventName: string, payload: table)
EventService:Connect(eventName: string, fn: (payload) -> ()) -> connection {Disconnect}
```
Feste Eventnamen (Konstanten in `Shared/Constants.Events`):
`PlayerJoined {userId,name}`, `PlayerLeft {userId,name,sessionSeconds}`,
`Detection {detection: Detection}`, `ModerationAction {action: ModerationRecord}`,
`CommandExecuted {userId, commandName, rawText, success, message}`,
`RankChanged {userId, rank, by}`, `SecurityAlert {userId?, kind, message, data}`,
`ServerEvent {kind, message, data}`, `ConfigChanged {path, value}`.
EventService leitet Events mit Discord-Relevanz an `SyncManager:QueueEvent(name,payload)` weiter.

**DataService** – DataStore-Wrapper mit Cache, Retry (3x, exp. Backoff), Budget-Prüfung
(`DataStoreService:GetRequestBudgetForRequestType`), Studio-Fallback auf In-Memory wenn
API-Zugriff nicht erlaubt:
```lua
DataService:Get(storeName, key): (boolean, any)
DataService:Set(storeName, key, value): boolean
DataService:Update(storeName, key, fn(old) -> new): (boolean, any)
DataService:Remove(storeName, key): boolean
```
Store-Namen: `Headcraft_Bans`, `Headcraft_Warnings`, `Headcraft_History`, `Headcraft_Ranks`, `Headcraft_Settings`.

**RemoteService** – erstellt/findet `ReplicatedStorage.Headcraft.Remotes` mit:
- RemoteFunction `Command`   – Client → Server: `(text: string)` → `CommandResult`
- RemoteFunction `Request`   – Client → Server: `(action: string, args: table?)` → `{ok, data?, error?}`
- RemoteEvent `Push`         – Server → Client: `(channel: string, payload: table)`
- RemoteEvent `ClientReport` – Client → Server: `(kind: string, data: table)` (nicht vertrauenswürdig, nur Indiz)
- RemoteFunction `Autocomplete` – `(text: string)` → `{ suggestions: {Suggestion} }`
API:
```lua
RemoteService:OnRequest(action: string, permission: string?, handler: (player, args) -> any)
RemoteService:OnCommand(handler: (player, text) -> CommandResult)
RemoteService:OnAutocomplete(handler)
RemoteService:OnClientReport(handler: (player, kind, data) -> ())
RemoteService:Push(player, channel, payload)
RemoteService:PushToPermission(permission: string, channel, payload) -- alle Spieler mit Permission
RemoteService:PushAll(channel, payload)
```
Jeder Remote-Eingang: Typprüfung aller Argumente, Größenlimit (Strings ≤ 500 Zeichen,
Tabellen ≤ 50 Einträge, Tiefe ≤ 3), Rate-Limit pro Spieler (Command 10/10s, Request 30/10s,
Autocomplete 20/5s, ClientReport 20/10s). Verstöße → `EventService:Fire("SecurityAlert", …)`
und an `AntiCheat` als Remote-Missbrauch melden (`DetectionManager:Report(...)` via TryGetService).
Permission für `OnRequest` wird serverseitig vor dem Handler geprüft.

Push-Kanäle: `Toast {kind:"info"|"success"|"warning"|"error", title, message}`,
`Detection {Detection}`, `Activity {ActivityItem}`, `PermissionsChanged {permissions:{string}, rank}`,
`Announcement {message, from}`, `Spectate {targetUserId?}`, `Freeze {frozen:boolean}`.

**PlayerService** – Sitzungsdaten, `PlayerService:GetSession(userId)` →
`{userId, name, displayName, joinedAt, accountAge, ping (GetNetworkPing), frozen, muted}`.
Bei Join: Bancheck über `BanService:CheckBan(userId)` (TryGetService) → Kick mit Grund.
Fires `PlayerJoined/PlayerLeft`. `PlayerService:FindPlayers(query, executor)` für Zielauswahl:
`me`, `all`, `others`, `random`, `admins`, `nonadmins`, `@displayName`-Präfix, Namenspräfix
(Groß-/Kleinschreibung egal), kommagetrennte Liste, numerische UserId.

**PermissionService** (Paket A):
Rollen: `Owner(100) CoOwner(90) HeadAdmin(80) Admin(70) Developer(60) Moderator(50) TrialModerator(40) Player(0)`
plus Custom Roles (Priorität frei). Rolle: `{Name, Priority, Inherits: {string}?, Permissions: {string}, Color: string}`.
Permissions (Konstanten `Shared/Constants.Permissions`):
`Player.Kick, Player.Ban, Player.Teleport, Player.Manage, Moderation.Warn, Moderation.Mute,
Moderation.ViewHistory, AntiCheat.ViewDetections, AntiCheat.Manage, Admin.ManageRanks,
Admin.ManagePermissions, Admin.Panel, Server.Manage, Server.Announce, Server.Shutdown, Logs.View, Logs.Manage`
und Wildcards `Player.*`, `*`.
Quellen in Priorität: Backend-Sync > DataStore (`Headcraft_Ranks`) > `Configuration/Ranks.luau`
(UserIds, Group-Ranks `{GroupId, MinRank, Rank}`). Place-Owner (game.CreatorId bzw. Gruppenbesitzer)
ist immer Owner. Individuelle Grants/Revokes pro UserId überschreiben Rollenrechte (Revoke > Grant > Rolle).
```lua
PermissionService:Has(playerOrUserId, permission): boolean
PermissionService:GetRank(userId): Role
PermissionService:GetPermissions(userId): {string}  -- aufgelöst, ohne Wildcards expandiert
PermissionService:CanTarget(executorId, targetId): boolean  -- strikt höhere Priorität (Owner darf alles; sich selbst ok)
PermissionService:SetRank(executorId, targetId, rankName): (boolean, string?)
PermissionService:RemoveRank(executorId, targetId): (boolean, string?)
PermissionService:Grant(executorId, targetId, permission) / :Revoke(...)
PermissionService:GetRoles(): {Role}
PermissionService:CreateRole(executorId, role) / :DeleteRole(executorId, name)
PermissionService.Changed : Signal(userId)
```
Niemand kann Rang ≥ eigenem Rang vergeben oder eine Permission vergeben, die er nicht selbst hat.

## 4. Konfiguration

`ReplicatedStorage/Headcraft/Shared/Configuration.luau` – NUR unkritisch (für Client sichtbar):
```lua
{ Admin = { Prefix = ";" }, Interface = { Enabled = true, Theme = "Dark", ToggleKey = "F2" } }
```
`ServerScriptService/Headcraft/Configuration/init.luau` (ServerConfig, nie repliziert):
```lua
{
  ProjectId = "YOUR_PROJECT_ID",
  Credentials = { SecretName = "headcraft_api_key", FallbackApiKey = nil }, -- FallbackApiKey nur Studio-Tests
  Backend = { Enabled = true, BaseURL = "https://api.headcraft.cloud/roblox", Version = "v1",
              TimeoutSeconds = 10, MaxRetries = 3, SyncIntervalSeconds = 60, HeartbeatSeconds = 120,
              DetectionBatchSize = 25, MaxQueue = 500 },
  AntiCheat = { Enabled = true, DetectionMode = "Monitor", -- "Monitor" | "Enforce"
                AutomaticActions = false, Thresholds = {...}, Actions = {...}, Modules = {...} },
  Admin = { Enabled = true, Prefix = ";" },
  Interface = { Enabled = true, Theme = "Dark" },
  Logging = { Level = "Info", MaxEntries = 1000 },
}
```
Der API-Key kommt aus `HttpService:GetSecret(SecretName)` (Roblox Secrets Store). Fallback nur
wenn `RunService:IsStudio()`.

## 5. Gemeinsame Typen (`Shared/Types.luau`)

```lua
export type Severity = "Information" | "Low" | "Medium" | "High" | "Critical"
export type Detection = { Id: string, UserId: number, Category: string, Severity: Severity,
  Confidence: number --[[0..1]], RiskScore: number, Timestamp: number, Metadata: {[string]: any} }
export type ModerationRecord = { Id: string, Type: "Ban"|"TempBan"|"Unban"|"Warn"|"Kick"|"Mute"|"Unmute",
  UserId: number, ModeratorId: number, Reason: string, Timestamp: number, ExpiresAt: number?, Source: "Command"|"AntiCheat"|"Backend"|"UI" }
export type CommandResult = { success: boolean, message: string, data: any? }
export type Suggestion = { text: string, display: string, description: string? }
export type ActivityItem = { Id: string, Kind: string, Message: string, Timestamp: number, UserId: number? }
```
IDs: `HttpService:GenerateGUID(false)`. Timestamps: `os.time()` (Sekunden, UTC). Detection-Timestamp `workspace:GetServerTimeNow()`.

## 6. Moderation (Paket B)

```lua
BanService:Ban(moderatorId, userId, reason, durationSeconds?: number, source?) -> (boolean, string)
BanService:Unban(moderatorId, userId, reason, source?) -> (boolean, string)
BanService:CheckBan(userId) -> ModerationRecord?   -- abgelaufene TempBans gelten als nicht gebannt
BanService:GetActiveBans() -> {ModerationRecord}   -- Cache der in dieser Session bekannten
```
Bans: DataStore + zusätzlich `Players:BanAsync` (Roblox Ban API, mit pcall; ApplyToUniverse=true) wenn verfügbar.
`WarnService:Warn(modId, userId, reason) / :GetWarnings(userId) / :ClearWarnings(modId, userId)`;
`KickService:Kick(modId, userId, reason)`; `MuteService:Mute(modId, userId, durationSeconds?, reason) / :Unmute / :IsMuted`
(Mute über TextChatService `ShouldDeliverCallback` bzw. `TextChannel` – serverseitig).
`HistoryService:Add(record) / :Get(userId, limit?) / :GetRecent(limit?) / :Clear(modId)`.
Jede Aktion: CanTarget-Prüfung, Record erzeugen, `HistoryService:Add`, `EventService:Fire("ModerationAction")`.

## 7. Command Engine (Paket B)

Command-Definition:
```lua
{
  Name = "kick", Aliases = {"k"}, Category = "Player", Description = "…",
  Permission = "Player.Kick",
  Args = { { Name = "targets", Type = "players", Required = true, Description = "…" },
           { Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true } },
  Run = function(context, args) -> (boolean, string, any?) end,
}
```
`context = { Executor: Player?, ExecutorId: number, Framework, Reply: (msg) -> (), Source: "Chat"|"UI"|"Console"|"Test" }`.
Argtypen (TypeRegistry, erweiterbar): `string, number, integer, boolean, player, players, duration ("10m","2h","7d","perm"),
rank, permission, command, detectionId`. Jeder Typ: `Parse(raw, context) -> (ok, value|err)`, `Suggest(partial, context) -> {Suggestion}`.
`CommandRegistry:Register(def)` / `:Unregister(name)` / `:Get(nameOrAlias)` / `:GetAll()` / `:GetForUser(userId)`.
`CommandParser:Parse(text) -> {name, rawArgs}` (Präfix optional, Anführungszeichen für Leerzeichen, mehrere Commands mit `|` nicht nötig).
`CommandExecutor:Execute(executorId, text, source) -> CommandResult` – Permission-Check (PermissionChecker), Arg-Validierung,
pcall, Logging (`CommandExecuted`), Command-History (letzte 100/Server, 20/Spieler).
Chat: TextChatService – Nachrichten mit Präfix werden serverseitig ausgeführt (`TextChatService.SendingMessage` ist Client;
nutze serverseitig `TextChannel.ShouldDeliverCallback` oder registriere TextChatCommand `/hc`), plus UI-Konsole über Remote `Command`.
Alle Commands aus dem Auftrag vollständig implementieren.

## 8. Anti-Cheat (Paket C)

`DetectionManager:Report(userId, category, severity, confidence, metadata) -> Detection`
`DetectionManager:GetRecent(limit?, userId?) -> {Detection}` (Ringpuffer, max 1000)
`DetectionManager:GetById(id)`
`RiskManager:Add(userId, score)` / `:Get(userId)` / `:Reset(userId)` / `:Set(userId, score)`; Score verfällt über Zeit (konfigurierbar).
`MovementExceptions:Grant(player, kind: "Teleport"|"Launch"|"Vehicle"|"Knockback"|"Custom", seconds, data?)` – öffentliche API
für Spielentwickler; ebenso Attribut `HeadcraftMovementException` (Zahl = Sekunden) am Character und
`Framework:GetService("MovementExceptions"):Teleport(player, cframe)` als legitimer Teleport.
Whitelist/Blacklist: `DetectionManager:SetWhitelisted(userId, bool)` (persistiert `Headcraft_Settings`).
Detection-Module sind Tabellen `{Name, Category, Init(ctx), OnHeartbeat?(dt), OnCharacter?(player, character), OnRemote?(...)}`
und werden vom DetectionManager geladen. Ein zentraler Heartbeat mit Sampling-Intervall (z. B. 0.25 s), kein Loop pro Spieler.
Aktionen nach Schwellwert (Config): Log, NotifyAdmin (Push an `AntiCheat.ViewDetections`), Warn, Kick, TempBan, Ban –
nur wenn `DetectionMode == "Enforce"` und `AutomaticActions == true`. Server ist autoritativ; ClientReport nur Zusatzindiz (Confidence ≤ 0.3).

## 9. Backend (Paket A)

Basis: `{BaseURL}/{Version}` = `https://api.headcraft.cloud/roblox/v1`. JSON. Header:
`Content-Type: application/json`, `X-Headcraft-Project: <ProjectId>`, `X-Headcraft-Version: <Framework.Version>`,
`Authorization: Bearer <apiKey>` (Secret via `secret:AddPrefix("Bearer ")`) nur beim Handshake; danach `Authorization: Bearer <sessionToken>`.
Routen (Backend muss diese implementieren – siehe `docs/BACKEND_API.md`):
```
POST /auth/handshake        {placeId, universeId, jobId, privateServer, version} -> {token, expiresIn, serverId}
GET  /config                -> {antiCheat?, admin?, interface?}   (wird über ServerConfig gemergt, nur erlaubte Felder)
POST /servers/heartbeat     {serverId, players, uptime, fps, memoryMb} -> {commands?: [{id,type,data}]}
POST /players/join          {userId, name, displayName, accountAge}  -> {banned?: ModerationRecord, rank?: string}
POST /players/leave         {userId, sessionSeconds}
GET  /moderation/{userId}   -> {ban?: ModerationRecord, warnings: [ModerationRecord]}
POST /moderation/actions    {records: [ModerationRecord]}
POST /detections            {detections: [Detection]}
GET  /permissions           -> {roles: [Role], assignments: [{userId, rank, grants?, revokes?}]}
POST /events                {events: [{name, payload, timestamp}]}   (Discord-Weiterleitung im Backend)
GET  /version?current=x.y.z -> {latest, minimum, changelogUrl?, critical: boolean}
```
APIClient: `APIClient:Request(method, path, body?) -> (ok, data|err, statusCode)`; Retry nur bei 429/5xx/Timeout,
Backoff mit Jitter, Respekt `Retry-After`, Rate-Limit lokal (max 400 Requests/Minute gesamt, Roblox-Limit 500),
Circuit-Breaker (5 Fehler → 60 s offen), Response-Validierung (JSON-Objekt). Alles in pcall; ohne Backend läuft das Spiel normal.
SyncManager: Queues (Events, Detections, ModerationActions) mit Batch-Flush alle `SyncIntervalSeconds` bzw. bei Batchgröße,
`game:BindToClose` Flush (max. 20 s). UpdateManager: Versionscheck beim Start + alle 30 min, Ergebnis in `Framework:GetStatus()` und UI.
`Backend:GetStatus()` → `{connected, lastSuccess, lastError, queueSizes, circuitOpen, latencyMs}`.

## 10. Request-Aktionen für die Admin-UI (`Remotes.Request`)

Alle Antworten `{ok=true, data=...}` oder `{ok=false, error="..."}`. Permission in Klammern.
| action | args | Permission | Paket |
|---|---|---|---|
| `GetBootstrap` | – | – (jeder; liefert `{isAdmin, rank, permissions, theme, prefix, version}`) | A |
| `GetOverview` | – | Admin.Panel | A (`{server:{jobId,placeId,uptime,players,maxPlayers,fps?}, moderatorsOnline:{…}, detectionsLastHour, recentActivity:{ActivityItem}}`) |
| `GetPlayers` | – | Admin.Panel | A (Liste Sessions + rank + riskScore) |
| `GetPlayerProfile` | `{userId}` | Admin.Panel | B (Session, Warnungen, Bans, History, Risk, Detections) |
| `GetModeration` | `{kind:"Bans"|"Warnings"|"Mutes"|"History"}` | Moderation.ViewHistory | B |
| `GetDetections` | `{userId?, category?, limit?}` | AntiCheat.ViewDetections | C |
| `GetRiskScores` | – | AntiCheat.ViewDetections | C |
| `GetWhitelist` | – | AntiCheat.ViewDetections | C |
| `SetWhitelist` | `{userId, whitelisted}` | AntiCheat.Manage | C |
| `GetCommands` | – | Admin.Panel | B (nur für Nutzer erlaubte, mit Args/Aliases/Kategorie) |
| `GetCommandHistory` | – | Admin.Panel | B |
| `GetRoles` | – | Admin.Panel | A (`{roles, assignments}`) |
| `GetLogs` | `{kind:"Admin"|"Security"|"System", limit?}` | Logs.View | A |
| `GetSettings` | – | Admin.Panel | A (Framework-Status, AntiCheat-Mode, Backend-Status) |
| `UpdateSetting` | `{path, value}` | Server.Manage (AntiCheat.* braucht AntiCheat.Manage) | A (nur Whitelist erlaubter Pfade, persistiert in `Headcraft_Settings`) |
Moderationsaktionen aus der UI laufen ausschließlich über `Remotes.Command` (gleicher Pfad wie Chat-Commands).
Jedes Paket registriert seine Aktionen in `Start()` via `RemoteService:OnRequest`.

## 10b. Shared Utilities (Paket A liefert, alle nutzen)

`require(ReplicatedStorage.Headcraft.Shared.Utilities.X)`:
- `Signal.new()` → `:Connect(fn) -> {Disconnect}`, `:Once(fn)`, `:Fire(...)`, `:Wait()`, `:DisconnectAll()`
- `Maid.new()` → `:Give(connectionOrInstanceOrFn)`, `:Clean()`
- `RateLimiter.new(limit, windowSeconds)` → `:Check(key) -> boolean` (verbraucht 1), `:Reset(key)`, räumt alte Keys selbst auf
- `Ring.new(capacity)` → `:Push(v)`, `:ToArray(newestFirst?: boolean)`, `:Clear()`, `:Size()`
- `Util.deepCopy(t)`, `Util.deepMerge(base, override)`, `Util.truncate(s, n)`, `Util.formatDuration(seconds) -> "2h 5m"`,
  `Util.parseDuration("10m"|"2h"|"7d"|"1w"|"1d12h"|"90"|"perm") -> (seconds: number?, valid: boolean)` – `perm` → `(nil, true)`, ungültig → `(nil, false)`, `Util.validate(value, schema)`
  (Schema: `{type="string", max=500}` / `{type="number", min, max, integer}` / `{type="table", fields={...}, maxEntries}`) → `(ok, err)`
- `Log.new(maxEntries)` → `:Write(category, level, tag, message, data?)`, `:Info/:Warn/:Error/:Debug(tag, message, data?)`,
  `:Get(category?, limit?) -> {entry}`, `:Clear(category?)`, `.Written : Signal(entry)`
- `Constants`: `Version`, `Events`, `Permissions`, `Severity` (`{Information=0, Low=1, Medium=2, High=3, Critical=4}`),
  `Channels` (Push-Kanalnamen), `RemoteNames`, `DefaultRoles`.

## 11. Logs

`Shared/Utilities/Log` – Ringpuffer (Config `Logging.MaxEntries`), Kategorien `Admin`, `Security`, `System`.
`Framework.Log:Write(category, level, tag, message, data?)`; `Info/Warn/Error/Debug` schreiben in `System`.
`GetLogs` liest daraus.
