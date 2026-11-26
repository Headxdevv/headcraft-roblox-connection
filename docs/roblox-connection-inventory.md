# Headcraft Roblox Connection — Server-Bestandsbericht (Phase 0)

> Erstellt am: 2026-11-26  
> Scope: Reine Bestandsaufnahme (Read-Only) gemäß Abschnitt 1.2 von `FUNKTION_PROMPT.md`.  
> Sicherheitshinweis: Dieser Bericht enthält bewusst **keine** Secrets, Tokens, Passwörter oder API-Keys.

---

## 1. Betriebssystem & Serverressourcen

| Komponente | Beobachteter Wert |
| --- | --- |
| **Hostname** | `headserver` |
| **Betriebssystem** | Ubuntu `26.04.1 LTS` (`Resolute Raccoon`) |
| **Kernel** | `Linux 7.0.0-44-generic` (`x86_64`) |
| **CPU** | 4 Kerne (`nproc = 4`) |
| **Arbeitsspeicher (RAM)** | `14 Gi` gesamt, `9.7 Gi` belegt, `5.3 Gi` verfügbar |
| **Swap** | `6.0 Gi` gesamt, `279 Mi` belegt, `5.7 Gi` frei |
| **Dateisystem (`/`)** | `/dev/mapper/ubuntu--vg-ubuntu--lv`, `456G` gesamt, `338G` belegt (`78%`), `99G` frei |

---

## 2. Laufzeitumgebung & Paketmanager

- **Node.js:** `v26.1.0`
- **npm:** `11.13.0`
- **Monorepo (`services/headcraft-bot/package.json`):**
  - `"private": true`
  - `"engines": { "node": ">=20" }`
  - **npm Workspaces:** `packages/shared`, `packages/bot`, `packages/api`, `web`
  - **Modulsystem:** ESM (`"type": "module"`) in `packages/shared`, `packages/api`, `packages/bot`

---

## 3. Verzeichnisstruktur

### 3.1 Haupt-Workspace (`/home/luca/server`)

- `server/server.js` — Hauptserver & zentraler Reverse-Proxy (`headserver`, Port `9669`)
- `services/proxy/server.js` — Zusätzlicher Reverse-Proxy (`proxy`, Port `80`)
- `services/headcraft-bot/` — Bestehendes SaaS-Monorepo (`hc-bot`, `hc-api`, `hc-web`, `hc-stream`)
- `services/{betterdiscord,destroy-the-city-bot,error-server,german-micup,honeypot,idle-server,jellyfin-theme-sync,meal-planner,shop}/` — Weitere laufende Dienste
- Bestehende Roblox-Projekte (unberührt lassen):
  - `roblox-payout-bot/` (FastAPI/Python, Port `5000`, Systemd `roblox-payout.service`)
  - `roblox-pass-verify/` (TypeScript/Express + PostgreSQL `pg`, Vitest)
  - `roblox-dev-produc-creator/` (Python CLI + `.venv` für Developer Products)
- `ecosystem.config.js` — Produktive PM2-Prozesskonfiguration
- `logs/` — Zentrale PM2- und Zugriffs-Logs

### 3.2 `services/headcraft-bot/`

- `packages/shared/` (`@hc/shared`):
  - `db.js` (`connectDB`, `mongoose`)
  - `crypto.js` (`encrypt`, `decrypt` per AES-256-GCM mit `TOKEN_ENC_KEY`)
  - `models/` (28 bestehende Mongoose-Schemas + `index.js`)
- `packages/api/` (`@hc/api`, Port `9676`):
  - `index.js` — HTTP + WebSocket Server
  - `src/app.js` — Express-App (`trust proxy = 1`, CORS, IP-Rate-Limiter `120 req/min`)
  - `src/auth/` — `discord.js`, `jwt.js` (`requireAuth`, `requireGuildAdmin`, `requireOwner`, `requireInternal`), `owner.js` (`BOT_OWNER_IDS`)
  - `src/routes/` — `auth.js`, `guilds.js`, `modules.js`, `setup.js`, `logs.js`, `stats.js`, `verify.js`, `applications.js`, `remote.js`, `publicStatus.js`, `streamChat.js`
  - `src/botClient.js` — Interne HTTP-Kommunikation zu `hc-bot` (`127.0.0.1:9677` via `x-internal-key`)
  - `src/ws.js` & `src/events.js` — WebSocket Live-Sync (`/ws?token=<JWT>`)
  - `src/rateLimit.js` — In-Memory Fixed-Window Rate-Limiter
- `packages/bot/`:
  - `index.js` — Discord.js Client + `ModuleLoader` + `internalServer`
  - `src/moduleLoader.js` — Lädt Module aus `modules/*` inkl. Hot-Reload außerhalb von `production`
  - `src/commands/` — Core-Commands (`setup.js`, `decommission.js`, `font.js`, `general.js`, `extra.js`, `language.js`, `role.js`)
  - `src/deployCommands.js` — Registriert Slash-Commands über Discord REST v10 (`DEV_GUILD_ID` oder global)
  - `src/internalServer.js` — Privater Express-Server auf `127.0.0.1:9677` (geschützt über `INTERNAL_API_KEY` im Header `x-internal-key`, Timing-Safe-Vergleich)
  - `modules/` — 41 Module, darunter `modules/serverbuilder/index.js` (`/buildserver`, immer aktiv via `ALWAYS_ON_MODULES`)
- `web/`:
  - Next.js Dashboard (`hc-web`, Port `9678`, `basePath: '/headcraft-bot'`)
  - `web/lib/api.js`, `web/lib/modules.js`, `web/lib/remote.js`, `web/lib/ws.js`

---

## 4. Datenbankstruktur (MongoDB)

- **Engine:** MongoDB `v8.0.38` auf `127.0.0.1:27017`
- **ODM:** Mongoose `^8.9.5` (`mongoose.set('strictQuery', true)`)
- **Vorhandene Datenbanken:** `admin`, `config`, `headcraft_bot`, `local`
- **Bestehende Collections in `headcraft_bot` (28):** `afks`, `applications`, `autoposts`, `autoresponses`, `countings`, `countusers`, `discordusers`, `feeds`, `giveaways`, `guilds`, `highlights`, `invitejoins`, `invitestats`, `logs`, `members`, `modcases`, `modmails`, `panels`, `reactionroles`, `reminders`, `starentries`, `suggestions`, `tags`, `temproles`, `tempvoices`, `tickets`, `translations`, `verifysessions`.
- **Modell-Konventionen:**
  - ESM-Imports (`import { mongoose } from '../db.js'`)
  - Modell-Export über `mongoose.models.X || mongoose.model('X', XSchema)`
  - `{ timestamps: true, minimize: false }` für gemischte Config-Objekte
  - TTL-Indizes über `{ expireAt: 1 }, { expireAfterSeconds: 0 }` (siehe `VerifySession.js`)
  - Fortlaufende Fallnummern pro Scope über `nextCaseNumber(...)` (siehe `ModCase.js`)

---

## 5. PM2-Prozesse, Systemd-Dienste & Ports

### 5.1 Aktive PM2-Prozesse (`pm2 list`)

Alle 17 Apps sind `online` (+ Modul `pm2-logrotate`):

| PM2 Name | Skript / Einstiegspunkt | Port / Rolle |
| --- | --- | --- |
| `proxy` | `services/proxy/server.js` | `80` (Reverse-Proxy) |
| `headserver` | `server/server.js` | `9669` (Hauptserver & Proxy) |
| `meal-planner` | `services/meal-planner/server.js` | `9670` |
| `idle-server` | `services/idle-server/server.js` | `9671` |
| `betterdiscord` | `services/betterdiscord/server.js` | `9672` |
| `error-server` | `services/error-server/server.js` | `9668` |
| `german-micup` | `services/german-micup/server.js` | `9675` |
| `hc-api` | `services/headcraft-bot/packages/api/index.js` | `9676` (API + WS) |
| `hc-bot` | `services/headcraft-bot/packages/bot/index.js` | `9677` (`127.0.0.1` Internal Bot API) |
| `hc-web` | `next start -p 9678` | `9678` (Next.js Dashboard) |
| `hc-stream` | `scripts/stream.sh` | Stream-Worker |
| `shop` | `services/shop/index.js` | `9680` |
| `bloxbet-web` | `bloxbet/server.js` | `9681` |
| `provably-fair-web` | `provably-fair/dist/backend/server.js` | `9682` |
| `honeypot` | `services/honeypot/server.js` | `9683` |
| `destroy-city-bot` | `services/destroy-the-city-bot/dist/index.js` | Bot-Prozess |
| `jellyfin-theme-sync` | `services/jellyfin-theme-sync/index.js` | Sync-Worker |
| `cloudflared-tunnel` | `/usr/local/bin/cloudflared` | Cloudflare Tunnel Daemon |

### 5.2 Relevante Systemd-Services

- `mongod.service` (MongoDB auf `127.0.0.1:27017`)
- `cloudflared.service`
- `roblox-payout.service` (`uvicorn main:app --host 0.0.0.0 --port 5000`, User `luca`)
- `apache2.service`, `docker.service`, `pm2-root.service`, `pm2-luca.service`, `snap.nextcloud.apache.service`

### 5.3 Reverse-Proxy & Cloudflare Tunnel (`/etc/cloudflared/config.yml`)

- **Cloudflare Ingress:**
  - `headcraft.cloud`, `www.headcraft.cloud`, `*.headcraft.cloud` → `http://127.0.0.1:9669` (`headserver`)
  - `bd.headcraft.cloud` → `http://127.0.0.1:9672`
  - `nextcloud.headcraft.cloud` → `http://127.0.0.1:80`
  - `bloxbet.headcraft.cloud` → `http://127.0.0.1:9681`
  - `shop.headcraft.cloud`, `httppsychonsploid.cc`, `www.httppsychonsploid.cc` → `http://127.0.0.1:9680`
- **Nginx (`/etc/nginx/sites-available/headserver`):** Lauscht auf `127.0.0.1:9671`, bedient `/roundcube/` über PHP-FPM und proxyt `/` an `127.0.0.1:9669` (Backup `9668`).
- **`server/server.js` (Port `9669`):**
  - `/headcraft-bot/api/*` → `http://127.0.0.1:9676/api/*` (Prefix `/headcraft-bot` entfernt, `/api` bleibt erhalten; **wichtige Beobachtung:** `applyCommonHardening()` parst JSON bereits vor dem Proxy-Forwarding, `hcWriteBody` serialisiert `req.body` per `JSON.stringify(req.body)` neu).
  - `/headcraft-bot/ws` → `ws://127.0.0.1:9676/ws`
  - `/headcraft-bot/*` → `http://127.0.0.1:9678/headcraft-bot/*`
  - `/roblox-payout/*` → `http://127.0.0.1:5000/*`
- **`services/proxy/server.js` (Port `80`):** Proxyt `/jellyfin`, `/shop`, `/panel`, `/bloxbet`, `/provably-fair`, `/roblox-payout`.

---

## 6. Bestehende Authentifizierung & Logging

- **Dashboard-Authentifizierung:** Discord OAuth2 → signierter JWT (`7d`, `JWT_SECRET`), geprüft via `requireAuth` (`Authorization: Bearer <token>` oder `?token=`), Guild-Autorisierung über `requireGuildAdmin` (`req.user.adminGuildIds` oder `BOT_OWNER_IDS` via `isOwner`).
- **Bot ↔ API Kommunikation:** Privates Shared Secret `INTERNAL_API_KEY` im Header `x-internal-key` (Timing-Safe-Check).
- **Logging:**
  - Strukturiertes Discord/Audit-Log in MongoDB (`Log` Model, `writeLog()`).
  - Konsolen-Logger in `packages/bot/src/lib/logger.js` (ISO-Timestamp + Level), erfasst durch PM2 unter `/home/luca/server/logs/hc_*.log`.
- **Umgebungsvariablen-Vorlage (`services/headcraft-bot/.env.example`):** `MONGO_URI`, `API_PORT=9676`, `INTERNAL_BOT_PORT=9677`, `INTERNAL_BOT_URL=http://127.0.0.1:9677`, `WEB_PORT=9678`, `PUBLIC_BASE_PATH=/headcraft-bot`, `PUBLIC_BASE_URL=https://headcraft.cloud/headcraft-bot`, `JWT_SECRET`, `TOKEN_ENC_KEY`, `INTERNAL_API_KEY`, `BOT_OWNER_IDS`, `DASHBOARD_ORIGIN`.

---

## 7. Architektur-Schlussfolgerungen für Headcraft Roblox Connection

1. **Keine neuen offenen Ports erforderlich:** Die Montage unter `packages/api` (`/api/roblox/v1/*`, Port `9676`) ist über den bestehenden Proxy in `server/server.js` unmittelbar unter `https://headcraft.cloud/headcraft-bot/api/roblox/v1/*` erreichbar.
2. **Optionales Host-Routing `api.headcraft.cloud/roblox/v1/*`:** Da `*.headcraft.cloud` in Cloudflare bereits auf `127.0.0.1:9669` zeigt, kann bei Bedarf später ein rückwärtskompatibler Host-Match in `server/server.js` ergänzt werden, ohne bestehende Pfade anzutasten.
3. **Proxy-kompatible HMAC-Signierung:** Weil `server/server.js` JSON-Bodies vor dem Weiterleiten parst und via `JSON.stringify` neu serialisiert, muss `X-Signature` auf **kanonisiertem JSON** (rekursiv sortierte Keys) statt auf rohen Bytes basieren.
4. **Bestehende Roblox-Dienste bleiben unberührt:** `roblox-payout-bot` (`/roblox-payout`), `roblox-pass-verify` und `roblox-dev-produc-creator` werden weder verändert noch neu gestartet.
