--[[
Headcraft Roblox Connection – Installation

1. Die Ordner in diesem Paket an ihren Zielort ziehen:
     ServerScriptService/Headcraft            → ServerScriptService
     ReplicatedStorage/Headcraft              → ReplicatedStorage
     StarterPlayer/StarterPlayerScripts/HeadcraftClient → StarterPlayer › StarterPlayerScripts
   Danach diesen HeadcraftConnection-Ordner aus dem Workspace löschen.
   (Solange alles im Workspace liegt, startet nichts.)

2. Game Settings › Security › „Allow HTTP Requests“ aktivieren (nur für die Backend-Anbindung nötig).

3. ServerScriptService › Headcraft › Configuration öffnen und ProjectId auf deine Headcraft-Projekt-ID setzen.
   Den API-Key NIE in ein Skript schreiben: im Creator Hub unter
   Experience › Secrets als „headcraft_api_key“ hinterlegen.

4. Ränge: ServerScriptService › Headcraft › Configuration › Ranks. Der Besitzer des Spiels ist automatisch Owner.

Bedienung im Spiel: F2 = Admin-Panel, F3 = Konsole (Tab vervollständigt, ↑/↓ wählt Vorschläge).
Ohne Backend läuft alles offline (Commands, Moderation, Anti-Cheat im Monitor-Modus).
]]
return nil
