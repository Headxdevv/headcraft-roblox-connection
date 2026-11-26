# Backends & HMAC-Schema — Headcraft Server & Headcraft-Bot

> Stand: 2026-11-26  
> Gültig für: `/home/luca/server` und `/home/luca/server/services/headcraft-bot`  
> Hinweis: Diese Dokumentation enthält bewusst **keine** produktiven Secrets, Tokens, Passwörter oder API-Keys.

---

## 1. Gesamtarchitektur & alle Backends

### 1.1 Reverse-Proxy- & Tunnel-Schicht

```text
Internet / Roblox HttpService / Browser
   │
   ▼
Cloudflare Tunnel (cloudflared-tunnel, /etc/cloudflared/config.yml)
   │  ├── headcraft.cloud / *.headcraft.cloud ──► http://127.0.0.1:9669 (headserver)
   │  ├── bd.headcraft.cloud                   ──► http://127.0.0.1:9672 (betterdiscord)
   │  ├── bloxbet.headcraft.cloud              ──► http://127.0.0.1:9681 (bloxbet-web)
   │  ├── shop.headcraft.cloud                 ──► http://127.0.0.1:9680 (shop)
   │  └── nextcloud.headcraft.cloud            ──► http://127.0.0.1:80   (proxy)
   │
   ▼
headserver (server/server.js, Port 9669)
   ├── /headcraft-bot/api/*          ──► http://127.0.0.1:9676/api/*             (hc-api)
   ├── /headcraft-bot/ws             ──► ws://127.0.0.1:9676/ws                (hc-api WebSocket)
   ├── /headcraft-bot/*              ──► http://127.0.0.1:9678/headcraft-bot/*   (hc-web Next.js)
   ├── Host: api.headcraft.cloud
   │     └── /roblox/v1/*            ──► http://127.0.0.1:9676/api/roblox/v1/* (hc-api)
   ├── /german-micup/*               ──► http://127.0.0.1:9675/german-micup/*    (german-micup)
   └── /roblox-payout/*              ──► http://127.0.0.1:5000/*                 (roblox-payout-bot)
```

---

### 1.2 Headcraft-Bot Monorepo (`services/headcraft-bot/`)

| Komponente | Paket / Einstiegspunkt | Port / Bindung | Aufgabe |
| --- | --- | --- | --- |
| **Shared Core** | `@hc/shared` (`packages/shared/index.js`) | — | MongoDB/Mongoose (`headcraft_bot` auf `127.0.0.1:27017`), AES-256-GCM (`crypto.js`), Roblox HMAC/Key-Helpers (`robloxCrypto.js`), alle Mongoose-Modelle (`models/index.js`) |
| **API & Realtime** | `@hc/api` / PM2 `hc-api` (`packages/api/index.js`) | `9676` (`HTTP` + `WS`) | REST-API (`/api/*` & `/api/roblox/v1/*`), WebSocket (`/ws`), SSE-Stream (`/api/roblox/v1/projects/:projectId/stream`), Discord-OAuth2-JWT |
| **Discord-Bot & Internal API** | `@hc/bot` / PM2 `hc-bot` (`packages/bot/index.js`) | `127.0.0.1:9677` | Discord.js-Client, 41 Module, Slash-Commands (`/setup`, `/buildserver`, `/setuproblox`, `/roblox ...`), private Internal-API (`/internal/*`) |
| **Web-Dashboard** | `web` / PM2 `hc-web` (`next start -p 9678`) | `9678` | Next.js-14-App (`basePath: /headcraft-bot`), inkl. Server-Dashboard, Remote-Steuerung und **Roblox Game** UI |
| **Stream-Worker** | PM2 `hc-stream` (`scripts/stream.sh`) | — | Twitch-Status-Stream-Worker |

---

### 1.3 Weitere Backends auf dem Server (`/home/luca/server`)

| PM2 / Service | Pfad | Port | Datenbank / Tech | Aufgabe |
| --- | --- | --- | --- | --- |
| `headserver` | `server/server.js` | `9669` | Express + Proxy | Hauptwebsite, Cloud/Mail/Admin-API & zentraler Reverse-Proxy |
| `proxy` | `services/proxy/server.js` | `80` | Express Proxy | Routing für `/jellyfin`, `/shop`, `/panel`, `/bloxbet`, `/provably-fair`, `/roblox-payout` |
| `german-micup` | `services/german-micup/server.js` | `9675` | SQLite (`better-sqlite3`) | Eigenständiges German-MiCup-Dashboard & Roblox-Bridge (`/german-micup/api/*`) |
| `betterdiscord` | `services/betterdiscord/server.js` | `9672` | Node.js / Express | BetterDiscord-Plugin-/Theme-Dienst (`bd.headcraft.cloud`) |
| `meal-planner` | `services/meal-planner/server.js` | `9670` | Node.js / Express | Meal-Planner-Backend |
| `idle-server` | `services/idle-server/server.js` | `9671` | Node.js / Express | Idle-/Fallback-Backend |
| `error-server` | `services/error-server/server.js` | `9668` | Node.js / Express | Fehlerseiten-Backend |
| `shop` | `services/shop/index.js` | `9680` | Node.js / Express | Shop-Backend (`shop.headcraft.cloud`) |
| `bloxbet-web` | `bloxbet/server.js` | `9681` | Node.js / Express | Bloxbet-Backend (`bloxbet.headcraft.cloud`) |
| `provably-fair-web` | `provably-fair/dist/backend/server.js` | `9682` | TypeScript / Node.js | Provably-Fair-Backend |
| `honeypot` | `services/honeypot/server.js` | `9683` | Node.js | Honeypot-Service |
| `destroy-city-bot` | `services/destroy-the-city-bot/dist/index.js` | — | TypeScript / Discord.js | Eigenständiger Discord-Bot |
| `jellyfin-theme-sync` | `services/jellyfin-theme-sync/index.js` | — | Node.js | Jellyfin-Theme-Synchronisation |
| `roblox-payout.service` | `roblox-payout-bot/` | `5000` | Python / FastAPI (`uvicorn`) | Roblox-Payout-Backend (`/roblox-payout/*`) |
| `roblox-pass-verify` | `roblox-pass-verify/` | — | TypeScript / Express + PostgreSQL | Gamepass-Verifikation |
| `roblox-dev-produc-creator` | `roblox-dev-produc-creator/` | — | Python CLI | Developer-Product-Erstellung |

---

## 2. Backend-Endpunkte von `hc-api` (`127.0.0.1:9676`) & `hc-bot` (`127.0.0.1:9677`)

### 2.1 Allgemeine Bot-/Dashboard-Endpunkte (`hc-api` unter `/api/*`)

| Basis-Pfad | Endpunkte | Auth |
| --- | --- | --- |
| `/api/health` | `GET /api/health` | Öffentlich |
| `/api/auth` | `GET /login`, `GET /callback`, `GET /me`, `POST /refresh` | Öffentlich (`login`/`callback`) / JWT (`me`/`refresh`) |
| `/api/guild` & `/api/guilds` | `GET /`, `GET /:id`, `POST /:id/update`, `POST /:id/invite`, `POST /:id/join` | JWT (`requireGuildAdmin` bzw. `requireOwner`) |
| `/api/module` | `POST /enable`, `POST /disable`, `POST /enable-all` | JWT + `requireGuildAdmin` |
| `/api/setup` | `POST /save` | JWT + `requireGuildAdmin` |
| `/api/logs` | `GET /:id` | JWT + `requireGuildAdmin` |
| `/api/stats` | `GET /` | Öffentlich / Bot-Stats |
| `/api/public/status` | `GET /` | Öffentlich (aggregierte Statusdaten) |
| `/api/public/stream-chat` | `GET /` | Öffentlich |
| `/api/verify` | `GET /:token`, `POST /:token/solve`, `GET /:token/oauth`, `GET /:token/vast`, `POST /:token/ad-done` | Öffentlich (Token-gebunden) |
| `/api/applications` | `GET /:token`, `POST /:token/submit` | Öffentlich (Token-gebunden) |
| `/api/remote` | `GET /guild/:gid`, `GET /guild/:gid/members`, `GET /channel/:cid/*`, `POST /channel/:cid/send`, `POST /channel/:cid/typing`, `POST /message/*`, `GET /commands`, `POST /execute|component|modal`, `POST /voice/join|leave` | JWT + `requireOwner` |

---

### 2.2 Headcraft Roblox Connection REST-API (`hc-api` unter `/api/roblox/v1/*`)

> Öffentliche Basis-URLs:
> - `https://headcraft.cloud/headcraft-bot/api/roblox/v1`
> - `https://api.headcraft.cloud/roblox/v1`

#### Auth, Health & Releases (`packages/api/src/routes/roblox.js`)

| Methode & Pfad | Auth | Zweck |
| --- | --- | --- |
| `GET /health` | Öffentlich | Healthcheck & DB-Status (`dbConnected`) |
| `POST /auth/verify` | Roblox | Prüft Credentials, Timestamp, Nonce, Signatur & Projektstatus |
| `POST /auth/keys/rotate` | Dashboard JWT (`admin`) | Rotiert projektbezogenen API-Key (optional auch `signingSecret`); Klartext nur 1× |
| `POST /auth/keys/revoke` | Dashboard JWT (`admin`) | Widerruft aktuellen API-Key sofort |
| `GET /releases` | Roblox / Dashboard JWT | Listet verfügbare Releases |
| `POST /releases` | Dashboard Owner JWT | Veröffentlicht neues Release (`BOT_OWNER_IDS`) |

#### Projekte, Server, Spieler & Echtzeit (`packages/api/src/routes/robloxProjects.js`)

| Methode & Pfad | Auth | Zweck |
| --- | --- | --- |
| `GET /projects` | Dashboard JWT | Listet eigene / Guild-Admin- / RBAC-Projekte |
| `POST /projects` | Dashboard JWT | Erstellt Projekt + initialen API-Key + `signingSecret` |
| `GET /projects/:projectId` | Roblox / Dashboard JWT (`viewer`) | Projektdetails abrufen |
| `PATCH /projects/:projectId` | Dashboard JWT (`admin`) | Name, `universeId`, `placeIds`, `status`, `guildId`, `discordChannels` ändern |
| `DELETE /projects/:projectId` | Dashboard JWT (`admin`) | Projekt archivieren & API-Key widerrufen |
| `GET /projects/:projectId/overview` | Dashboard JWT (`viewer`) | Dashboard-Kennzahlen (`onlineServers`, `totalPlayers`, `pendingCommands`, `eventsToday`, etc.) |
| `GET /projects/:projectId/servers` | Roblox / Dashboard JWT (`viewer`) | Aktive & historische Server-Sessions |
| `POST /projects/:projectId/servers/heartbeat` | Roblox | Server-Start, Heartbeat, Metriken (`fps`, `pingMs`, `memoryMb`) & `players` |
| `POST /projects/:projectId/servers/:serverId/shutdown` | Roblox | Markiert Server als `offline` |
| `GET /projects/:projectId/servers/:serverId/players` | Roblox / Dashboard JWT (`viewer`) | Angereicherte Online-Spielerliste eines Servers |
| `GET /projects/:projectId/players` | Roblox / Dashboard JWT (`viewer`) | Lokale Projekt-Spielerdatenbank (`search`, `riskLevel`, `banned`) |
| `GET /projects/:projectId/players/:userId` | Roblox / Dashboard JWT (`viewer`) | Spielerprofil inkl. `moderationState`, Cases & Detections |
| `POST /projects/:projectId/players/session` | Roblox | Join/Leave/Sync + aktiver Ban-/Mute-Check |
| `GET /projects/:projectId/roblox-users/search` | Dashboard JWT (`viewer`) | Globale Roblox-Spielersuche (`users.roblox.com`) + lokaler DB-Abgleich |
| `GET /projects/:projectId/roblox-users/:userId` | Dashboard JWT (`viewer`) | Vollständiges Roblox- + Projekt-Spielerprofil |
| `GET /projects/:projectId/logs` | Dashboard JWT (`viewer`) | `RobloxAuditLog` |
| `GET /projects/:projectId/permissions` | Dashboard JWT (`viewer`) | Projekt-RBAC-Einträge |
| `PUT /projects/:projectId/permissions` | Dashboard JWT (`admin`) | RBAC-Rolle setzen/aktualisieren |
| `DELETE /projects/:projectId/permissions/:permissionId` | Dashboard JWT (`admin`) | RBAC-Eintrag entfernen |
| `GET /projects/:projectId/config` | Roblox / Dashboard JWT (`viewer`) | Projektkonfiguration (`security`, `antiCheat`, `moderation`, `events`) |
| `PATCH /projects/:projectId/config` | Dashboard JWT (`developer`) | Projektkonfiguration aktualisieren |
| `GET /projects/:projectId/version` | Roblox / Dashboard JWT (`viewer`) | Update-Check & Kompatibilität |
| `POST /projects/:projectId/version/report` | Roblox | Meldet installierte Framework-/Modul-Versionen |
| `GET /projects/:projectId/stream` | Dashboard JWT (`viewer`) | Server-Sent Events (SSE) Stream für Echtzeit-Updates |

#### Moderation, Anti-Cheat, Events & Commands (`packages/api/src/routes/robloxSecurity.js`)

| Methode & Pfad | Auth | Zweck |
| --- | --- | --- |
| `GET /projects/:projectId/moderation` | Roblox / Dashboard JWT (`viewer`) | Moderationsfälle abrufen |
| `POST /projects/:projectId/moderation` | Roblox / Dashboard JWT (`moderator`) | `warn`, `kick`, `ban`, `tempban`, `permban`, `unban`, `mute`, `unmute` |
| `PATCH /projects/:projectId/moderation/:caseId` | Dashboard JWT (`moderator`) | Fall aktualisieren oder widerrufen (`revoked`) |
| `GET /projects/:projectId/bans` | Roblox / Dashboard JWT (`viewer`) | Aktive Bans (inkl. Ablaufprüfung) |
| `POST /projects/:projectId/bans` | Roblox / Dashboard JWT (`moderator`) | Ban anlegen |
| `DELETE /projects/:projectId/bans/:userId` | Roblox / Dashboard JWT (`moderator`) | Ban aufheben (`unban`) + `unban`-Command einreihen |
| `GET /projects/:projectId/warnings` | Roblox / Dashboard JWT (`viewer`) | Verwarnungen abrufen |
| `POST /projects/:projectId/warnings` | Roblox / Dashboard JWT (`moderator`) | Verwarnung anlegen |
| `GET /projects/:projectId/detections` | Roblox / Dashboard JWT (`viewer`) | Anti-Cheat-Detections abrufen |
| `GET /projects/:projectId/detections/stats` | Dashboard JWT (`viewer`) | Tracking-Statistiken (`today`, `week`, `month`, `topCategories`, `topPlaces`) |
| `POST /projects/:projectId/detections` | Roblox | Detection-Ingestion, Dedup, serverseitiger Risk-Score & Auto-Policy |
| `PATCH /projects/:projectId/detections/:detectionId` | Dashboard JWT (`moderator`) | Review (`acknowledged`, `resolved`, `false_positive` mit Score-Erstattung) |
| `GET /projects/:projectId/events` | Roblox / Dashboard JWT (`viewer`) | Event-Historie |
| `POST /projects/:projectId/events` | Roblox | Event-Ingestion (11 Event-Typen, non-blocking Queue) |
| `GET /projects/:projectId/commands` | Roblox / Dashboard JWT (`viewer`) | Roblox: `pending` Commands pollen · Dashboard: Befehle-Log |
| `POST /projects/:projectId/commands` | Dashboard JWT (`moderator`) | Remote-Command einreihen (`setrank`, `kick`, `ban`, `tempban`, `unban`, `warn`, `mute`, `announce`, `addrole`, `removerole`, `kill`, `heal`, `settime`, `cleanup`, `setgravity`, `shutdown`) |
| `POST /projects/:projectId/commands/:commandId/ack` | Roblox | Command als `done` / `failed` quittieren (Alias: `/done`) |

---

### 2.3 WebSocket-Protokoll (`hc-api` unter `/ws`)

Verbindung über `wss://headcraft.cloud/headcraft-bot/ws?token=<JWT>`:

- **Guild-Sync:** Client sendet `{ "type": "subscribe", "guildId": "..." }` → empfängt `guild:updated`, `module:toggled`, `stats`.
- **Roblox-Project-Sync:** Client sendet `{ "type": "subscribe:roblox", "projectId": "prj_..." }` → Server prüft Projektberechtigung via `resolveDashboardProjectRole()` → bestätigt mit `subscribed:roblox` und sendet bei Änderungen:
  - `roblox:detection`
  - `roblox:moderation`
  - `roblox:server`
  - `roblox:event`
  - `roblox:command`

---

### 2.4 Interne Bot-API (`hc-bot` auf `127.0.0.1:9677`)

Geschützt über den Header `x-internal-key` (verglichen mit `INTERNAL_API_KEY` per `crypto.timingSafeEqual`):

- `GET /internal/health`, `GET /internal/build-status`, `GET /internal/stats`, `GET /internal/guild/:id`, `GET /internal/modules`
- `POST /internal/reload`, `POST /internal/invalidate`, `POST /internal/nicktags/apply`, `POST /internal/verify/grant`, `POST /internal/verify/ad-watched`, `POST /internal/applications/notify`, `POST /internal/owner/invite`
- **Roblox-Bridge:**
  - `POST /internal/roblox/notify` — nicht-blockierender Discord-Embed-Versand (`202 Accepted`)
  - `POST /internal/roblox/config-sync` — Cache-Invalidierung im Bot
  - `GET /internal/roblox/guild/:guildId` — Live-Kanäle & Rollen für Projekt-Verknüpfungen
- **Remote-Bridge:** WebSocket/HTTP-Endpunkte unter `registerRemote()` (`packages/bot/src/remote/routes.js`)

---

## 3. Kryptographie & vollständiges HMAC-Schema

### 3.1 Übersicht aller kryptographischen Verfahren in `@hc/shared`

| Einsatzbereich | Algorithmus / Verfahren | Implementierung |
| --- | --- | --- |
| **Roblox API-Key-Hashing** | Keyed **HMAC-SHA256** mit pro-Key-Salt (16 Bytes Random Hex) | `packages/shared/robloxCrypto.js` (`hashRobloxApiKey`, `verifyRobloxApiKey`) |
| **Roblox Request-Signatur (`X-Signature`)** | **HMAC-SHA256** über kanonisierte Request-Metadaten + **SHA-256** Body-Hash | `packages/shared/robloxCrypto.js` (`canonicalizeJson`, `computeRequestSignature`, `verifyRequestSignature`) |
| **Ruhendes `signingSecret` & OAuth-Tokens** | **AES-256-GCM** (`SHA-256(TOKEN_ENC_KEY)` + 12-Byte-Random-IV + AuthTag) | `packages/shared/crypto.js` (`encrypt`, `decrypt`) |
| **Dashboard-Sessions** | JWT **HS256** (`jsonwebtoken`, `JWT_SECRET` ≥ 32 Bytes, `expiresIn: 7d`) | `packages/api/src/auth/jwt.js` |
| **Internal Bot API (`hc-api` ↔ `hc-bot`)** | Shared Secret `INTERNAL_API_KEY` (≥ 32 Bytes) im Header `x-internal-key`, Timing-Safe-Vergleich | `packages/api/src/auth/jwt.js` & `packages/bot/src/internalServer.js` |

---

### 3.2 API-Key-Generierung & HMAC-Speicherung

- **Schlüssel-Format:** `hcr_<8hex>_<48hex>`
  - Validierungs-Regex: `/^(hcr_[0-9a-f]{8})_[0-9a-f]{48}$/`
  - Beispiel-Struktur: `hcr_a1b2c3d4_0123456789abcdef...` (insgesamt 61 Zeichen)
- **Erzeugung (`generateRobloxApiKey()`):**
  1. `apiKeyPrefix = "hcr_" + randomBytes(4).toString("hex")`
  2. `secretPart = randomBytes(24).toString("hex")`
  3. `apiKey = apiKeyPrefix + "_" + secretPart`
  4. `apiKeySalt = randomBytes(16).toString("hex")`
  5. `apiKeyHash = HMAC-SHA256(key = apiKeySalt, data = apiKey).digest("hex")`
- **Speicherung in MongoDB (`RobloxProject`):**
  - Gespeichert werden **nur** `apiKeyPrefix`, `apiKeySalt` und `apiKeyHash`.
  - Der Klartext-Key wird ausschließlich **einmalig** bei Projekt-Erstellung oder Rotation ausgeliefert und über `redactSecrets()` aus Logs/Metadaten gefiltert.
- **Verifikation (`verifyRobloxApiKey()`):**
  1. Formatprüfung gegen `API_KEY_PREFIX_REGEX`.
  2. Neuberechnung `HMAC-SHA256(storedSalt, suppliedKey.trim())`.
  3. Konstantzeit-Vergleich via `crypto.timingSafeEqual(expectedBuf, computedBuf)`.

---

### 3.3 `X-Signature` HMAC-Schema für Roblox-Requests

#### Wann wird `X-Signature` geprüft?
In `requireRobloxServerAuth` (`packages/api/src/roblox/authMiddleware.js`):
- **Pflicht**, sobald im Projekt `config.security.requireSignature === true` gesetzt ist.
- **Optional, aber strikt validiert**, sobald der Client den Header `X-Signature` mitsendet (auch wenn `requireSignature === false`).

#### Erforderliche HTTP-Header

| Header | Format / Beispiel | Prüfung |
| --- | --- | --- |
| `X-Project-Id` | `prj_a1b2c3d4e5f6` | Regex `/^prj_[0-9a-f]{12}$/`, Cross-Project-Abgleich mit `:projectId` (`403 CROSS_PROJECT_DENIED`) |
| `X-Api-Key` | `hcr_<8hex>_<48hex>` | Constant-Time HMAC-Vergleich gegen `apiKeySalt` + `apiKeyHash` (`401 INVALID_API_KEY`) |
| `X-Timestamp` | Unix-Sekunden (`"1795706400"`) oder ISO-8601 (`"2026-11-26T15:20:00Z"`) | Abweichung zur Serverzeit maximal `±timestampToleranceSec` (30–900s, Standard `300s`, sonst `400 INVALID_TIMESTAMP`) |
| `X-Nonce` | Mind. 12 Zeichen (`/^[A-Za-z0-9_-]{12,128}$/`) | Atomares `RobloxNonce.create({ projectId, nonce })` mit 10-Minuten-TTL (`409 NONCE_REPLAY` bei Wiederverwendung) |
| `X-Signature` | 64-stelliger Kleinbuchstaben-Hex-String (`/^[0-9a-f]{64}$/`) | Constant-Time HMAC-SHA256-Prüfung mit entschlüsseltem `signingSecret` (`401 INVALID_SIGNATURE`) |
| `Idempotency-Key` | 8–128 Zeichen (`/^[A-Za-z0-9_.:-]{8,128}$/`) | Optional für Schreiboperationen; 24h Cache pro `(projectId, key, method, path)` mit `SHA-256(canonicalJson(body))` (`409 IDEMPOTENCY_CONFLICT`) |

---

#### Schritt-für-Schritt-Berechnung von `X-Signature`

**Schritt 1 — Request-Body kanonisieren (`canonicalizeJson(body)`):**
Weil Reverse-Proxys (`headserver`) JSON-Bodies mit `express.json()` parsen und per `JSON.stringify` neu serialisieren, muss der Hash unabhängig von Whitespace und Key-Reihenfolge sein:
- `null` / `undefined` / leeres Objekt `{}` / leerer Body `""` → `bodyStr = ""`
- Primitive Werte (`string`, `number`, `boolean`) → `JSON.stringify(value)`
- Arrays → `[` + Elemente rekursiv mit `,` getrennt (`undefined` wird zu `null`) + `]`
- Objekte → Keys mit `value[k] !== undefined` **alphabetisch sortiert** (`Object.keys(value).filter(...).sort()`), formatiert als `{` + `"key":canonicalValue` ohne Leerzeichen + `}`

**Schritt 2 — Body-Hash berechnen:**
```text
bodyHash = lowercase_hex(SHA-256(utf8_bytes(bodyStr)))
```
*(Bei leerem Body bzw. `GET`: `SHA-256("")` = `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`)*

**Schritt 3 — Kanonischen Pfad (`cleanPath`) bestimmen:**
```text
cleanPath = req.originalUrl.split("?")[0]
```
> **Wichtig bei Proxy-Routen:** `hc-api` sieht durch das Proxy-Rewriting sowohl bei `https://headcraft.cloud/headcraft-bot/api/roblox/v1/projects/prj_.../detections` als auch bei `https://api.headcraft.cloud/roblox/v1/projects/prj_.../detections` intern den Pfad:
> `/api/roblox/v1/projects/prj_.../detections` (ohne Query-String!).

**Schritt 4 — Signing-Payload zusammensetzen:**
```text
signingPayload = `${timestamp}.${nonce}.${METHOD}.${cleanPath}.${bodyHash}`
```
- `timestamp`: exakt der getrimmte Wert aus dem Header `X-Timestamp`
- `nonce`: exakt der Wert aus dem Header `X-Nonce`
- `METHOD`: HTTP-Methode in Großbuchstaben (`GET`, `POST`, `PATCH`, `DELETE`, `PUT`)
- `cleanPath`: `/api/roblox/v1/...` ohne Query-Parameter
- `bodyHash`: 64-stelliger Hex-SHA-256-Digest aus Schritt 2

**Schritt 5 — HMAC-SHA256 bilden:**
```text
X-Signature = lowercase_hex(HMAC-SHA256(key = signingSecret, message = utf8_bytes(signingPayload)))
```
- `signingSecret` hat das Format `hcs_<64hex>` und wird auf dem Server aus `RobloxProject.signingSecretEnc` per AES-256-GCM entschlüsselt.
- Auf dem Server wird `X-Signature` gegen den erwarteten Digest mittels `crypto.timingSafeEqual` verglichen.

---

#### Konkretes Rechenbeispiel (Node.js)

```javascript
import { computeRequestSignature } from '@hc/shared'; // oder eigene Implementierung

const timestamp = String(Math.floor(Date.now() / 1000));
const nonce = '9f8e7d6c5b4a3210fedcba';
const method = 'POST';
const path = '/api/roblox/v1/projects/prj_0123456789ab/detections';
const body = { serverId: 'srv-1', userId: '42', category: 'speedhack', confidence: 0.9 };

// 1. canonicalizeJson(body):
//    {"category":"speedhack","confidence":0.9,"serverId":"srv-1","userId":"42"}
// 2. bodyHash = sha256(canonicalBody)
// 3. signingPayload = `${timestamp}.${nonce}.POST.${path}.${bodyHash}`
// 4. signature = hmac_sha256(signingSecret, signingPayload)
const signature = computeRequestSignature(signingSecret, {
  timestamp,
  nonce,
  method,
  path,
  body,
});
```

#### Hinweis für Roblox Luau (`HttpService`)
Roblox bietet nativ kein eingebautes `HMAC-SHA256` in `HttpService`, daher ist `config.security.requireSignature` standardmäßig `false` (`X-Project-Id` + `X-Api-Key` + `X-Timestamp` + `X-Nonce` über TLS/HTTPS sind aktiv). Wenn maximale Request-Integrität erzwungen werden soll (`requireSignature = true`), muss im serverseitigen Roblox-Modul eine reine Luau-SHA-256-/HMAC-SHA256-Implementierung inkl. rekursivem JSON-Key-Sort eingesetzt und das `hcs_...` Secret ausschließlich in `ServerScriptService`/`ServerStorage` gehalten werden.
