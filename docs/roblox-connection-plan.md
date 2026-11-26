# Headcraft Roblox Connection — Implementierungsplan

> Erstellt in Phase 0 auf Basis von `roblox-connection-inventory.md` und `FUNKTION_PROMPT.md`.  
> Ziel: Produktive Backend-, API-, Datenbank-, Discord-Bot- und Dashboard-Client-Infrastruktur für **Headcraft Roblox Connection** ohne Beeinträchtigung laufender Services.

---

## 1. Architektur- & Technologie-Entscheidung

- **Backend-Host:** Integration als eigenständiger Bereich in `services/headcraft-bot/packages/api` (`@hc/api`, Port `9676`) unter dem Prefix `/api/roblox/v1`.
- **Datenbank:** Bestehende MongoDB-Instanz (`headcraft_bot`) über `@hc/shared` (`Mongoose ^8.9.5`).
- **Discord-Integration:** Erweiterung des bestehenden Bots `@hc/bot` (kein zweiter Bot-Prozess) über `/buildserver`, `/setuproblox`, `/roblox ...` und private interne Endpunkte auf `127.0.0.1:9677`.
- **Dashboard-Vorbereitung:** Erweiterung von `services/headcraft-bot/web/lib/` um einen dedizierten Roblox-API-Client auf Basis bestehender JWT-Session-Authentifizierung (`hc_token`).
- **Öffentliche Erreichbarkeit:**
  - Sofort verfügbar über bestehende Proxy-Regel: `https://headcraft.cloud/headcraft-bot/api/roblox/v1/*` → `127.0.0.1:9676/api/roblox/v1/*`.
  - Optional (Phase 1, Agent D): Host-basiertes Routing für `https://api.headcraft.cloud/roblox/v1/*` in `server/server.js` (ohne Änderung bestehender Routen).

---

## 2. Datenmodelle (`packages/shared`) — Phase 0

Alle Schemas folgen dem Repository-Muster (ESM, `{ timestamps: true, minimize: false }`, strikte `projectId`-Indizes):

1. **`RobloxProject`**: Projekt-Stammdaten (`projectId`, `name`, `ownerId`, `guildId`, `universeId`, `placeIds`, `status`), gehashte API-Credentials (`apiKeyPrefix`, `apiKeySalt`, `apiKeyHash`), verschlüsseltes HMAC-Signing-Secret (`signingSecretEnc`), verknüpfte Discord-Channel-IDs, `installedVersion`, verschachtelte `config` (`security`, `antiCheat`, `moderation`, `events`) und `stats`.
2. **`RobloxServerSession`**: Aktive/historische Roblox-Gameserver (`projectId + serverId` unique, `placeId`, `status`, `playerCount`, `maxPlayers`, `metrics`, `startedAt`, `lastHeartbeat`, `endedAt`).
3. **`RobloxPlayer`**: Projektbezogene Spielerprofile (`projectId + userId` unique, `username`, `riskScore`, `riskLevel`, `flags`, `stats`, `activeBan`, `activeMute`, `firstSeen`, `lastSeen`).
4. **`RobloxDetection`**: Validierte Anti-Cheat-Detections (`detectionId`, `projectId`, `serverId`, `userId`, `category`, `severity`, `confidence`, `riskScore`, `dedupKey`, `dedupCount`, `validated`, `actionTaken`, `caseId`, `status`, `detectedAt`).
5. **`RobloxModerationCase`**: Vollständige Moderationshistorie (`caseId`, `caseNumber` fortlaufend pro `projectId` via `nextRobloxCaseNumber()`, `scope: 'project' | 'global'`, `action: warn|kick|ban|tempban|permban|unban|mute|unmute`, `reason`, `durationSec`, `expiresAt`, `status`).
6. **`RobloxPermission`**: Projektbezogene RBAC-Rollen und granulare Scopes (`projectId + subjectType + subjectId` unique, `role`, `permissions`).
7. **`RobloxEvent`**: Zentrale Event-Queue & Historie für alle 11 Events (`PlayerJoined`, `PlayerLeft`, `PlayerBanned`, `PlayerWarned`, `PlayerKicked`, `PlayerDetected`, `AntiCheatTriggered`, `ServerStarted`, `ServerShutdown`, `ConfigurationUpdated`, `ProjectConnected`) inkl. `idempotencyKey` (partial unique), `attempts`, `nextRetryAt` und `discordDispatched`.
8. **`RobloxRelease`**: Update-/Release-Manifest (`releaseId`, `channel`, `frameworkVersion`, `installerVersion`, `moduleVersions`, `checksum`, `compatibility`, `status`).
9. **`RobloxAuditLog`**: Sicherheits- und Betriebs-Audit-Log (ohne Klartext-Keys/Secrets).
10. **`RobloxNonce` & `RobloxIdempotency`**: TTL-indizierte MongoDB-Stores für Replay-Schutz (`X-Nonce`) und idempotente Schreiboperationen (`Idempotency-Key`).
11. **`packages/shared/robloxCrypto.js`**: Gemeinsame Helfer für sichere Key-Generierung (`hcr_<8hex>_<48hex>`), HMAC-SHA256-Key-Hashing mit Salt, `timingSafeEqual`-Verifikation, kanonische JSON-Signatur (`X-Signature`) und rekursive Log-Redaction (`redactSecrets`).

---

## 3. Sicherheitsarchitektur

- **Keine Klartext-API-Keys in DB oder Logs:** Gespeichert werden ausschließlich `apiKeyPrefix`, `apiKeySalt` und `apiKeyHash`. Klartext wird nur exakt einmal bei Erstellung/Rotation zurückgegeben (Discord: zwingend `ephemeral: true`).
- **Strikte Cross-Project-Isolation:** Jede Roblox-Server-Anfrage wird an genau ein `projectId` gebunden; Dashboard-Anfragen prüfen Besitz (`ownerId`), `guildId`-Adminrechte (`adminGuildIds`), Projekt-RBAC (`RobloxPermission`) oder Betreiber-Status (`isOwner`). Projekt A kann niemals Daten von Projekt B abrufen oder verändern.
- **Roblox `HttpService` Authentifizierung:**
  - Pflicht-Header: `X-Project-Id`, `X-Api-Key`, `X-Timestamp`, `X-Nonce`.
  - Optional/konfigurierbar (`config.security.requireSignature`): `X-Signature` als HMAC-SHA256 über `${timestamp}.${nonce}.${METHOD}.${path}.${sha256(canonicalJson(body))}`.
  - Replay-Schutz: Zeitfensterprüfung (`±timestampToleranceSec`, Standard `300s`) + einmaliges `X-Nonce` in `RobloxNonce` (10 min TTL).
  - Idempotenz: `Idempotency-Key` für Schreiboperationen via `RobloxIdempotency` (24h TTL, Schutz gegen Payload-Abweichung bei gleichem Key).
- **NoSQL-Injection-Schutz:** Striktes Parsing und Typ-Validierung aller Query-/Body-Felder (nur erwartete Strings, Zahlen, Booleans und Allowlist-Enums — keine unvalidierten `$`-Operatoren oder Objekte in Mongo-Queries).
- **Rate Limiting:** Kombiniertes IP- und projektbezogenes Rate-Limiting (`config.security.rateLimitPerMin`) mit `429` + `Retry-After`.
- **Non-blocking Discord-Dispatch:** Roblox-HTTP-Requests antworten sofort nach Persistenz/Queueing; Discord-Channel-Benachrichtigungen laufen asynchron über die Event-Queue → `POST /internal/roblox/notify`.

---

## 4. Umsetzungsphasen & Agenten-Aufteilung

| Phase | Agent | Aufgabenbereich | Schreibgrenze |
| --- | --- | --- | --- |
| **Phase 0** | **Agent A** | Bestandsaufnahme, Plan, Mongoose-Modelle, `robloxCrypto.js`, Contract | `packages/shared/**`, `docs/roblox-connection-{inventory,plan}.md`, Abschnitt 3 in `FUNKTION_PROMPT.md` |
| **Phase 1** | **Agent B** | REST-API `/api/roblox/v1/*`, Auth-Middleware, Anti-Cheat-Pipeline, Moderation, Events/Queue, Updates, Dashboard-Endpunkte | `packages/api/src/roblox/**`, `packages/api/src/routes/roblox*.js`, `packages/api/src/app.js` |
| **Phase 1** | **Agent C** | `/buildserver` (non-destructive Roblox-Preset), `/setuproblox`, `/roblox ...`, `internalServer.js` Handler | `packages/bot/**` |
| **Phase 1** | **Agent D** | Dashboard API-Client, konfliktfreie Proxy-/Tunnel-Dokumentation/Vorbereitung, Betriebsdoku | `web/lib/roblox*.js`, `docs/roblox-connection-ops.md`, ggf. rückwärtskompatibles Proxy-Routing |
| **Phase 2** | **Agent E** | Security Audit, Integrationstests, `node --check`, `web:build`, `bot:deploy`, kontrolliertes PM2-Reload & Live-Checks | `tests/**`, `docs/roblox-connection-security-audit.md`, Verifikation |

---

## 5. Verifikations- und Abschlusskriterien

1. Syntaxprüfung (`node --check`) aller neuen und geänderten JS-Dateien.
2. Automatisierte Tests für Auth, Key-Rotation/-Widerruf, Replay-Schutz, Idempotency, Cross-Project-Isolation, Anti-Cheat-Validierung/Deduplizierung, Moderation und Event-Queue.
3. Erfolgreicher `npm run web:build` und `npm run bot:deploy` (nach Abschluss aller Phase-1-Arbeiten durch Agent E).
4. Kontrollierter Reload von `hc-api`, `hc-bot`, `hc-web` ohne Störung laufender Dienste (`headserver`, `roblox-payout-bot`, etc.).
5. Live-HTTP-Verifikation der Endpunkte und Prüfung der PM2-Logs auf Abwesenheit von Secrets oder Fehlern.
