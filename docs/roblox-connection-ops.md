# Headcraft Roblox Connection — Installations-, API- & Betriebsdokumentation

> Stand: 2026-11-26  
> Gültig für: `services/headcraft-bot` (`@hc/shared`, `@hc/api`, `@hc/bot`, `web`) und `server/server.js` (`headserver`)

---

## 1. Systemübersicht & Einbettung in die Server-Architektur

**Headcraft Roblox Connection** läuft als eigenständiger Produktbereich innerhalb des bestehenden Monorepos `/home/luca/server/services/headcraft-bot`. Es werden keine zweiten Webserver, keine zusätzlichen offenen System-Ports und keine parallelen Discord-Bot-Prozesse benötigt.

| Komponente | Paket / Prozess | Port / Adresse | Aufgabe |
| --- | --- | --- | --- |
| **Shared Models & Crypto** | `@hc/shared` | — | Mongoose-Schemas (`headcraft_bot`), API-Key-Hashing, `X-Signature`-Kanonisierung, Log-Redaction |
| **Backend REST-API & WS** | `hc-api` (`@hc/api`) | `127.0.0.1:9676` | Endpunkte `/api/roblox/v1/*` und Live-WebSocket `/ws` |
| **Discord-Bot & Internal API** | `hc-bot` (`@hc/bot`) | `127.0.0.1:9677` | Slash-Commands (`/buildserver`, `/setuproblox`, `/roblox ...`) + `/internal/roblox/*` |
| **Web-Dashboard** | `hc-web` (`web/`) | `127.0.0.1:9678` | Next.js-App unter `/headcraft-bot`, API-Client unter `web/lib/roblox.js` |
| **Reverse Proxy** | `headserver` (`server/server.js`) | `0.0.0.0:9669` | Öffentliches Routing hinter Cloudflare Tunnel |
| **Datenbank** | `mongod.service` | `127.0.0.1:27017` | MongoDB `8.0.38`, Datenbank `headcraft_bot` |

Bestehende Dienste auf dem Server (`roblox-payout-bot` unter `/roblox-payout`, `roblox-pass-verify`, `roblox-dev-produc-creator`, `bloxbet`, `provably-fair`, `german-micup`) bleiben vollständig unberührt.

---

## 2. Öffentliche Routen, Reverse Proxy & Cloudflare Tunnel

### 2.1 Öffentliche Endpunkte

1. **Primäre Standard-Route (sofort über `/headcraft-bot/api`):**
   - `https://headcraft.cloud/headcraft-bot/api/roblox/v1/*` → `http://127.0.0.1:9676/api/roblox/v1/*`
   - WebSocket Live-Sync: `wss://headcraft.cloud/headcraft-bot/ws?token=<JWT>`
2. **Dedizierte API-Subdomain-Route (`server/server.js`):**
   - `https://api.headcraft.cloud/roblox/v1/*` → `http://127.0.0.1:9676/api/roblox/v1/*`
   - Die Route in `server/server.js` ist strikt auf `Host: api.headcraft.cloud` begrenzt (`isRobloxApiHost`), sodass alle bestehenden Pfade auf `headcraft.cloud` unverändert bleiben.
   - `api.headcraft.cloud` nutzt die bereits vorhandene Wildcard-Regel `*.headcraft.cloud` → `http://127.0.0.1:9669` in `/etc/cloudflared/config.yml` sowie die zugehörigen Cloudflare-DNS-Einträge.

### 2.2 Wichtige Proxy-Besonderheiten für Roblox `HttpService`

- **JSON-Body-Weiterleitung:** `headserver` (`server/server.js`) aktiviert global `express.json()`. Auf `/headcraft-bot/api` werden geparste Bodies über `hcWriteBody` erneut als JSON serialisiert (bei leeren Objekten `{}` greift dort `Object.keys(req.body).length > 0` nicht).
  - **Empfehlung:** Auf `POST`/`PATCH`/`PUT`-Anfragen immer `Content-Type: application/json` und einen nicht-leeren JSON-Body senden — oder für direkte Server-Anfragen `https://api.headcraft.cloud/roblox/v1/*` nutzen, da die Host-Route in `server/server.js` sowohl leere `{}`-Bodies als auch fehlende `Content-Type`-Header bis `1 MB` sauber abfängt.
- **Kanonisierte HMAC-Signatur (`X-Signature`):** Da der Reverse Proxy JSON-Bodies parst und mit `JSON.stringify` neu serialisiert, darf eine Signatur nicht von Whitespace oder Key-Reihenfolge abhängen. Deshalb berechnet `@hc/shared` (`packages/shared/robloxCrypto.js`) den Body-Hash über **rekursiv kanonisiertes JSON** (alphabetisch sortierte Objekt-Keys ohne unnötigen Whitespace).

---

## 3. Server-Konfiguration, Umgebungsvariablen & PM2-Betrieb

### 3.1 Benötigte Umgebungsvariablen (`services/headcraft-bot/.env`)

Verwende als Vorlage `services/headcraft-bot/.env.example`. Prüfe vor dem Produktivbetrieb, dass folgende Variablen gesetzt sind (niemals echte Secrets in Git oder Dokumentation speichern):

| Variable | Zweck |
| --- | --- |
| `MONGO_URI` | Verbindungs-URI zu MongoDB (Standard: `mongodb://localhost:27017/headcraft_bot`) |
| `API_PORT` | Port von `hc-api` (Standard: `9676`) |
| `INTERNAL_BOT_PORT` / `INTERNAL_BOT_URL` | Interner Bot-Endpunkt (`9677` / `http://127.0.0.1:9677`) |
| `INTERNAL_API_KEY` | Shared Secret (`x-internal-key`) zwischen `hc-api` und `hc-bot` |
| `JWT_SECRET` | Signatur-Secret für Dashboard-Session-JWTs |
| `TOKEN_ENC_KEY` | 32-Byte-Schlüssel für AES-256-GCM (u. a. Verschlüsselung von `signingSecretEnc`) |
| `DASHBOARD_ORIGIN` | Erlaubte Browser-Origins für CORS (z. B. `https://headcraft.cloud`) |
| `BOT_OWNER_IDS` | Kommagetrennte Discord-User-IDs der Plattform-Betreiber |
| `NEXT_PUBLIC_API_BASE` | Öffentliche API-Basis für das Dashboard (`https://headcraft.cloud/headcraft-bot/api`) |
| `NEXT_PUBLIC_BASE_PATH` | Next.js-Basispfad (`/headcraft-bot`) |

### 3.2 Prüf-, Build- & Reload-Ablauf

Alle Befehle werden im Verzeichnis `/home/luca/server/services/headcraft-bot` (bzw. `/home/luca/server` für PM2) ausgeführt:

```bash
# 1. Syntax-Prüfung (Beispiel für betroffene Dateien)
node --check /home/luca/server/server/server.js
node --check /home/luca/server/services/headcraft-bot/web/lib/roblox.js

# 2. Next.js-Frontend neu bauen (falls Web-Dateien geändert wurden)
cd /home/luca/server/services/headcraft-bot && npm run web:build

# 3. Discord Slash-Commands registrieren
cd /home/luca/server/services/headcraft-bot && npm run bot:deploy

# 4. Gezielter, unterbrechungsarmer Reload über PM2
pm2 reload hc-api hc-bot hc-web headserver
```

### 3.3 Logs & Laufzeitkontrolle

- PM2-Logs liegen zentral unter `/home/luca/server/logs/`:
  - `hc_api_out.log` / `hc_api_error.log`
  - `hc_bot_out.log` / `hc_bot_error.log`
  - `hc_web_out.log` / `hc_web_error.log`
  - `main_out.log` / `main_error.log` (`headserver`)
- Live-Status prüfen:
  - `pm2 status`
  - `curl -fsS http://127.0.0.1:9676/api/roblox/v1/health`
  - `curl -fsS https://headcraft.cloud/headcraft-bot/api/roblox/v1/health`
  - `curl -fsS https://api.headcraft.cloud/roblox/v1/health`

---

## 4. Authentifizierung & Sicherheitsmodell

### 4.1 Zwei getrennte Authentifizierungs-Ebenen

1. **Dashboard- & Owner-Zugriff (Browser / Admin-UI):**
   - Verwendet das bestehende Discord-OAuth2-JWT (`Authorization: Bearer <hc_token>`).
   - Zugriffsprüfung strikt auf Projekt-Eigentümer (`ownerId`), berechtigte Discord-Server-Admins (`guildId` in `adminGuildIds`), projektspezifische RBAC-Einträge (`RobloxPermission`) oder Betreiber (`BOT_OWNER_IDS`).
   - Projekt A kann niemals Daten von Projekt B abrufen oder verändern (**Cross-Project-Isolation**).

2. **Roblox-Gameserver (`HttpService`):**
   - Jeder API-Key gilt ausschließlich für **genau ein** `RobloxProject`. Es gibt keine globalen Kunden-Keys.
   - **Key-Format:** `hcr_<8hex>_<48hex>`
   - **Speicherung:** In MongoDB werden ausschließlich `apiKeyPrefix`, `apiKeySalt` und `apiKeyHash` (HMAC-SHA256) gespeichert. Der Klartext-Key wird nur genau einmal bei Erstellung oder Rotation zurückgegeben und über `redactSecrets()` aus allen Logs entfernt.

### 4.2 Verbindliche HTTP-Header für Roblox-Requests

| Header | Pflicht | Beschreibung |
| --- | --- | --- |
| `Content-Type` | Ja (bei Body) | `application/json` |
| `X-Project-Id` | Ja | Projekt-ID (`prj_<12hex>`) |
| `X-Api-Key` | Ja | Projektspezifischer API-Key (`hcr_<8hex>_<48hex>`) |
| `X-Timestamp` | Ja | Aktuelle Unix-Sekunden (oder ISO-8601), Toleranz standardmäßig `±300s` |
| `X-Nonce` | Ja | Eindeutige Zeichenfolge (mind. 12 Zeichen, z. B. GUID/UUID), 10-Minuten-Replay-Schutz in `RobloxNonce` |
| `X-Signature` | Optional / Pflicht* | HMAC-SHA256 Hex über `${timestamp}.${nonce}.${METHOD}.${cleanPath}.${sha256(canonicalJson(body))}` (*Pflicht bei `config.security.requireSignature = true`) |
| `Idempotency-Key` | Empfohlen (Writes) | Eindeutiger Schlüssel pro Schreibvorgang (24h Cache in `RobloxIdempotency`, Schutz vor doppelter Ausführung) |

### 4.3 Standard-Fehlerformat & Statuscodes

Alle Roblox-API-Fehler folgen dem einheitlichen JSON-Schema:

```json
{
  "ok": false,
  "error": {
    "code": "INVALID_TIMESTAMP",
    "message": "Zeitstempel außerhalb des erlaubten Fensters.",
    "retryable": false
  },
  "requestId": "req_..."
}
```

| HTTP-Status | Fehlercodes | Bedeutung / Reaktion in Roblox |
| --- | --- | --- |
| `400` | `VALIDATION_ERROR`, `INVALID_TIMESTAMP` | Eingabedaten korrigieren oder Server-Uhrzeit (`workspace:GetServerTimeNow()`) prüfen |
| `401` | `UNAUTHORIZED`, `INVALID_API_KEY`, `INVALID_SIGNATURE` | API-Key/Signing-Secret prüfen; nicht blind wiederholen |
| `403` | `FORBIDDEN`, `PROJECT_SUSPENDED`, `CROSS_PROJECT_DENIED` | Projekt pausiert/widerrufen oder fehlende Berechtigung |
| `404` | `NOT_FOUND` | Projekt, Server, Spieler oder Fall existiert nicht |
| `409` | `NONCE_REPLAY`, `IDEMPOTENCY_CONFLICT` | Neue `X-Nonce` erzeugen bzw. keinen anderen Payload mit demselben `Idempotency-Key` senden |
| `429` | `RATE_LIMITED` | `Retry-After`-Header beachten und mit exponentiellem Backoff warten |
| `500` | `INTERNAL_ERROR` | Temporärer Serverfehler (`retryable: true`), mit gleichem `Idempotency-Key` wiederholen |

---

## 5. Discord-Bot-Integration

Nach `npm run bot:deploy` stehen folgende Befehle zur Verfügung:

- **`/buildserver`**: Erweitert das bestehende Setup-System um ein nicht-destruktives Preset für **Headcraft Roblox Connection** (Kategorien, Moderationskanäle, Anti-Cheat-Logs, Roblox-Server-Logs, Admin- und Support-Kanäle sowie passende Rollen). Bestehende Kundenkanäle und Rollen bleiben unangetastet.
- **`/setuproblox`**:
  1. Prüft Discord-Berechtigungen und ermittelt die `guildId`.
  2. Erstellt ein neues `RobloxProject` oder verknüpft ein bestehendes.
  3. Generiert den projektspezifischen API-Key (Speicherung nur gehasht) und zeigt ihn ausschließlich mit `ephemeral: true`.
  4. Protokolliert den Vorgang im `RobloxAuditLog` und zeigt die Studio-Einrichtungsschritte.
- **`/roblox <subcommand>`**:
  - `status` — Verbindungs-, Server-, API- und Versionsstatus
  - `projects` — Übersicht der verknüpften Projekte der Guild
  - `rotatekey` — Rotiert den API-Key (neuer Key wird nur `ephemeral: true` angezeigt)
  - `revoke` — Widerruft den aktuellen API-Key nach Bestätigung
  - `config` — Zeigt oder aktualisiert Konfiguration und Log-Kanäle
  - `stats` — Spieler-, Server-, Moderations- und Anti-Cheat-Statistiken
  - `detections` — Zeigt die letzten Anti-Cheat-Meldungen

Discord-Log-Benachrichtigungen werden vom Backend asynchron über die `RobloxEvent`-Queue an den internen Bot-Endpunkt `POST http://127.0.0.1:9677/internal/roblox/notify` (`x-internal-key`) übergeben und blockieren niemals Roblox-HTTP-Requests.

---

## 6. Roblox Studio Integration (`HttpService`)

### 6.1 Einrichtung in Roblox Studio

1. Experience in **Roblox Studio** öffnen.
2. **Game Settings → Security → Allow HTTP Requests** aktivieren (und bei Bedarf **API Services** für `DataStoreService` aktivieren).
3. In **ServerScriptService** ein `ModuleScript` (z. B. `HeadcraftConnection`) anlegen.
4. **Wichtig:** `API-Key` und optionales `Signing Secret` dürfen **niemals** in `ReplicatedStorage`, `StarterPlayerScripts` oder `LocalScripts` liegen. Halte sie ausschließlich serverseitig (z. B. in einem gesicherten `ServerStorage`-Konfigurationsmodul oder über Studio-Konfiguration).
5. Projekt-ID und API-Key aus `/setuproblox` eintragen.

### 6.2 Produktionsnahes Luau-Client-Beispiel (`ServerScriptService`)

Das folgende Beispiel nutzt `HttpService:RequestAsync`, sendet gültige `X-Project-Id`-, `X-Api-Key`-, `X-Timestamp`-, `X-Nonce`- und `Idempotency-Key`-Header, fängt `429 Retry-After` und `5xx` mit Retries ab und prüft aktive Bans beim Spieler-Join:

```luau
-- ServerScriptService/HeadcraftConnection.luau
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Headcraft = {}

-- Konfiguration ausschließlich serverseitig laden!
local CONFIG = {
	BaseUrl = "https://api.headcraft.cloud/roblox/v1", -- Alternative: "https://headcraft.cloud/headcraft-bot/api/roblox/v1"
	ProjectId = "prj_DEINE_PROJEKT_ID",
	ApiKey = "hcr_DEIN_API_KEY",
	FrameworkVersion = "1.0.0",
	MaxRetries = 3,
}

local function getServerId(): string
	if game.JobId ~= "" then
		return game.JobId
	end
	return "studio-" .. HttpService:GenerateGUID(false)
end

local SERVER_ID = getServerId()

local function isRetryableStatus(statusCode: number): boolean
	return statusCode == 429 or statusCode >= 500
end

function Headcraft.Request(method: string, path: string, payload: { [string]: any }?, idempotencyKey: string?): (boolean, any)
	local url = CONFIG.BaseUrl .. path
	local bodyString = if payload ~= nil then HttpService:JSONEncode(payload) else nil
	local stableIdempotency = if (method == "POST" or method == "PATCH" or method == "PUT" or method == "DELETE")
		then (idempotencyKey or HttpService:GenerateGUID(false))
		else nil

	for attempt = 1, CONFIG.MaxRetries do
		local timestamp = tostring(math.floor(workspace:GetServerTimeNow()))
		local nonce = string.gsub(HttpService:GenerateGUID(false), "-", "")

		local headers: { [string]: string } = {
			["Content-Type"] = "application/json",
			["X-Project-Id"] = CONFIG.ProjectId,
			["X-Api-Key"] = CONFIG.ApiKey,
			["X-Timestamp"] = timestamp,
			["X-Nonce"] = nonce,
		}
		if stableIdempotency then
			headers["Idempotency-Key"] = stableIdempotency
		end

		local ok, response = pcall(function()
			return HttpService:RequestAsync({
				Url = url,
				Method = method,
				Headers = headers,
				Body = bodyString,
			})
		end)

		if ok and response then
			local decoded = nil
			if response.Body and response.Body ~= "" then
				pcall(function()
					decoded = HttpService:JSONDecode(response.Body)
				end)
			end

			if response.Success then
				return true, decoded or {}
			end

			if isRetryableStatus(response.StatusCode) and attempt < CONFIG.MaxRetries then
				local retryAfter = tonumber(response.Headers["retry-after"]) or (2 ^ (attempt - 1))
				task.wait(math.clamp(retryAfter, 1, 15))
				continue
			end

			return false, decoded or { statusCode = response.StatusCode, message = response.StatusMessage }
		elseif attempt < CONFIG.MaxRetries then
			task.wait(2 ^ (attempt - 1))
		end
	end

	return false, { code = "HTTP_FAILED", message = "Anfrage nach Wiederholungen fehlgeschlagen" }
end

function Headcraft.VerifyAuth(): (boolean, any)
	return Headcraft.Request("POST", "/auth/verify", {
		serverId = SERVER_ID,
		placeId = tostring(game.PlaceId),
		isStudio = RunService:IsStudio(),
	})
end

function Headcraft.SendHeartbeat(): (boolean, any)
	return Headcraft.Request("POST", string.format("/projects/%s/servers/heartbeat", CONFIG.ProjectId), {
		serverId = SERVER_ID,
		placeId = tostring(game.PlaceId),
		universeId = tostring(game.GameId),
		playerCount = #Players:GetPlayers(),
		maxPlayers = Players.MaxPlayers,
		frameworkVersion = CONFIG.FrameworkVersion,
		metrics = {
			fps = math.floor(1 / math.max(RunService.Heartbeat:Wait(), 0.001)),
		},
	})
end

function Headcraft.SyncPlayerSession(player: Player, action: "join" | "leave"): (boolean, any)
	return Headcraft.Request("POST", string.format("/projects/%s/players/session", CONFIG.ProjectId), {
		serverId = SERVER_ID,
		placeId = tostring(game.PlaceId),
		userId = tostring(player.UserId),
		username = player.Name,
		displayName = player.DisplayName,
		action = action,
	})
end

function Headcraft.ReportDetection(player: Player, category: string, severity: string, metadata: { [string]: any }?): (boolean, any)
	return Headcraft.Request("POST", string.format("/projects/%s/detections", CONFIG.ProjectId), {
		serverId = SERVER_ID,
		placeId = tostring(game.PlaceId),
		userId = tostring(player.UserId),
		playerName = player.Name,
		category = category,
		severity = severity,
		metadata = metadata or {},
	})
end

function Headcraft.Start()
	local verified, authRes = Headcraft.VerifyAuth()
	if not verified then
		warn("[Headcraft] Auth fehlgeschlagen:", authRes)
		return
	end

	Headcraft.SendHeartbeat()

	Players.PlayerAdded:Connect(function(player)
		local ok, res = Headcraft.SyncPlayerSession(player, "join")
		if ok and res and res.activeBan then
			local reason = res.activeBan.reason or "Du bist auf diesem Server gesperrt."
			player:Kick("Headcraft Moderation: " .. reason)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		Headcraft.SyncPlayerSession(player, "leave")
	end)

	game:BindToClose(function()
		Headcraft.Request("POST", string.format("/projects/%s/servers/%s/shutdown", CONFIG.ProjectId, SERVER_ID), {
			reason = "BindToClose",
		})
	end)

	task.spawn(function()
		while task.wait(30) do
			Headcraft.SendHeartbeat()
		end
	end)
end

return Headcraft
```

> **Hinweis zu `X-Signature`:** Falls in der Projektkonfiguration `config.security.requireSignature = true` aktiviert ist, muss zusätzlich der Header `X-Signature` als HMAC-SHA256-Hex-Digest über `${timestamp}.${nonce}.${METHOD}.${cleanPath}.${sha256(canonicalJson(body))}` mitgesendet werden (`cleanPath` ist der Pfad ab `/api/roblox/v1/...`, z. B. `/api/roblox/v1/projects/prj_.../detections`, ohne Query-String; bei leerem Body wird `sha256("")` verwendet).

---

## 7. REST-API-Referenz & Dashboard-Client

### 7.1 Endpunkte unter `/api/roblox/v1`

| Methode & Pfad | Auth | Zweck |
| --- | --- | --- |
| `GET /health` | Öffentlich | Service-Healthcheck |
| `POST /auth/verify` | Roblox | Prüft Credentials & Projektstatus |
| `POST /auth/keys/rotate` | Dashboard JWT | Rotiert API-Key (Klartext genau 1×) |
| `POST /auth/keys/revoke` | Dashboard JWT | Widerruft aktuellen API-Key |
| `GET /projects` | Dashboard JWT | Listet eigene/Guild-Projekte |
| `POST /projects` | Dashboard JWT | Erstellt Projekt + initialen API-Key |
| `GET /projects/:projectId` | Roblox / Dashboard JWT | Projektdetails abrufen |
| `PATCH /projects/:projectId` | Dashboard JWT | Projektdaten aktualisieren |
| `DELETE /projects/:projectId` | Dashboard JWT | Projekt archivieren |
| `GET /projects/:projectId/overview` | Dashboard JWT | Kennzahlen für Dashboard-Übersicht |
| `GET /projects/:projectId/servers` | Roblox / Dashboard JWT | Aktive & historische Gameserver |
| `POST /projects/:projectId/servers/heartbeat` | Roblox | Server-Start, Heartbeat & Metriken |
| `POST /projects/:projectId/servers/:serverId/shutdown` | Roblox | Markiert Server als offline |
| `GET /projects/:projectId/players` | Roblox / Dashboard JWT | Spielerliste des Projekts |
| `GET /projects/:projectId/players/:userId` | Roblox / Dashboard JWT | Spielerprofil inkl. Risk Score & Status |
| `POST /projects/:projectId/players/session` | Roblox | Join/Leave-Sync + aktiver Ban-/Mute-Check |
| `GET /projects/:projectId/moderation` | Roblox / Dashboard JWT | Moderationsfälle abrufen |
| `POST /projects/:projectId/moderation` | Roblox / Dashboard JWT | Aktion (`warn\|kick\|ban\|tempban\|permban\|unban\|mute\|unmute`) |
| `PATCH /projects/:projectId/moderation/:caseId` | Dashboard JWT | Fall widerrufen oder aktualisieren |
| `GET /projects/:projectId/bans` | Roblox / Dashboard JWT | Aktive Bans abrufen |
| `POST /projects/:projectId/bans` | Roblox / Dashboard JWT | Ban anlegen |
| `DELETE /projects/:projectId/bans/:userId` | Roblox / Dashboard JWT | Ban aufheben (`unban`) |
| `GET /projects/:projectId/warnings` | Roblox / Dashboard JWT | Verwarnungen abrufen |
| `POST /projects/:projectId/warnings` | Roblox / Dashboard JWT | Verwarnung anlegen |
| `GET /projects/:projectId/detections` | Roblox / Dashboard JWT | Anti-Cheat-Detections abrufen |
| `POST /projects/:projectId/detections` | Roblox | Validierte Detection-Ingestion, Dedup, Risk Score & Policy-Aktion |
| `PATCH /projects/:projectId/detections/:detectionId` | Dashboard JWT | Detection prüfen / als False Positive markieren |
| `GET /projects/:projectId/events` | Roblox / Dashboard JWT | Event-Historie abrufen |
| `POST /projects/:projectId/events` | Roblox | Ingestion aller 11 Event-Typen (`PlayerJoined`, `PlayerLeft`, `PlayerBanned`, `PlayerWarned`, `PlayerKicked`, `PlayerDetected`, `AntiCheatTriggered`, `ServerStarted`, `ServerShutdown`, `ConfigurationUpdated`, `ProjectConnected`) |
| `GET /projects/:projectId/logs` | Dashboard JWT | `RobloxAuditLog` abrufen |
| `GET /projects/:projectId/permissions` | Dashboard JWT | Projekt-RBAC-Berechtigungen auflisten |
| `PUT /projects/:projectId/permissions` | Dashboard JWT | Rolle/Berechtigung setzen |
| `DELETE /projects/:projectId/permissions/:permissionId` | Dashboard JWT | Berechtigung entfernen |
| `GET /projects/:projectId/config` | Roblox / Dashboard JWT | Projektkonfiguration abrufen |
| `PATCH /projects/:projectId/config` | Dashboard JWT | Projektkonfiguration aktualisieren |
| `GET /projects/:projectId/version` | Roblox / Dashboard JWT | Update-Check & Kompatibilitätsprüfung |
| `POST /projects/:projectId/version/report` | Roblox | Meldet aktuell installierte Version |
| `GET /releases` | Roblox / Dashboard JWT | Verfügbare Releases abrufen |
| `POST /releases` | Dashboard Owner JWT | Neues Release veröffentlichen |

### 7.2 Dashboard-API-Client (`web/lib/roblox.js`)

Für das bestehende Next.js-Dashboard (`/headcraft-bot`) stellt `services/headcraft-bot/web/lib/roblox.js` zwei Hauptexporte bereit:

- `robloxApi`: Typ- und pfadsichere Wrapper-Methoden für alle oben genannten Dashboard-Endpunkte unter `ROBLOX_API_BASE` (`/headcraft-bot/api/roblox/v1`), inklusive automatischer `hc_token`-Übergabe, 401-Session-Bereinigung und Auswertung des strukturierten Fehler-Envelopes (`err.status`, `err.code`, `err.retryable`, `err.requestId`).
- `connectRobloxWS(projectId, onMessage, { onStatus })`: Abonniert über `/headcraft-bot/ws` (`subscribe:roblox`) Echtzeit-Events (`roblox:detection`, `roblox:moderation`, `roblox:server`, `roblox:event`) und liefert eine Cleanup-Funktion zurück.

---

## 8. Troubleshooting & Betriebshinweise

1. **`401 INVALID_API_KEY`:** Prüfe, ob `X-Project-Id` zum API-Key passt, der Key nicht widerrufen oder rotiert wurde und keine führenden/nachfolgenden Leerzeichen enthält.
2. **`400 INVALID_TIMESTAMP`:** In Roblox stets `workspace:GetServerTimeNow()` verwenden statt lokaler Client-Zeit; die Standardtoleranz beträgt `±300` Sekunden.
3. **`409 NONCE_REPLAY`:** Jeder HTTP-Versuch (auch bei manuellen Tests) benötigt einen frischen `X-Nonce`-Wert (mind. 12 Zeichen). Bei automatischen Retries mit demselben `Idempotency-Key` müssen `X-Timestamp` und `X-Nonce` neu erzeugt werden.
4. **Cloudflare / Proxy `404` auf `api.headcraft.cloud/roblox/v1/*`:** Prüfe, ob `headserver` nach der Proxy-Änderung per `pm2 reload headserver` neu geladen wurde.
5. **Keine Klartext-Keys in Logs oder Support-Meldungen:** Falls versehentlich ein Key gepostet wurde, sofort per `/roblox rotatekey` oder `POST /api/roblox/v1/auth/keys/rotate` rotieren bzw. über `/roblox revoke` sperren.
