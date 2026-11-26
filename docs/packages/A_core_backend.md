# Paket A_core_backend — Dokumentation (Ist-Stand, A4)

A4 hat ausschließlich diese Datei und `docs/BACKEND_API.md` geschrieben. Es wurde
**keine** Code-Datei geändert. Grundlage sind die vollständig gelesenen Dateien unter
`src/ReplicatedStorage/Headcraft/Shared/**`,
`src/ServerScriptService/Headcraft/{Configuration,Core,Backend}/**` sowie
`Bootstrap.server.luau`. Paket B/C-Dateien wurden nicht als Code übernommen; ihre
Registrierungen von `RemoteService:OnRequest` wurden nur zur Abgrenzung gesichtet.

Abweichungen zwischen Code und `CONTRACT.md` §9 stehen in `docs/BACKEND_API.md`
Abschnitt 9. Die wichtigste: `Backend/RequestManager.luau` existiert nicht; die
Paket-A-Request-Aktionen liegen in `Core/AdminRequests.luau`.

## 1. Dateiliste

### Shared (repliziert, von allen Paketen genutzt)

| Datei | Rolle |
|---|---|
| `src/ReplicatedStorage/Headcraft/Shared/Types.luau` | `Severity`, `Detection`, `ModerationRecord`, `CommandResult`, `Suggestion`, `ActivityItem` (nur Typen, `return {}`) |
| `src/ReplicatedStorage/Headcraft/Shared/Constants.luau` | `Version = "1.0.0"`, `Events`, `Permissions`, `Severity` (Zahlen 0–4), `Channels`, `RemoteNames`, `DefaultRoles` |
| `src/ReplicatedStorage/Headcraft/Shared/Configuration.luau` | Nur Unkritisches: `Admin.Prefix`, `Interface.Enabled/Theme/ToggleKey` |
| `.../Shared/Utilities/Signal.luau` | `Signal.new()`, `Connect`, `Once`, `Fire`, `Wait`, `DisconnectAll` |
| `.../Shared/Utilities/Maid.luau` | `Maid.new()`, `Give`, `Clean` (Connection, Instance, Funktion, Destroy/Disconnect) |
| `.../Shared/Utilities/Log.luau` | `Log.new(max)`, `Write`, `Info/Warn/Error/Debug`, `Get`, `Clear`, `.Written` |
| `.../Shared/Utilities/RateLimiter.luau` | `RateLimiter.new(limit, window)`, `Check(key)`, `Reset(key)`, Selbstaufräumen mit 2 % Wahrscheinlichkeit |
| `.../Shared/Utilities/Ring.luau` | `Ring.new(capacity)`, `Push`, `ToArray(newestFirst?)`, `Clear`, `Size` |
| `.../Shared/Utilities/Util.luau` | `deepCopy`, `deepMerge`, `truncate`, `formatDuration`, `parseDuration`, `validate` |

### Server (nie repliziert)

| Datei | Rolle |
|---|---|
| `src/ServerScriptService/Headcraft/Bootstrap.server.luau` | Guard-Attribut `HeadcraftStarted`, `require(Core.Framework):Start()` in `pcall` |
| `.../Configuration/init.luau` | ServerConfig: `ProjectId`, `Credentials`, `Backend`, `AntiCheat`, `Admin`, `Interface`, `Logging` |
| `.../Configuration/Ranks.luau` | Leere Startquellen `UserIds`, `Groups`, `Roles` (Platzhalter für echte Zuordnungen) |
| `.../Core/Framework.luau` | Versions-/Config-/Log-Instanz, Service-Registry, Status, Remote-Config, Debug-Hook, idempotenter Start |
| `.../Core/ModuleLoader.luau` | Service-Scan in `Core/Backend/Commands/Moderation/AntiCheat`, topologische Sortierung, Zyklus-Erkennung, Init/Start |
| `.../Core/AdminRequests.luau` | Request-Aktionen `GetBootstrap`, `GetOverview`, `GetPlayers`, `GetRoles`, `GetLogs`, `GetSettings`, `UpdateSetting`; Activity-Feed |
| `.../Core/PermissionService.luau` | Rollen, Rechte, Grants/Revokes, Gruppenränge, Backend-Merge, `Changed`-Signal |
| `.../Core/PlayerService.luau` | Sitzungen, Join/Leave, Bancheck, Zielauswahl `FindPlayers`, Freeze-Push |
| `.../Core/EventService.luau` | Interner Event-Bus, Activity-Ring, Discord-Weiterleitung |
| `.../Core/DataService.luau` | DataStore-Wrapper mit Cache, Retry, Budgetprüfung und In-Memory-Fallback |
| `.../Core/RemoteService.luau` | Erzeugt die fünf Remotes, validiert/rate-limitet Eingänge, Push-APIs |
| `.../Backend/APIClient.luau` | HTTP, Header, JSON, Retry, `Retry-After`, Circuit-Breaker, 400 req/min |
| `.../Backend/Authentication.luau` | Secret, Handshake, Session-Token, Erneuerung vor Ablauf |
| `.../Backend/SyncManager.luau` | Queues, Batches, Heartbeat, Remote-Kommandos, Config-Abzug, `GetStatus`, `BindToClose` |
| `.../Backend/UpdateManager.luau` | Versionscheck bei Start und alle 1800 s |

`Backend/RequestManager.luau` ist im Vertrag gelistet, aber nicht vorhanden. Die
dort erwarteten Aktionen leisten `Core/AdminRequests.luau` (Paket A) sowie
`Commands/CommandRegistry.luau`, `Moderation/HistoryService.luau` und
`AntiCheat/DetectionManager.luau` (Pakete B/C).

### Dokumentation

| Datei | Rolle |
|---|---|
| `docs/BACKEND_API.md` | Exakte Ist-Spezifikation aller HTTP-Routen inkl. Abweichungen von §9 |
| `docs/packages/A_core_backend.md` | Diese Datei |

## 2. Öffentliche APIs

Alle Module unter `Core/` und `Backend/` (außer `Framework`, `ModuleLoader` und
`Bootstrap`) sind Services mit `Name`, `Dependencies`, `Init(framework)`, `Start()`,
`Destroy()`. Sie laden ohne Spieler und ohne Backend.

### Framework

```lua
Framework.Version : string            -- Constants.Version = "1.0.0"
Framework.Started : boolean
Framework.Config : table              -- deepMerge(ClientConfig, ServerConfig)
Framework.Log : Log
Framework:GetService(name): any        -- error bei unbekanntem Namen
Framework:TryGetService(name): any?
Framework:RegisterService(name, service, group?)
Framework:SetServiceStatus(name, "Ok"|"Failed"|"Disabled")
Framework:GetStatus(): { [string]: any }
Framework:ApplyRemoteConfig(partial): boolean
Framework:Start()                      -- idempotent
Framework:Destroy()
```

`GetStatus()` listet alle Service-Stati und merge die `GetStatus()`-Ergebnisse der
Services der Gruppe `Backend` in `result.Backend`. `_createDebugHook()` legt in
`ServerScriptService.Headcraft` eine `BindableFunction` `HeadcraftDebug` an:
`status`, `logs` und `service` (letztere nur in Studio).

### ModuleLoader

```lua
ModuleLoader:Load(framework): {string}   -- Reihenfolge der gestarteten Services
ModuleLoader:GetOrder(): {string}
```

Scan-Ordnung: `Core`, `Backend`, `Commands`, `Moderation`, `AntiCheat`; fehlende
Ordner werden übersprungen. `Framework` und `ModuleLoader` selbst werden ausgelassen.
Ein Modul gilt als Service, wenn es `Name === Dateiname` und eine `Init`-Funktion hat.
Deaktivierung über `service.Disabled == true`, `Config.Services[name] == false` oder
`AntiCheat.Enabled == false`. Abhängigkeiten werden alphabetisch sortiert, Zyklen
erkannt und die beteiligten Services auf `Failed` gesetzt. `Init` läuft in Reihenfolge,
`Start` in `task.spawn`; Fehler werden geloggt, andere Services laufen weiter.
`Load` ist idempotent.

### AdminRequests

```lua
AdminRequests:Init(framework)
AdminRequests:Start()
AdminRequests:Destroy()
```

Registrierte Aktionen und Antwortfelder siehe Abschnitt 8 von
`docs/BACKEND_API.md`. Der Activity-Ring (Kapazität 200) hört
`PlayerJoined`, `PlayerLeft`, `ModerationAction`, `Detection`, `CommandExecuted`
und pusht jeden Eintrag auf Kanal `Activity` an alle Spieler mit `Admin.Panel`.
`UpdateSetting` erlaubt nur die in `docs/BACKEND_API.md` Abschnitt 8 gelisteten
Pfade, speichert alle Overrides unter einem einzigen DataStore-Key
`Headcraft_Settings` / `Overrides` und feuert `ConfigChanged`.

### PermissionService

```lua
PermissionService:Has(playerOrUserId, permission): boolean
PermissionService:GetRank(playerOrUserId): Role
PermissionService:GetPermissions(playerOrUserId): {string}
PermissionService:CanTarget(executorId, targetId): boolean
PermissionService:SetRank(executorId, targetId, rankName): (boolean, string?)
PermissionService:RemoveRank(executorId, targetId): (boolean, string?)
PermissionService:Grant(executorId, targetId, permission): (boolean, string?)
PermissionService:Revoke(executorId, targetId, permission): (boolean, string?)
PermissionService:GetRoles(): {Role}
PermissionService:CreateRole(executorId, role): (boolean, string?)
PermissionService:DeleteRole(executorId, name): (boolean, string?)
PermissionService:GetAssignments(): {any}
PermissionService:ApplyBackendSync(payload): (boolean, string?)
PermissionService.SyncFromBackend = PermissionService.ApplyBackendSync
PermissionService.Changed : Signal   -- Fire(userId)
```

`Role = {Name, Priority, Inherits, Permissions, Color}`. Quellen der
Rangzuweisung in Priorität: Backend-Sync > `Headcraft_Ranks`/`Assignments` >
`Configuration/Ranks.luau` (`UserIds`, `Groups`) > `Player`. Rollen selbst kommen
aus `Constants.DefaultRoles`, `Configuration/Ranks.luau`/`Roles` und dem Store-Key
`Headcraft_Ranks`/`CustomRoles` (sowie dem Backend-Sync). Der Platzbesitzer ist
immer `Owner` (Gruppe: `GetRankInGroup(CreatorId) >= 255`). Wildcards `*` und
`Player.*` werden expandiert; Reihenfolge `Revoke > Grant > Rolle`. `Changed` pusht
zusätzlich `PermissionsChanged {permissions, rank}` an den betroffenen Spieler.
`GetRankInGroup` läuft in `pcall`; Gruppen-/Owner-Cache 60 s, User-State-Cache 30 s.

### PlayerService

```lua
PlayerService:GetSession(userId): Session?    -- {userId,name,displayName,joinedAt,accountAge,ping,frozen,muted}
PlayerService:GetSessions(): {Session}
PlayerService:SetFrozen(userId, frozen): boolean
PlayerService:IsFrozen(userId): boolean
PlayerService:FindPlayers(query, executor): {Player}
PlayerService:Destroy()
```

`FindPlayers` versteht `me`, `all`, `others`, `random`, `admins`, `nonadmins`,
`@Display`-Präfix, Namenspräfix, kommagetrennte Liste und numerische UserId. Beim
Join wird `BanService:CheckBan` via `TryGetService` geprüft und bei Treffer gekickt.

### EventService

```lua
EventService:Fire(eventName, payload): boolean
EventService:Connect(eventName, fn): {Disconnect}
EventService:GetActivity(limit?): {ActivityItem}
EventService:GetRecentActivity(limit?): {ActivityItem}
EventService:Destroy()
```

Feste Namen aus `Constants.Events`. `SecurityAlert` wird zusätzlich in die
Log-Kategorie `Security` geschrieben. `PlayerJoined`, `PlayerLeft`,
`ModerationAction`, `Detection`, `CommandExecuted` erzeugen einen `ActivityItem`
und einen Push auf `Activity`. Dieselbe Menge plus `ServerEvent` und
`SecurityAlert` geht an `SyncManager:QueueEvent`; `Detection` nur ab
`Severity >= Medium`. Maximal 128 Zuhörer pro Event, Ringpuffer 200.

### DataService

```lua
DataService:Get(storeName, key): (boolean, any)
DataService:Set(storeName, key, value): boolean
DataService:Update(storeName, key, fn): (boolean, any)
DataService:Remove(storeName, key): boolean
DataService:IsMemoryMode(): boolean
DataService:GetCacheSize(): number
DataService:ClearCache(storeName?)
DataService:Destroy()
```

Drei Versuche mit exponentiellem Backoff plus Jitter (maximal 2 s), Budgetprüfung
über `GetRequestBudgetForRequestType`, Tiefe ≤ 8, ≤ 5000 Tabelleneinträge, Strings
≤ 1.000.000 Zeichen, Name/Key ≤ 64 Zeichen. Bei DataStore-Fehlern wird global auf
In-Memory umgeschaltet; das Spiel bleibt lauffähig.

### RemoteService

```lua
RemoteService:OnRequest(action, permission?, handler): boolean
RemoteService:OnCommand(handler): boolean
RemoteService:OnAutocomplete(handler): boolean
RemoteService:OnClientReport(handler): boolean
RemoteService:Push(player, channel, payload)
RemoteService:PushToPermission(permission, channel, payload)
RemoteService:PushAll(channel, payload)
RemoteService:Destroy()
```

Remotes in `ReplicatedStorage.Headcraft.Remotes`: `Command`, `Request`,
`Autocomplete` (RemoteFunction), `Push`, `ClientReport` (RemoteEvent).
Eingabegrenzen: Strings ≤ 500, ≤ 50 Einträge, Tiefe ≤ 3. Rate-Limits pro Spieler:
`Command` 10/10 s, `Request` 30/10 s, `Autocomplete` 20/5 s,
`ClientReport` 20/10 s. Verstöße erzeugen `SecurityAlert` und
`DetectionManager:Report(userId, "Remote", "Low", 0.3, …)` via `TryGetService`.
Push-Payloads: Strings ≤ 4000, ≤ 200 Einträge, Tiefe ≤ 6, ≤ 60.000 JSON-Bytes;
Kanäle aus `Constants.Channels`.

### APIClient

```lua
APIClient:Request(method, path, body?, options?): (boolean, data|error, statusCode)
APIClient:GetDiagnostics(): table     -- circuitOpen, consecutiveFailures, lastSuccess, lastError, latencyMs, totalRequests
APIClient:IsCircuitOpen(): boolean
APIClient:GetLastLatencyMs(): number
APIClient:GetLastSuccess(): number
APIClient:Destroy()
```

Nur `GET`/`POST`; Header und Retry-Regeln in `docs/BACKEND_API.md` Abschnitte 1, 4
und 5. `options`: `noAuth`, `authOverride`, `_retriedAuth`, `timeoutOverride`.

### Authentication

```lua
Authentication:GetAuthorization(): any?       -- Bearer Session-Token
Authentication:GetSecretAuthorization(): any? -- Bearer API-Key (Secret-Objekt) oder Studio-Fallback
Authentication:IsConnected(): boolean
Authentication:GetState(): string
Authentication:GetServerId(): string
Authentication:GetAuthStatus(): table
Authentication:InvalidateToken(reason?)
Authentication:Handshake(): boolean
Authentication:EnsureValid(): boolean
Authentication:Destroy()
```

Zustände: `Idle`, `Ready`, `StudioFallback`, `HttpDisabled`, `NoCredentials`,
`Handshaking`, `Connected`, `Reconnecting`, `Failed`, `Destroyed`.

### SyncManager

```lua
SyncManager:QueueEvent(name, payload): boolean
SyncManager:QueueDetection(detection): boolean
SyncManager:QueueModeration(record): boolean
SyncManager:Flush(force?): boolean
SyncManager:FetchConfig(): boolean
SyncManager:GetModeration(userId): (boolean, data|error, status)
SyncManager:GetPermissions(): (boolean, data|error, status)
SyncManager:Heartbeat(): boolean
SyncManager:GetStatus(): table
SyncManager:Destroy()
```

`GetStatus()` liefert `connected`, `lastSuccess`, `lastError`, `queueSizes`,
`dropped`, `circuitOpen`, `latencyMs`, `state`, `serverId`, `update`.

### UpdateManager

```lua
UpdateManager:CheckVersion(): boolean
UpdateManager:GetVersionInfo(): table
UpdateManager:Destroy()
```

`GetVersionInfo()` = `{current, latest, minimum, changelogUrl, critical, outdated,
updateRequired, lastChecked, lastError}`. Bei Updatezwang: Status `Failed`, kein
Serverstopp.

### Shared-Hilfsmodule

- `Signal`: `Connect` liefert `{Disconnect}`; `Fire` startet Listener via `task.spawn`.
- `Maid`: `Give` nimmt Connections, Instances, Funktionen oder Objekte mit
  `Destroy`/`Disconnect`; `Clean` räumt in der Reihenfolge der Übergabe auf.
- `RateLimiter`: gleitendes Fenster pro Key; `Check` verbraucht genau 1.
- `Ring`: `ToArray(true)` (Standard) liefert neueste zuerst, `false` die Umkehrung.
- `Util`: `parseDuration("perm"|"permanent")` → `(nil, true)`, ungültig →
  `(nil, false)`; `validate` kennt `string`, `number`, `boolean`, `table`.
- `Log`: nur die Kategorien `Admin`, `Security`, `System`; `Written` ist ein Signal.

### Konfiguration

`Shared/Configuration.luau`: `{Admin={Prefix=";"}, Interface={Enabled=true,
Theme="Dark", ToggleKey="F2"}}`.

`Configuration/init.luau`: `ProjectId="YOUR_PROJECT_ID"`,
`Credentials={SecretName="headcraft_api_key", FallbackApiKey=nil}`,
`Backend={Enabled=true, BaseURL="https://api.headcraft.cloud/roblox", Version="v1",
TimeoutSeconds=10, MaxRetries=3, SyncIntervalSeconds=60, HeartbeatSeconds=120,
DetectionBatchSize=25, MaxQueue=500}`, `AntiCheat` (Monitor, `AutomaticActions=false`,
Thresholds/Actions/Modules), `Admin`, `Interface`, `Logging.Level="Info"`,
`Logging.MaxEntries=1000`.

`Constants.DefaultRoles`: `Player(0)`, `TrialModerator(40)`, `Moderator(50)`,
`Developer(60)`, `Admin(70)`, `HeadAdmin(80)`, `CoOwner(90)`, `Owner(100)`. Die
Kette `TrialModerator < Moderator < Admin < HeadAdmin < CoOwner < Owner` vererbt;
`Developer` erbt separat von `Player` und besitzt `Admin.Panel`, `Logs.View`,
`AntiCheat.ViewDetections`, `Server.Announce`.

## 3. Annahmen

- Rojo-Sync stellt `ReplicatedStorage.Headcraft.Shared` und
  `ServerScriptService.Headcraft.Configuration` bereit; sonst `error(...)` beim require.
- Andere Services sind optional und werden nur über
  `framework:GetService` / `framework:TryGetService` angesprochen. Fehlende Pakete
  B/C lassen Paket A allein laden.
- `HttpService:GetSecret` liefert ein Objekt mit `AddPrefix("Bearer ")`; der Wert
  wird als Header-Wert übergeben und nie geloggt oder repliziert.
- `HttpService.HttpEnabled == false` oder fehlende Credentials deaktivieren das
  Backend; das Spiel läuft ohne es weiter.
- DataStore ist verfügbar oder der Zugriff ist untersagt; in beiden Fällen liefert
  `DataService` gültige Werte (Fallback In-Memory).
- `game:Shutdown()` ist auf dem Server vorhanden und wird nur für das
  Heartbeat-Kommando `shutdown` in `pcall` aufgerufen.
- Die Backend-Routen entsprechen `docs/BACKEND_API.md`. Das Backend akzeptiert
  `Bearer <apiKey>` nur beim Handshake und `Bearer <sessionToken>` danach.
- Keine Secrets in `ReplicatedStorage`/`StarterPlayer`; kein `loadstring`, kein
  `require(assetId)`.

## 4. Bekannte Grenzen (ehrlich)

- `Backend/RequestManager.luau` fehlt. A4 hat die Lücke dokumentiert, nicht gefüllt.
- Die Aktivitäts-Pushes doppeln sich: `EventService` und `AdminRequests` erzeugen
  für denselben Event jeweils einen `Activity`-Eintrag und pushsen ihn an
  `Admin.Panel`. Die Ringpuffer sind unabhängig (jeweils 200).
- `ConfigChanged` kommt aus zwei unabhängigen Quellen: `Framework:_notifyConfigChanged`
  bei `ApplyRemoteConfig` (Backend-Config) und `AdminRequests:_updateSetting` bei
  UI-Änderungen. Es gibt keine Zusammenführung oder Deduplizierung.
- `DataService`-Fallback ist global für alle Stores; sobald ein Store einen
  API-Fehler liefert, laufen alle weiteren Stores nur noch im Speicher. Der Cache
  hat keine TTL und keine Verdrängung; `ClearCache` muss manuell gerufen werden.
- Gruppenränge werden nur für **online** Spieler aufgelöst (`GetRankInGroup` über
  das `Player`-Objekt). Caches: Gruppen/Owner 60 s, User-State 30 s.
- `CanTarget` erlaubt sich selbst und alle Ziele für Rang ≥ 100. Rangvergabe,
  Grant/Revoke und Rollen-Erstellung/-Lösche verlangen strikt geringere Priorität
  des Ziels bzw. der neuen Rolle als die des Ausführenden.
- Backend-Zuweisungen überschreiben DataStore und Konfiguration; `SetRank` und
  `RemoveRank` weigern sich bei backendverwalteten Rängen.
- `ReloadFromBackend` existiert nicht; `reloadPermissions` nutzt
  `GET /permissions` + `ApplyBackendSync`. Ohne `ApplyBackendSync` wäre der Status
  `unsupported`.
- `GET /config` wird nur einmal nach dem ersten Handshake ausgeführt. Spätere
  Backend-Änderungen erreichen den Server nicht ohne Neustart.
- HTTP-Timeouts werden durch einen Wettlauf von `RequestAsync` und `task.delay`
  realisiert; der verspätete Thread wird nicht abgebrochen. Ein leerer Body
  zählt als `{}`, ein JSON-Array wird ebenfalls als Objekt akzeptiert.
- Circuit-Breaker, Ratenlimit und Queues sind pro Serverinstanz und werden nicht
  zwischen Servern geteilt.
- `Flush` hat 12 s (bzw. 18 s bei `BindToClose`) Zeitbudget. Bei langsamem
  Backend können Einträge verloren gehen; Verluste zählt `GetStatus().dropped`.
- `UpdateManager` prüft alle 1800 s (fest verdrahtet, nicht konfigurierbar) und
  beendet keinen Server automatisch.
- `Signal:Fire` startet Listener asynchron; die Reihenfolge der Listener ist nicht
  garantiert. `RateLimiter` räumt alte Keys nur mit 2 % Wahrscheinlichkeit pro
  `Check` auf.
- `Log` erlaubt nur die Kategorien `Admin`, `Security`, `System`; andere fallen
  auf `System` zurück.
- Keine Code-Datei wurde von A4 verändert. `luau-analyze` und `selene` sind in
  dieser Umgebung nicht installiert; die Prüfung erfolgte durch vollständiges
  Lesen und Abgleichen der oben genannten Dateien (insbesondere Signaturen,
  Tabellenschlüssel und Pfadnamen). A4-Dateien sind reine Markdown-Dokumente.
