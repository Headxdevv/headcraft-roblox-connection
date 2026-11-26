# Headcraft Roblox Connection

Headcraft Roblox Connection ist ein modulares, server-autoritatives Admin-, Moderations- und Anti-Cheat-Framework für Roblox-Spiele. Es bringt eine Cmdr-ähnliche Konsole (F3) mit Autovervollständigung, Vorschlagsliste per Pfeiltasten und Tab-Ergänzung für Spieler, Dauern, Ränge und Rechte mit, dazu ein Admin-Panel (F2) mit acht Seiten. Über 35 Commands decken Kick, Ban/Tempban über die offizielle Roblox Ban API, Mute (blendet den Chat des Betroffenen aus), Warnungen, Teleport, Ränge und Rechte ab. Ein Rangsystem mit Vererbung, Gruppenrängen und Einzelrechten prüft jede Aktion auf dem Server. Der Anti-Cheat erkennt unter anderem Speed, Fly, Noclip, Teleport und Remote-Spam, startet im Monitor-Modus und sanktioniert erst nach Freigabe. Optional verbindet sich das Spiel per signierten HTTPS-Anfragen (HMAC-SHA256) mit dem Headcraft-Backend: Sessions, Heartbeats, Moderation, Detections, Remote-Commands aus dem Dashboard und Discord-Benachrichtigungen. Ohne Backend läuft alles offline.

## Installation

**Creator Store / Modell:** Das Paket `HeadcraftConnection` einfügen und die drei Ordner an ihren Zielort ziehen:

- `ServerScriptService/Headcraft` → ServerScriptService
- `ReplicatedStorage/Headcraft` → ReplicatedStorage
- `StarterPlayer/StarterPlayerScripts/HeadcraftClient` → StarterPlayer › StarterPlayerScripts

**Aus diesem Repo:** `dist/HeadcraftInstaller.luau` in der Studio-Befehlszeile ausführen. Der Installer ist versioniert und idempotent, sichert die vorhandene Installation und übernimmt die eigene Konfiguration bei Updates.

## Konfiguration

- `ServerScriptService › Headcraft › Configuration`: `ProjectId` setzen, Backend und Events konfigurieren.
- API-Key **nie** in ein Skript schreiben, sondern im Creator Hub unter Experience › Secrets als `headcraft_api_key` hinterlegen.
- Für die Backend-Anbindung Game Settings › Security › „Allow HTTP Requests“ aktivieren.
- Ränge in `Configuration › Ranks`. Der Besitzer des Spiels ist automatisch Owner.

## Entwicklung

- `src/` – Quellcode im Rojo-Layout
- `tools/build_installer.py` – erzeugt `dist/` (Installer und Teilstücke)
- `tools/build_package.py` – erzeugt `dist/package/` für das veröffentlichbare Workspace-Paket
- `tests/` – Command-Suite (128 Fälle), Smoke-Tests, Krypto-Testvektoren
- `docs/` – Integrationsvertrag und Backend-API
