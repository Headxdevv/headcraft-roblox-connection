"""Erzeugt Luau-Skripte, die das Framework als veröffentlichbares Paket in Workspace.HeadcraftConnection bauen.

Das Paket entsteht ausschließlich aus src/ (Standardkonfiguration ohne Projekt-ID, API-Key oder Signing-Secret),
nicht aus der installierten Studio-Kopie. Ausgabe: dist/package/NN.luau – der Reihe nach in Studio ausführen.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_installer import DIST, collect, long_string, read_version  # noqa: E402

OUT = DIST / "package"
CHUNK_BYTES = 200_000
STAGING = "_HeadcraftPackageStaging"
SECRET_PATTERNS = [re.compile(p) for p in (r"hcr_[0-9a-f]{6,}", r"hcs_[0-9a-f]{6,}", r"prj_[0-9a-f]{6,}")]

README = """--[[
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
"""

PRELUDE = f"""--!nonstrict
local ServerStorage = game:GetService("ServerStorage")
local staging = ServerStorage:FindFirstChild("{STAGING}")
assert(staging, "Paket-Staging fehlt – zuerst 01.luau ausführen")
local function add(path, className, source)
	local segments = string.split(path, "/")
	local cur = staging
	for i = 1, #segments - 1 do
		local nxt = cur:FindFirstChild(segments[i])
		if not nxt then
			nxt = Instance.new("Folder"); nxt.Name = segments[i]; nxt.Parent = cur
		end
		cur = nxt
	end
	local name = segments[#segments]
	local existing = cur:FindFirstChild(name)
	if existing and existing.ClassName ~= className then
		local inst = Instance.new(className); inst.Name = name
		for _, c in ipairs(existing:GetChildren()) do c.Parent = inst end
		existing:Destroy(); inst.Parent = cur; existing = inst
	end
	local inst = existing or Instance.new(className)
	inst.Name = name
	inst.Source = source
	inst.Parent = cur
end
"""

START = f"""--!nonstrict
local ServerStorage = game:GetService("ServerStorage")
local old = ServerStorage:FindFirstChild("{STAGING}")
if old then old:Destroy() end
local staging = Instance.new("Folder")
staging.Name = "{STAGING}"
staging.Parent = ServerStorage
return "Staging angelegt"
"""

FINISH = """--!nonstrict
local ServerStorage = game:GetService("ServerStorage")
local staging = ServerStorage:FindFirstChild("%(staging)s")
assert(staging, "Paket-Staging fehlt")
local sss = staging.ServerScriptService.Headcraft
sss:SetAttribute("HeadcraftVersion", "%(version)s")
local rs = staging.ReplicatedStorage.Headcraft
local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
for _, spec in ipairs({ { "Command", "RemoteFunction" }, { "Request", "RemoteFunction" }, { "Autocomplete", "RemoteFunction" },
	{ "Push", "RemoteEvent" }, { "ClientReport", "RemoteEvent" } }) do
	local r = Instance.new(spec[2]); r.Name = spec[1]; r.Parent = remotes
end
remotes.Parent = rs
local readme = Instance.new("ModuleScript")
readme.Name = "README"
readme.Source = %(readme)s
readme.Parent = staging
staging:SetAttribute("HeadcraftVersion", "%(version)s")

local old = workspace:FindFirstChild("HeadcraftConnection")
if old then old:Destroy() end
staging.Name = "HeadcraftConnection"
staging.Parent = workspace

local scripts, total = 0, 0
for _, d in ipairs(staging:GetDescendants()) do
	total += 1
	if d:IsA("LuaSourceContainer") then scripts += 1 end
end
return string.format("Workspace.HeadcraftConnection gebaut: %%d Skripte, %%d Instanzen", scripts, total)
"""


def main() -> None:
    entries = collect()
    for e in entries:
        for pattern in SECRET_PATTERNS:
            if pattern.search(e["source"]):
                raise SystemExit(f"Abbruch: mögliches Secret in {e['path']} ({pattern.pattern})")
    version = read_version()
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob("*.luau"):
        old.unlink()

    chunks: list[str] = [START]
    current = PRELUDE
    for e in entries:
        call = f'add({json_str(e["path"])}, {json_str(e["class"])}, {long_string(e["source"])})\n'
        if len(current) + len(call) > CHUNK_BYTES and current != PRELUDE:
            chunks.append(current + 'return "ok"\n')
            current = PRELUDE
        current += call
    chunks.append(current + 'return "ok"\n')
    chunks.append(FINISH % {"staging": STAGING, "version": version, "readme": long_string(README)})

    for i, text in enumerate(chunks, 1):
        (OUT / f"{i:02d}.luau").write_text(text, encoding="utf-8", newline="\n")
    print(f"{len(chunks)} Chunks, {len(entries)} Dateien, Version {version} -> {OUT}")


def json_str(s: str) -> str:
    import json
    return json.dumps(s)


if __name__ == "__main__":
    main()
