# Headcraft Backend-API — Ist-Stand des Roblox-Clients (A4)

Diese Datei beschreibt exakt, welche HTTP-Routen, Header, Felder, Statuscodes und
Retry-Regeln der **vorhandene Roblox-Code** tatsächlich verwendet. Sie ist damit die
Vorlage für das Backend-Team. Abweichungen vom verbindlichen `docs/CONTRACT.md` §9
stehen in Abschnitt 9; dort ist auch kenntlich gemacht, wo der Code weiter geht als
der Vertrag.

Quellen dieser Beschreibung (vollständig gelesen):

- `src/ServerScriptService/Headcraft/Backend/APIClient.luau`
- `src/ServerScriptService/Headcraft/Backend/Authentication.luau`
- `src/ServerScriptService/Headcraft/Backend/SyncManager.luau`
- `src/ServerScriptService/Headcraft/Backend/UpdateManager.luau`
- `src/ServerScriptService/Headcraft/Core/Framework.luau`, `AdminRequests.luau` und die übrigen Core-Services
- `src/ReplicatedStorage/Headcraft/Shared/**`

Es gibt **keine** `Backend/RequestManager.luau`. Die Admin-Request-Aktionen liegen in
`Core/AdminRequests.luau` und sind keine HTTP-Routen (siehe Abschnitt 8).

Basis: `{Backend.BaseURL}/{Backend.Version}` = `https://api.headcraft.cloud/roblox/v1`.
Alle Pfade unten sind relativ dazu. Timestamps sind, wenn nicht anders vermerkt,
`os.time()` in Sekunden. IDs sind `HttpService:GenerateGUID(false)`.

## 1. Transport und gemeinsame Header

`APIClient:Request(method, path, body?, options?)` erlaubt nur `GET` und `POST`
(Groß-/Kleinschreibung egal, wird in Großbuchstaben normalisiert). `path` muss ein
1–256 Zeichen langer String ohne Steuerzeichen und ohne `..` sein; ein führender
Schrägstrich wird ergänzt. `body` ist eine Tabelle und wird mit `HttpService:JSONEncode`
serialisiert; `nil` bedeutet kein Body.

| Header | Wert im Code | Bedingung |
|---|---|---|
| `Content-Type` | `application/json` | immer |
| `X-Headcraft-Project` | `Config.ProjectId`, sonst `YOUR_PROJECT_ID` | immer |
| `X-Headcraft-Version` | `Framework.Version` = `1.0.0` | immer |
| `Authorization` | `Bearer <sessionToken>` | alle authentifizierten Routen |
| `Authorization` | `Bearer <apiKey>` (Secret-Objekt mit `AddPrefix("Bearer ")`) | nur Handshake via `authOverride` |

`options` im Code: `noAuth` (kein Authorization-Header), `authOverride` (wert statt
Session-Token), `_retriedAuth` (401-Erneuerung unterbinden), `timeoutOverride`
(Sekunden, auf 1–30 begrenzt; sonst `Backend.TimeoutSeconds` = 10).

Der Request läuft in `HttpService:RequestAsync` mit `Url`, `Method`, `Headers`, `Body`.
Ein `task.delay(timeout, …)` liefert dem Aufrufer spätestens nach `timeout` Sekunden ein
Ergebnis; ein verspäteter HTTP-Thread verwirft sein Ergebnis (kein aktiver Abbruch).

Erfolg bedeutet: `response.Success == true`, `StatusCode` in `[200, 300)`, JSON-Dekodieren
des Bodys ergibt eine Tabelle. Ein leerer Body wird als `{}` akzeptiert. Andere
Antworten sind Fehler; der Fehlertext wird auf 200 Zeichen gekürzt.

## 2. Auth-Fluss (exakt wie implementiert)

1. `Authentication:Init` liest `Config.Credentials`.
2. `resolveSecret()` prüft zuerst `HttpService.HttpEnabled`. Ist es `false`, wird der
   Zustand `HttpDisabled` gesetzt und nichts gesendet.
3. `HttpService:GetSecret(Credentials.SecretName)` (Standard `headcraft_api_key`) in
   `pcall`, danach `secret:AddPrefix("Bearer ")` in `pcall`. Das Ergebnis ist der
   `Authorization`-Wert für den Handshake. Geloggt wird nie der Secret-Wert.
4. Nur in Studio und nur bei nicht leerem `Credentials.FallbackApiKey` wird
   `"Bearer " .. FallbackApiKey` verwendet (Zustand `StudioFallback`). Sonst
   `NoCredentials` → `Authentication` und `APIClient` werden als `Disabled` markiert.
5. `Authentication:Start()` ruft in einer Schleife `EnsureValid()`. Der Handshake
   (`POST /auth/handshake`) läuft mit `noAuth = true`, `authOverride = apiKey`,
   `_retriedAuth = true`.
6. Antwort: `token` (nicht leerer String), `expiresIn` (Zahl > 0), `serverId` (String,
   sonst `""`). Alles andere wird ignoriert. Bei fehlendem/ungültigem `token` oder
   `expiresIn <= 0` gilt die Antwort als `Ungültige Handshake-Antwort`.
7. `lifetime = max(30, expiresIn)`; `tokenExpiresAt = os.clock() + lifetime`;
   `renewAt = tokenExpiresAt - clamp(lifetime * 0.2, 5, 60)`. `EnsureValid()` gilt bis
   `renewAt` als gültig, danach wird ein neuer Handshake gemacht. `GetAuthorization()`
   liefert `"Bearer " .. token` nur solange `connected` und `os.clock() < tokenExpiresAt`.
8. Bei einer `401`-Antwort auf eine Session-Route ruft `APIClient`
   `Authentication:InvalidateToken(...)`, dann `EnsureValid()`, setzt den neuen Header
   und wiederholt die Anfrage **einmal**. Der repetitionszähler wird dafür nicht
   erhöht. Der Handshake selbst ist über `_retriedAuth = true` ausgenommen.
9. Fehlgeschlagene Handshakes werden mit `min(60, 2^min(failures, 6))` Sekunden
   wiederholt; die Startschleife wartet dazwischen 1–10 Sekunden.

`GET /version` ist die einzige Route mit `noAuth = true` ohne `authOverride`.

## 3. Routen im Detail

### 3.1 `POST /auth/handshake`

```json
{
  "placeId": 123456789,
  "universeId": 987654321,
  "jobId": "deadbeef-0000-4000-8000-000000000001",
  "privateServer": false,
  "version": "1.0.0"
}
```

`privateServer` ist `game.PrivateServerId ~= nil and game.PrivateServerId ~= ""`.
Antwort siehe Abschnitt 2. Wird beim Start und bei Token-Ablauf/`401` aufgerufen.

### 3.2 `GET /config`

Kein Body, keine Query. Die Antwort geht unverändert an
`Framework:ApplyRemoteConfig(data)` und wird dort gegen eine Positivliste geprüft.
Gelesen werden **nur** die Schlüssel `antiCheat`, `admin`, `interface`:

```json
{
  "antiCheat": {
    "Enabled": true,
    "DetectionMode": "Monitor",
    "AutomaticActions": false,
    "RiskDecayPerMinute": 2,
    "Thresholds": { "Log": 0, "NotifyAdmin": 10, "Warn": 20, "Kick": 40, "TempBan": 70, "Ban": 100 },
    "Actions": {
      "Log": { "Enabled": true },
      "NotifyAdmin": { "Enabled": true, "CooldownSeconds": 15 },
      "Warn": { "Enabled": true, "CooldownSeconds": 60 },
      "Kick": { "Enabled": true, "CooldownSeconds": 120 },
      "TempBan": { "Enabled": true, "CooldownSeconds": 300, "DurationSeconds": 86400 },
      "Ban": { "Enabled": true, "CooldownSeconds": 600 }
    },
    "Modules": { "Speed": { "Enabled": true }, "Fly": { "Enabled": true } }
  },
  "admin": { "Enabled": true, "Prefix": ";" },
  "interface": { "Enabled": true, "Theme": "Dark" }
}
```

Gültige Bereiche im Roblox-Code: `DetectionMode` = `Monitor`|`Enforce`;
`RiskDecayPerMinute` 0–100; `Thresholds.*` 0–100000 mit Schlüsseln `Log`,
`NotifyAdmin`, `Warn`, `Kick`, `TempBan`, `Ban`; `Actions.*` nur dieselben sechs
Schlüssel mit `CooldownSeconds` 5–3600, `DurationSeconds` 60–2592000, `Enabled`;
`Modules.*` nur `Speed`, `Fly`, `Noclip`, `Teleport`, `Jump`, `Humanoid`, `Physics`,
`Remote`, `Tool`, `Character`, `Pattern`, `Instance` mit `Enabled`; `admin.Prefix`
1–8 Zeichen; `interface.Theme` 1–32 Zeichen. Unbekannte Schlüssel werden ignoriert.

Wichtig: `ApplyRemoteConfig` gibt `false` zurück, wenn **kein** erlaubtes Feld
übernommen wurde. `SyncManager:FetchConfig()` wertet das als Fehler
(`Konfiguration konnte nicht übernommen werden`). `{}` ist also gerade **kein**
erfolgreicher „keine Änderung“-Fall. Der Abruf erfolgt einmalig direkt nach dem
ersten erfolgreichen Handshake, nicht periodisch.

### 3.3 `POST /servers/heartbeat`

```json
{
  "serverId": "srv-01J9X",
  "players": 12,
  "uptime": 1834.2,
  "fps": 59.8,
  "memoryMb": 231.4
}
```

`serverId` stammt aus dem Handshake (leer wenn dort keiner kam), `players` =
`#Players:GetPlayers()`, `uptime` = `os.clock() - startedAt` (Sekunden, seit
`SyncManager:Init`), `fps` = einmal pro Sekunde aus `RunService.Heartbeat` gemessen,
`memoryMb` = `collectgarbage("count") / 1024` auf eine Nachkommastelle (Lua-Heap,
nicht der echte Prozessspeicher).

```json
{ "commands": [ { "id": "cmd-1", "type": "announce", "data": { "message": "Wartung", "from": "Headcraft" } } ] }
```

`commands` ist optional und muss eine Liste sein, sonst passiert nichts. `id` ist
optional (sonst wird eine GUID erzeugt), `type` muss ein String sein, `data` muss eine
Tabelle sein (sonst `{}`). Ausführung:

| `type` | gelesene `data`-Felder | Aufruf im Roblox-Server |
|---|---|---|
| `announce` | `message` (String, Standard `""`), `from` (String, Standard `"Backend"`) | `RemoteService:PushAll(Announcement, {message=…, from=…})`; Status `applied` nur bei nicht leerem `message`, sonst `error` |
| `kick` | `userId` (Zahl), `reason` (String, Standard `"Backend"`) | `KickService:Kick(0, userId, reason, "Backend")` |
| `ban` | `userId` (Zahl), `reason`, `durationSeconds` (Zahl, optional) | `BanService:Ban(0, userId, reason, duration, "Backend")`; ohne `durationSeconds` wird `nil` übergeben |
| `unban` | `userId` (Zahl), `reason` | `BanService:Unban(0, userId, reason, "Backend")` |
| `reloadPermissions` | – | `PermissionService:ReloadFromBackend()` falls vorhanden (im aktuellen Core nicht vorhanden), sonst `GET /permissions` → `ApplyBackendSync(data)`; ohne `ApplyBackendSync` Status `unsupported` |
| `shutdown` | – | `game:Shutdown()` in `pcall` |
| unbekannt | – | Status `unknown` |

Fehlt beim `announce` der `RemoteService` oder ist `userId` bei Kick/Ban/Unban keine
Zahl, bleibt der Status `ignored`. Der Status wird nur lokal in `lastCommandStatus`
(höchstens 100 Einträge, bereinigt Einträge älter als 3600 s) gespeichert und als
`BackendCommand`-Event über `POST /events` hinausgeschickt. Es gibt **keine**
eigene Status-Antwort an das Backend.

Der Heartbeat läuft einmalig nach dem Start (nur wenn der Token bereit ist) und dann
alle `Backend.HeartbeatSeconds` (Standard 120 s).

### 3.4 `POST /players/join`

Ein JSON-Objekt pro HTTP-Request, **kein** Array:

```json
{ "userId": 123456789, "name": "ExamplePlayer", "displayName": "Example", "accountAge": 1420 }
```

`displayName` wird vom `Player`-Objekt übernommen, wenn der Spieler noch online ist,
sonst aus `payload.name`; `accountAge` entsprechend `player.AccountAge` oder `0`.
Auslöser: `EventService:Fire("PlayerJoined", {userId, name})`. Die Response wird
geparst, aber **nicht ausgewertet** — `banned` und `rank` aus CONTRACT §9 haben im
Roblox-Code keine Wirkung.

### 3.5 `POST /players/leave`

Ebenfalls ein Objekt pro Request:

```json
{ "userId": 123456789, "sessionSeconds": 934 }
```

`sessionSeconds = max(0, os.time() - joinedAt)` (ganze Sekunden). Auslöser:
`EventService:Fire("PlayerLeft", {userId, name, sessionSeconds})`. Die Response wird
nicht ausgewertet.

### 3.6 `GET /moderation/{userId}`

`userId` wird mit `math.floor` abgeschnitten und als String an den Pfad gehängt.
Beispiel: `GET /moderation/123456789`. Der Code reicht die Antwort unverändert an
den Aufrufer von `SyncManager:GetModeration(userId)` weiter und prüft **keine**
Felder. Erwartet wird laut Vertrag:

```json
{ "ban": null, "warnings": [ { "Id": "…", "Type": "Warn", "UserId": 123456789, "ModeratorId": 42, "Reason": "…", "Timestamp": 1730000000, "ExpiresAt": null, "Source": "Command" } ] }
```

### 3.7 `POST /moderation/actions`

```json
{ "records": [ { "Id": "…", "Type": "Ban", "UserId": 123456789, "ModeratorId": 42, "Reason": "Exploit", "Timestamp": 1730000000, "ExpiresAt": null, "Source": "Command" } ] }
```

`records` ist eine Liste von höchstens `Backend.DetectionBatchSize` Einträgen
(Standard 25). Der Roblox-Code normalisiert vor dem Senden: `Id` wird bei Bedarf
erzeugt, `Type` muss in `Ban|TempBan|Unban|Warn|Kick|Mute|Unmute` liegen,
`ModeratorId` = Zahl oder `0`, `Reason` = String oder `""`, `Timestamp` = Zahl oder
`os.time()`, `ExpiresAt` = Zahl oder `nil`, `Source` in
`Command|AntiCheat|Backend|UI` (sonst `"Command"`). Auslöser: Event `ModerationAction`
mit `payload.action`. Die Response wird nicht ausgewertet.

### 3.8 `POST /detections`

```json
{ "detections": [ { "Id": "…", "UserId": 123456789, "Category": "Speed", "Severity": "High", "Confidence": 0.92, "RiskScore": 18.4, "Timestamp": 4212.75, "Metadata": { "SpeedStudsPerSecond": 91.2 } } ] }
```

`detections` ist eine Liste von höchstens 25 Einträgen. Normalisierung im Code:
`UserId` muss Zahl sein, `Id` bei Bedarf GUID, `Category` Standard `"Unknown"`,
`Severity` in `Information|Low|Medium|High|Critical` (sonst `"Information"`),
`Confidence` 0–1, `RiskScore` 0–100000, `Timestamp` = Zahl oder
`workspace:GetServerTimeNow()` (**relativ**, kein Unix-Timestamp), `Metadata` =
Tabelle oder `{}`. Einspeisung erfolgt ausschließlich über
`SyncManager:QueueDetection(detection)`, nicht automatisch für jedes
`Detection`-Event. Die Response wird nicht ausgewertet.

### 3.9 `GET /permissions`

Kein Body. Die Response geht unverändert an `PermissionService:ApplyBackendSync(data)`:

```json
{
  "roles": [
    { "Name": "Moderator", "Priority": 50, "Inherits": ["TrialModerator"], "Permissions": ["Player.Kick", "Admin.Panel"], "Color": "#34D399" }
  ],
  "assignments": [
    { "userId": 123456789, "rank": "Moderator", "grants": ["Logs.View"], "revokes": ["Player.Ban"] }
  ]
}
```

`Inherits`, `grants` und `revokes` müssen **Arrays** sein (der Code nutzt `ipairs`).
`Name`: 1–32 Zeichen, Muster `^[%a][%w_]*$`. `Priority`: ganze Zahl 0–100 (bei
Backend-Rollen sind die reservierten 0/100 erlaubt). `Permissions`: Strings der Form
`Berechtigung.Unterbereich` oder `*`. `Color`: `#RRGGBB`, sonst `#9CA3AF`.
`assignments[].userId` muss eine positive ganze Zahl sein (Zahl oder numerischer
String). Rangnamen müssen existieren, sonst wird `rank` verworfen.

Der Aufruf erfolgt **nicht** beim Start, sondern nur über das Heartbeat-Kommando
`reloadPermissions` (als Fallback, weil `ReloadFromBackend` im Core fehlt). Ein
`ReloadFromBackend` wäre bevorzugt; `ApplyBackendSync` ist der tatsächlich genutzte
Pfad. Backend-Ränge haben Vorrang vor DataStore und `Configuration/Ranks.luau`;
Revokes > Grants > Rollenrechte.

### 3.10 `POST /events`

```json
{ "events": [ { "name": "PlayerJoined", "payload": { "userId": 123456789, "name": "ExamplePlayer" }, "timestamp": 1730000000 } ] }
```

`events` ist eine Liste von höchstens 25 Einträgen. `name` muss 1–64 Zeichen lang
sein, `payload` eine Tabelle (Tiefe ≤ 3, ≤ 200 Werte, Strings ≤ 1000 Zeichen),
`timestamp` = `os.time()`. Tatsächlich gesendete Namen:

| Name | Payload | Quelle |
|---|---|---|
| `PlayerJoined` | `{userId, name}` | `EventService`, auch → `/players/join` |
| `PlayerLeft` | `{userId, name, sessionSeconds}` | `EventService`, auch → `/players/leave` |
| `Detection` | `{detection}` | `EventService`, nur bei `Severity >= Medium` (Zahl-Wert ≥ 2) |
| `ModerationAction` | `{action}` | `EventService`, auch → `/moderation/actions` |
| `CommandExecuted` | `{userId, commandName, rawText, success, message}` | `EventService` |
| `ServerEvent` | `{kind, message, data?}` | `EventService` |
| `SecurityAlert` | `{userId?, kind, message, data?}` | `EventService` |
| `BackendCommand` | `{id, type, status}` | `SyncManager` selbst, Rückmeldung zu Heartbeat-Kommandos |

`RankChanged` und `ConfigChanged` werden **nicht** an `/events` weitergeleitet.
Niedrigschwellige Erkennungen (`Information`, `Low`) erscheinen hier nicht, sondern
gegebenenfalls in `/detections`. Die Response wird nicht ausgewertet. Im Roblox-Code
gibt es keine Webhooks und keine Discord-Tokens; die Weiterleitung passiert im Backend.

### 3.11 `GET /version?current=1.0.0`

`current` ist `HttpService:UrlEncode(Framework.Version)`. Die Route wird **ohne**
Authorization aufgerufen. Antwort:

```json
{ "latest": "1.2.0", "minimum": "1.1.0", "changelogUrl": "https://example.invalid/changelog", "critical": true }
```

`latest`, `minimum`, `changelogUrl` sind optionale Strings (`changelogUrl` wird auf
500 Zeichen gekürzt), `critical` muss exakt `true` sein. Verglichen werden nur
`x.y.z`-Versionen. `outdated` = `latest > current`; `updateRequired` =
`minimum > current` oder (`critical` und `outdated`). Bei `updateRequired` wird
`UpdateManager` im Framework-Status auf `Failed` gesetzt; der Server läuft weiter.
Der Check läuft sofort beim Start und danach alle 1800 s (30 Minuten).

## 4. Statuscodes — was der Client erzeugt, was er akzeptiert

| Code | Herkunft | Verhalten im Client |
|---|---|---|
| `0` | **lokal** | ungültige Methode/Pfad/Body, HTTP deaktiviert, Timeout, `RequestAsync`-Exception, ungültige Antwortstruktur; kein Retry bei Methoden-/Pfad-/Bodyfehlern, sonst Retry |
| `2xx` | Backend | Erfolg nur mit JSON-Objekt (leerer Body → `{}`) |
| `401` | lokal oder Backend | lokal: kein Authorization-Header → `NoCredentials`, kein HTTP; Backend: Token verwerfen, Handshake, einmaliger Retry |
| `408` | Backend | Retry mit Backoff |
| `429` | lokal oder Backend | lokal: 400/min überschritten; Retry mit `Retry-After` (0–60 s) oder Backoff |
| `500`, `502`, `503`, `504` | Backend | Retry mit Backoff; `503` wird auch lokal bei offenem Circuit-Breaker erzeugt |
| alle anderen | Backend | Fehler, kein Retry |

`4xx` außer `401`/`408`/`429` werden nicht erneut gesendet. Ein `403` setzt entgegen
älterer Dokumentation **keinen** Service-Status; es wird nur geloggt.

## 5. Retry, Backoff, Circuit-Breaker, Rate-Limit

- Retry-Statusmenge im Code: `408`, `429`, `500`, `502`, `503`, `504`. Transportfehler
  und Timeouts werden ebenfalls wiederholt.
- `Backend.MaxRetries` (Standard 3, auf 0–5 begrenzt) ergibt durch die
  `while attempt <= maxRetries`-Schleife **maxRetries + 1** HTTP-Versuche (Standard
  4, maximal 6).
- Backoff: `min(4, 0.5 * 2^(attempt-1)) + random() * 0.25`, geklemmt auf 0,1–4 s.
  Ein `Retry-After`-Header (Groß-/Kleinschreibung egal, Zahl, geklemmt 0–60) ersetzt
  den Backoff.
- Fünf aufeinanderfolgende Fehler öffnen den Circuit-Breaker für 60 s (`os.clock()`).
 Danach wird genau eine Probe zugelassen (`half`); weitere Requests erhalten in der
 Zwischenzeit lokal `503`. Ein Erfolg setzt Zähler und Breaker zurück.
- Lokales Gesamtlimit: 400 Requests / 60 s (`RateLimiter.new(400, 60)`, Key
  `"global"`). Roblox erlaubt 500; der Puffer von 100 bleibt ungenutzt.
- Batchgröße und Queue-Größe: `DetectionBatchSize` Standard 25 (1–200), `MaxQueue`
  Standard 500 (10–5000). Überlauf verwirft das älteste Element und zählt es in
  `GetStatus().dropped`.
- `Flush(force)` hat 12 s Budget (force: 18 s); pro Batch-Request wird
  `timeoutOverride = clamp(deadline - now, 1, 5)` verwendet. `BindToClose` ruft
  `Flush(true)` einmal auf.
- `HttpService.HttpEnabled == false` → `APIClient`, `Authentication`, `SyncManager`
  und `UpdateManager` deaktivieren sich; das Spiel läuft ohne Backend weiter.

## 6. Heartbeat-Kommandos — Zusammenfassung

`announce`, `kick`, `ban`, `unban`, `reloadPermissions`, `shutdown`. Details in 3.3.
Alle Kommandos laufen über die zuständigen Services via `framework:TryGetService`;
fehlt ein Service, bleibt der Status `ignored`. Bei Moderationskommandos ist
`ModeratorId` immer `0` und `Source` immer `"Backend"`.

## 7. Discord-Eventnamen

Vom Roblox-Code an `POST /events` geliefert: `PlayerJoined`, `PlayerLeft`,
`Detection` (nur `Severity >= Medium`), `ModerationAction`, `CommandExecuted`,
`ServerEvent`, `SecurityAlert`, zusätzlich `BackendCommand` (eigenes Event des
SyncManager). Die ersten sieben Namen stammen aus `Constants.Events` und werden von
`EventService:forwardToDiscord` an `SyncManager:QueueEvent` weitergegeben.

`getStatus()` von `SyncManager` enthält `connected`, `lastSuccess`, `lastError`,
`queueSizes`, `dropped`, `circuitOpen`, `latencyMs`, `state`, `serverId`, `update`.
`Framework:GetStatus()` führt alle Backend-Services mit `GetStatus` unter dem Key
`Backend` zusammen.

## 8. Admin-Request-Aktionen (nicht HTTP)

`Core/AdminRequests.luau` registriert über `RemoteService:OnRequest`:

| Aktion | Permission | Antwort (vom Handler) |
|---|---|---|
| `GetBootstrap` | keine | `{isAdmin, rank, rankPriority, rankColor, permissions, theme, prefix, version}` |
| `GetOverview` | `Admin.Panel` | `{server:{jobId,placeId,uptime,players,maxPlayers,fps?}, moderatorsOnline, detectionsLastHour, recentActivity, riskScoresKnown}` |
| `GetPlayers` | `Admin.Panel` | Liste `{userId,name,displayName,joinedAt,accountAge,ping,frozen,muted,rank,rankPriority,rankColor,riskScore}` |
| `GetRoles` | `Admin.Panel` | `{roles, assignments}` |
| `GetLogs` | `Logs.View` | `{kind, entries}`; `kind` = `Admin`|`Security`|`System`, `limit` 1–500 (Standard 100) |
| `GetSettings` | `Admin.Panel` | `{framework, antiCheat, admin, interface, logging, backend, overrides}` |
| `UpdateSetting` | `Server.Manage`, für `AntiCheat.*` zusätzlich `AntiCheat.Manage` | `{path, value}` oder `{ok=false, error=…}` |

`RemoteService` verpackt Handler-Ergebnisse als `{ok=true, data=…}`; Handler können
mit `{ok=false, error=…}` direkt einen Fehler liefern. Der Activity-Ringpuffer (200
Einträge) speist `recentActivity` (maximal 30) und pusht `Activity` an alle Spieler
mit `Admin.Panel`.

Erlaubte `UpdateSetting`-Pfade im Code: `AntiCheat.Enabled`,
`AntiCheat.DetectionMode`, `AntiCheat.AutomaticActions`,
`AntiCheat.Thresholds.{Log,NotifyAdmin,Warn,Kick,TempBan,Ban}`,
`Admin.Enabled`, `Admin.Prefix`, `Interface.Enabled`, `Interface.Theme`,
`Logging.Level`, `Backend.Enabled`. Persistenz: **ein** Eintrag
`DataService:Set("Headcraft_Settings", "Overrides", { [path] = value, … })`.
`AntiCheat.RiskDecayPerMinute` ist hier *nicht* erlaubt (nur per `GET /config`).

## 9. Abweichungen von CONTRACT §9

1. **`RequestManager.luau` fehlt.** Der Vertrag nennt die Datei; im Quellverzeichnis
   liegt sie nicht. Die Request-Aktionen liegen in `Core/AdminRequests.luau`.
2. **Retry bei `408`** zusätzlich zu den im Vertrag genannten `429`/`5xx`/Timeout.
3. **`MaxRetries = 3` bedeutet 4 HTTP-Versuche**, nicht 3 (Schleifenbedingung
   `attempt <= maxRetries`). Maximal 6 bei `MaxRetries = 5`.
4. **`GET /version` ohne Authorization** (`noAuth = true`), obwohl §9 nach dem
   Handshake grundsätzlich `Bearer <sessionToken>` vorschreibt.
5. **`/players/join` und `/players/leave` werden einzeln gesendet**, nicht als
   Sammel-Array; die Response felder `banned`/`rank` werden ignoriert.
6. **`GET /config` akzeptiert `{}` nicht als Erfolg.** `ApplyRemoteConfig` liefert
   bei null Änderungen `false`, `FetchConfig` meldet Fehler. Zusätzlich zu §9 werden
   `RiskDecayPerMinute`, `Actions.*.Enabled|CooldownSeconds|DurationSeconds` und
   `Modules.*.Enabled` ausgewertet. Der Schlüssel heißt `antiCheat` (kleines `a`).
7. **Einmaliger Extra-Retry bei `401`** außerhalb des `MaxRetries`-Budgets; Token
   wird zusätzlich **vor** Ablauf erneuert (`renewAt`).
8. **Circuit-Breaker-Halböffnung**: 5 Fehler → 60 s offen, danach eine Probe,
   andere Requests sehen lokal `503`.
9. **Client-seitige Statuscodes** `0`, `401`, `429`, `503` entstehen ohne jeden
   Backend-Kontakt. Das Backend darf daraus keine eigene Antwort ableiten.
10. **`POST /events` enthält `BackendCommand`**, das nicht in `Constants.Events`
    geführt wird, dafür aber tatsächlich gesendet wird.
11. **Nicht jede `Detection` geht an `/detections`**: `EventService` leitet sie nur
    ab `Severity >= Medium` an `/events` weiter; `/detections` füllt ausschließlich
    `SyncManager:QueueDetection`.
12. **`GET /moderation/{userId}` wird nicht validiert.** Die Felder aus §9 müssen
    vom konsumierenden Paket B interpretiert werden.
13. **`reloadPermissions` nutzt `ApplyBackendSync`**, nicht ein
    `ReloadFromBackend` (existiert im aktuellen PermissionService nicht). Ohne
    `ApplyBackendSync` wäre der Status `unsupported`.
14. **Heartbeat-Kommandos`: `ModeratorId = 0`, `Source = "Backend"`; kein
    Status-Endpoint, die Rückmeldung läuft über `/events`.**
15. **`GET /config` wird nur einmal** nach dem ersten Handshake abgerufen, nicht
    periodisch. Eine spätere Konfigurationsänderung im Backend erreicht den Server
    erst nach einem Neustart oder einem erneuten `FetchConfig`-Aufruf.
16. **`X-Headcraft-Project` fällt auf `YOUR_PROJECT_ID` zurück**, solange
    `ServerConfig.ProjectId` nicht ersetzt wurde.
17. **JSON-Validierung ist locker**: ein leerer Body ist `{}`, und jedes
    JSON-Array dekodiert ebenfalls zu einer Tabelle und wird als Erfolg akzeptiert.

## 10. Annahmen an das Backend-Team

- Mindestens 600 Requests/Minute pro Server zulassen (Client limitiert sich auf 400).
- `Retry-After` als Zahl in Sekunden senden; bei `429` und `5xx` zählt der Client
  maximal 60 Sekunden.
- Token mindestens 30 Sekunden über `expiresIn` akzeptieren (der Client nimmt
  intern `max(30, expiresIn)`).
- `privateServer` ist ein Boolean, `uptime` und `sessionSeconds` sind Sekunden,
  `Detection.Timestamp` ist relativ zur Serverzeit.
- Für `/events` dürfen unbekannte Eventnamen ignoriert werden; `BackendCommand`
  muss jedoch ankommen, damit die Kommando-Statusseite stimmt.
