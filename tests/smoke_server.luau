-- Smoke-Test (Server-DataModel während eines Playtests): Framework-Status, Rang des ersten Spielers,
-- Warnungen/Fehler aus dem Log. Aufruf: python tools/studio_push.py --datamodel Server tests/smoke_server.luau
local HttpService = game:GetService("HttpService")
local hook = game:GetService("ServerScriptService"):WaitForChild("Headcraft"):WaitForChild("HeadcraftDebug", 15)
if not hook then
	return "FEHLER: HeadcraftDebug nicht gefunden – Framework nicht gestartet"
end
task.wait(3)
local status = hook:Invoke("status")
local out = { "started=" .. tostring(status.started) .. " version=" .. tostring(status.version) }
local notOk = {}
for name, value in pairs(status.services) do
	if type(value) ~= "table" and value ~= "Ok" then
		table.insert(notOk, name .. "=" .. tostring(value))
	end
end
table.sort(notOk)
table.insert(out, "nicht Ok: " .. (#notOk > 0 and table.concat(notOk, ", ") or "-"))
local player = game:GetService("Players"):GetPlayers()[1]
if player then
	local rank = hook:Invoke("service", { name = "PermissionService", method = "GetRank", args = { player.UserId } })
	table.insert(out, "Rang " .. player.Name .. ": " .. tostring(rank.ok and rank.results[1] and rank.results[1].Name))
end
local seen = {}
for _, entry in ipairs(hook:Invoke("logs", { limit = 500 })) do
	if entry.level == "Warn" or entry.level == "Error" then
		local line = string.format("[%s/%s] %s: %s %s", entry.category, entry.level, entry.tag, entry.message,
			entry.data and string.sub(HttpService:JSONEncode(entry.data), 1, 300) or "")
		if not seen[line] then
			seen[line] = true
			table.insert(out, line)
		end
	end
end
return table.concat(out, "\n")
