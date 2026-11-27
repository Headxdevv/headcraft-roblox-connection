--[[
Headcraft Roblox Connection – Installation

1. Automatische Einrichtung: einfach einen Playtest starten (oder veröffentlichen und beitreten).
   Der HeadcraftInstaller im Paket verschiebt die Ordner beim Serverstart selbst an ihren Zielort,
   startet das Framework und entfernt danach die leere Hülle aus dem Workspace. Nichts ziehen nötig.
   (Von Hand geht es weiterhin: die drei Ordner nach ServerScriptService / ReplicatedStorage /
    StarterPlayerScripts ziehen; der Installer fasst dann nichts an.)

2. Game Settings › Security › „Allow HTTP Requests“ aktivieren (nur für die Backend-Anbindung nötig).

3. ServerScriptService › Headcraft › Configuration öffnen und ProjectId auf deine Headcraft-Projekt-ID setzen.
   Den API-Key NIE in ein Skript schreiben: im Creator Hub unter
   Experience › Secrets als „headcraft_api_key“ hinterlegen.

4. Ränge: ServerScriptService › Headcraft › Configuration › Ranks. Der Besitzer des Spiels ist automatisch Owner.

Bedienung im Spiel: F2 = Admin-Panel, F3 = Konsole (Tab vervollständigt, ↑/↓ wählt Vorschläge).
Ohne Backend läuft alles offline (Commands, Moderation, Anti-Cheat im Monitor-Modus).

Headcraft Premium (optional, der Spielbesitzer kauft je Funktion einen Gamepass, danach gilt sie im ganzen Spiel):
  Server Lock        249 Robux  lockserver, unlockserver
  Cross-Server       499 Robux  globalannounce, globalkick, serverlist
  Anti-Cheat Enforce 999 Robux  automatisches Warnen, Kicken und Bannen im Enforce-Modus
;premium zeigt den Stand, ;premium <Funktion> öffnet den Kauf. Alles andere bleibt kostenlos.
]]
return nil
