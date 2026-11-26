Für deinen bestehenden Headcraft-Server brauchen wir zunächst einen eigenen Backend-Bereich für **Headcraft Roblox Connection**. Dieser läuft neben deiner bestehenden Website, deinen APIs und deinem Discord-Bot, ohne deren Funktionalität zu beeinträchtigen.

Hier ist der separate Prompt für Claude Code / Antigravity.

# HEADCRAFT ROBLOX CONNECTION – BACKEND INFRASTRUCTURE & API DEVELOPMENT

## 1. Deine Rolle

Du bist ein Senior Full-Stack Engineer, Backend Architect, DevOps Engineer und Security Engineer.

Deine Aufgabe ist es, auf meinem bereits existierenden Headcraft-Server eine vollständige Backend-Infrastruktur für das neue Produkt **Headcraft Roblox Connection** aufzubauen.

WICHTIG:\
Auf diesem Server laufen bereits:

- Eine bestehende Headcraft-Website.
- Mehrere APIs.
- Ein bestehender Full-Stack Discord-Bot.
- Weitere Node.js-Anwendungen und Services.
- Bereits konfigurierte Domains und Cloudflare-Tunnel.

Du arbeitest innerhalb der vorhandenen Infrastruktur.

**Du darfst bestehende Anwendungen, APIs, Domains, Datenbanken, Ports, PM2-Prozesse oder Systemdienste nicht beschädigen, überschreiben oder ungefragt neu konfigurieren.**

Untersuche zuerst das gesamte vorhandene Projekt und entwickle darauf aufbauend die neue Infrastruktur.

---

# 2. BESTANDSAUFNAHME

Bevor du irgendetwas veränderst:

Untersuche:

- Betriebssystem und Serverressourcen.
- Verzeichnisstruktur.
- Bestehende Node.js-Version.
- Package Manager.
- Vorhandene Backend-Architektur.
- Bestehende API-Routen.
- Datenbankstruktur.
- PM2-Prozesse.
- Systemd-Services.
- Nginx- oder andere Reverse-Proxy-Konfigurationen.
- Cloudflare Tunnel.
- DNS und Subdomains.
- Bestehenden Discord-Bot.
- Bestehende Authentifizierung.
- Vorhandene Logging-Systeme.

Erstelle einen vollständigen Bestandsbericht.

Erstelle anschließend einen Implementierungsplan.

Keine bestehenden Dateien löschen oder ersetzen.

---

# 3. NEUE BACKEND-ARCHITEKTUR

Erstelle einen eigenständigen Backend-Bereich:

**Headcraft Roblox Connection**

Die Infrastruktur soll folgende Bereiche besitzen:

- Roblox API
- Authentication Service
- Project Management
- Anti-Cheat Backend
- Moderation Backend
- Player Management
- Permissions Backend
- Discord Integration
- Event Processing
- Logging
- Update Management
- Dashboard API

Die einzelnen Module müssen unabhängig erweiterbar sein.

Verwende möglichst die bereits vorhandenen Technologien und Abhängigkeiten des Servers.

Bevorzuge Node.js, TypeScript, Express oder die bereits bestehende Backend-Architektur.

Keine unnötigen parallelen Frameworks installieren.

---

# 4. API-SYSTEM

Entwickle eine professionelle REST-API.

Vorgesehene API-Struktur:

/api/roblox/v1/auth\
/api/roblox/v1/projects\
/api/roblox/v1/projects/:projectId\
/api/roblox/v1/projects/:projectId/servers\
/api/roblox/v1/projects/:projectId/players\
/api/roblox/v1/projects/:projectId/moderation\
/api/roblox/v1/projects/:projectId/bans\
/api/roblox/v1/projects/:projectId/warnings\
/api/roblox/v1/projects/:projectId/detections\
/api/roblox/v1/projects/:projectId/logs\
/api/roblox/v1/projects/:projectId/permissions\
/api/roblox/v1/projects/:projectId/config\
/api/roblox/v1/projects/:projectId/version

Diese Routen sind ein Zielbild. Prüfe die vorhandene API-Struktur und passe die tatsächliche Implementierung sinnvoll daran an.

## Authentication

Implementiere:

- Individuelle API-Keys pro Projekt.
- Sichere Key-Generierung.
- Sichere Speicherung von API-Key-Hashes.
- Key-Rotation.
- Key-Widerruf.
- Projektzuordnung.
- Request-Authentifizierung.
- Rate Limiting.
- Request Validation.
- Audit Logging.

API-Keys dürfen niemals im Klartext in Logs erscheinen.

Verwende keine globalen API-Keys für sämtliche Kunden.

## Roblox Requests

Roblox-Server müssen sich über HTTPS authentifizieren können.

Unterstütze:

- Projektidentifikation.
- Request-Signaturen oder geeignete serverseitige Authentifizierung.
- Replay-Schutz.
- Zeitstempelvalidierung.
- Idempotency Keys für geeignete Schreiboperationen.
- Request Limits.
- Fehlercodes.
- Versionierung.

Berücksichtige Roblox HttpService und dessen technische Einschränkungen.

---

# 5. PROJECT MANAGEMENT

Jeder Kunde kann mehrere Roblox-Projekte verwalten.

Ein Projekt enthält:

- Project ID
- Project Name
- Owner
- Roblox Universe ID
- Roblox Place IDs
- Discord Guild ID
- API Credentials
- Configuration
- Installed Version
- Created At
- Updated At
- Status

Wichtig:

Alle Kundendaten müssen strikt voneinander getrennt sein.

Implementiere serverseitige Zugriffskontrollen, damit Projekt A niemals Daten von Projekt B abrufen kann.

---

# 6. ANTI-CHEAT BACKEND

Entwickle die Backend-Infrastruktur für das spätere Headcraft Anti-Cheat.

Speichere:

- Detection Events
- Detection Category
- Severity
- Risk Score
- Player User ID
- Player Name
- Roblox Server ID
- Project ID
- Timestamp
- Detection Metadata
- Resulting Action

Implementiere:

- Detection Ingestion
- Event Validation
- Event Deduplication
- Risk Score Management
- Detection History
- Realtime Event Distribution
- Configurable Detection Policies

Wichtig: Das Backend darf nicht blind Client-Meldungen vertrauen. Detection Events müssen validiert und sinnvoll eingeordnet werden.

---

# 7. MODERATION BACKEND

Entwickle ein vollständiges Moderationssystem.

Unterstützte Aktionen:

- Warn
- Kick
- Ban
- Temporary Ban
- Permanent Ban
- Unban
- Mute
- Unmute

Jeder Moderationseintrag benötigt:

- Unique ID
- Project ID
- Player User ID
- Player Name
- Moderator ID
- Action
- Reason
- Duration
- Created At
- Expiration
- Status

Unterstütze globale und projektspezifische Moderationshistorien, wobei die Projektgrenzen strikt eingehalten werden.

---

# 8. DISCORD BOT INTEGRATION

Mein Discord-Bot existiert bereits und besitzt ein funktionierendes Server-Setup-System.

Erstelle keine zweite unabhängige Bot-Anwendung, wenn die bestehenden Funktionen erweitert werden können.

Integriere Headcraft Roblox Connection in den vorhandenen Bot.

## Neue Commands

### /buildserver

Dieses bestehende System soll erweitert werden.

Es soll einen professionellen Discord-Server für Headcraft Roblox Connection einrichten.

Erstelle beziehungsweise konfiguriere:

- Kategorien
- Textkanäle
- Voicekanäle
- Rollen
- Berechtigungen
- Moderationskanäle
- Anti-Cheat-Logs
- Roblox-Server-Logs
- Admin-Bereiche
- Support-Bereiche

Vorhandene Kundenkanäle und Rollen dürfen nicht ungefragt gelöscht werden.

### /setuproblox

Dieser Command startet den Roblox-Verbindungsprozess.

Ablauf:

1. Überprüfe, ob der Nutzer die erforderlichen Discord-Berechtigungen besitzt.
2. Ermittle die Discord Guild ID.
3. Erstelle oder wähle ein Headcraft-Projekt.
4. Verknüpfe das Projekt mit dem Discord-Server.
5. Generiere einen individuellen API-Key.
6. Zeige den API-Key nur dem autorisierten Nutzer in einer ephemeren Antwort.
7. Zeige die notwendigen Roblox Studio Installationsschritte.
8. Speichere die Projektverbindung sicher.
9. Protokolliere die Einrichtung.

API-Keys dürfen nicht in öffentlichen Discord-Kanälen erscheinen.

Zusätzliche Commands:

- /roblox status
- /roblox projects
- /roblox rotatekey
- /roblox revoke
- /roblox config
- /roblox stats
- /roblox detections

Verwende das bereits vorhandene Command-System und dessen Konventionen.

---

# 9. WEBSITE UND DASHBOARD API

Bereite die Backend-APIs für ein späteres Webdashboard vor.

Benötigte Bereiche:

- Dashboard Overview
- Roblox Projects
- Player Management
- Moderation
- Anti-Cheat
- Detection History
- Server Monitoring
- Discord Integration
- API Keys
- Permissions
- Configuration
- Update Management

Das Dashboard soll später über meine bestehende Headcraft-Website erreichbar sein.

Entwickle zunächst die Backend-Endpunkte und Datenmodelle.

Baue keine zweite Website, wenn sich das sinnvoll in die bestehende Website integrieren lässt.

---

# 10. EVENT SYSTEM

Entwickle ein zentrales Event-System.

Es soll folgende Events verarbeiten:

- PlayerJoined
- PlayerLeft
- PlayerBanned
- PlayerWarned
- PlayerKicked
- PlayerDetected
- AntiCheatTriggered
- ServerStarted
- ServerShutdown
- ConfigurationUpdated
- ProjectConnected

Unterstütze:

- Event Validation
- Queue Processing
- Retry Mechanism
- Duplicate Protection
- Event History
- Fehlerbehandlung

Discord-Benachrichtigungen dürfen die Verarbeitung der eigentlichen Roblox-Requests nicht blockieren.

---

# 11. UPDATE MANAGEMENT

Bereite ein zentrales Update-System vor.

Verwalte:

- Framework Version
- Installer Version
- Module Versions
- Release Notes
- Compatibility
- Update Status

Das Roblox-System soll später seine Version überprüfen und Updates abrufen können.

Keine automatischen Updates ohne Versionsprüfung und Integritätskontrolle.

---

# 12. INFRASTRUKTUR UND DEPLOYMENT

Das Backend muss parallel zu meinen bestehenden Anwendungen laufen.

Beachte:

- Vorhandene Ports.
- PM2-Konfiguration.
- Bestehende Umgebungsvariablen.
- Cloudflare Tunnel.
- Vorhandene Reverse Proxies.
- Datenbankverbindungen.
- Systemressourcen.

Erstelle einen eigenen Service beziehungsweise integriere das Backend sauber in die bestehende Architektur.

Verwende keine unnötigen öffentlich erreichbaren Ports.

Bevorzuge die bestehende Domainstruktur, beispielsweise:

api.headcraft.cloud/roblox/

Falls diese Route bereits belegt ist, finde eine konfliktfreie Alternative.

---

# 13. SECURITY AUDIT

Führe vor Abschluss einen Security Audit durch.

Prüfe:

- API-Key-Sicherheit
- Authentication
- Authorization
- Cross-Project Access
- Discord Command Permissions
- SQL Injection
- Request Validation
- Rate Limiting
- Replay Attacks
- Secret Exposure
- Log Sanitization
- Data Isolation
- Error Handling

Erstelle einen Bericht mit gefundenen Problemen und deren Behebung.

---

# 14. ABSCHLUSSKRITERIEN

Das Projekt ist erst abgeschlossen, wenn:

1. Das Backend tatsächlich läuft.
2. Die API erreichbar und getestet ist.
3. Projektverwaltung funktioniert.
4. API-Key-Generierung funktioniert.
5. API-Key-Authentifizierung funktioniert.
6. Discord-Integration funktioniert.
7. /setuproblox funktioniert.
8. Die Datenbankmigrationen funktionieren.
9. Projekttrennung getestet wurde.
10. Die bestehenden Anwendungen weiterhin funktionieren.
11. Logging und Fehlerbehandlung funktionieren.
12. Eine vollständige Dokumentation vorhanden ist.

## ARBEITSWEISE

Arbeite direkt im bestehenden Serverprojekt.

Nutze vorhandene Dateien und erweitere sie, statt unnötig alles neu zu schreiben.

Arbeite in kleinen, überprüfbaren Schritten.

Erstelle zuerst den Bestandsbericht und Implementierungsplan. Danach beginne mit der tatsächlichen Implementierung.

Keine Fake-Endpoints, keine Mock-Erfolge und keine Platzhalterfunktionen im fertigen Produkt.

Am Ende liefere:

- Geänderte Dateien
- Neue Dateien
- Datenbankänderungen
- Neue API-Endpunkte
- Neue Discord-Commands
- PM2-/Systemd-Änderungen
- Testergebnisse
- Security-Audit
- Installations- und Betriebsdokumentation

**Ziel: Eine produktionsfähige Headcraft Roblox Connection Backend-Infrastruktur, die sich nahtlos in meinen vorhandenen Headcraft-Server integriert.**

## **Zielstruktur auf deinem Server**

Die tatsächlichen Verzeichnisse soll der Agent anhand deiner bestehenden Installation bestimmen. Als logisches Zielbild:

```
headcraft/
├── website/                 # Bestehende Website
├── apis/                    # Bestehende APIs
├── discord-bot/             # Bestehender Discord-Bot
└── roblox-connection/
    ├── api/
    ├── auth/
    ├── projects/
    ├── anticheat/
    ├── moderation/
    ├── permissions/
    ├── events/
    ├── updates/
    ├── database/
    ├── discord/
    ├── middleware/
    └── docs/
```

**Wichtig:** Das ist eine logische Struktur, keine Anweisung, deine vorhandenen Ordner umzubenennen.

Die erste Ausbaustufe soll ausschließlich Backend, API, Datenbank und Discord-Bot-Integration umfassen. Das Roblox Studio Modul und die Ingame-GUIs kommen danach.