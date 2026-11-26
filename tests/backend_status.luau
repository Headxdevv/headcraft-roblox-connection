-- Backend-Diagnose (Server-DataModel während eines Playtests): Verbindungsstatus, Queues und alle
-- Log-Einträge der Backend-Services. Aufruf: python tools/studio_push.py --datamodel Server tests/backend_status.luau
local HttpService = game:GetService("HttpService")
local hook = game:GetService("ServerScriptService").Headcraft:WaitForChild("HeadcraftDebug", 15)
task.wait(tonumber(_G.HEADCRAFT_STATUS_WAIT) or 15)
local result = hook:Invoke("service", { name = "SyncManager", method = "GetStatus", args = {} })
local status = result.results and result.results[1] or {}
local out = {
	string.format("state=%s connected=%s lastErrorCode=%s", tostring(status.state), tostring(status.connected), tostring(status.lastErrorCode)),
	"lastError=" .. tostring(status.lastError),
	"queues=" .. HttpService:JSONEncode(status.queueSizes or {}) .. " dropped=" .. HttpService:JSONEncode(status.dropped or {}),
}
for _, entry in ipairs(hook:Invoke("logs", { limit = 300 })) do
	if entry.tag == "APIClient" or entry.tag == "Authentication" or entry.tag == "SyncManager" or entry.tag == "UpdateManager" then
		table.insert(out, string.format("[%s] %s: %s %s", entry.level, entry.tag, entry.message,
			entry.data and string.sub(HttpService:JSONEncode(entry.data), 1, 400) or ""))
	end
end
return table.concat(out, "\n")
