--!strict
local RateLimiter = {}; RateLimiter.__index = RateLimiter
function RateLimiter.new(limit: number, windowSeconds: number)
	assert(limit > 0 and windowSeconds > 0, "Ungültiges Rate-Limit")
	return setmetatable({ _limit = limit, _window = windowSeconds, _entries = {} :: {[any]: {number}} }, RateLimiter)
end
function RateLimiter:Check(key: any): boolean
	local now = os.clock(); local entries = self._entries[key] or {}; self._entries[key] = entries
	local first = 1; while entries[first] and now - entries[first] >= self._window do first += 1 end
	if first > 1 then for i = 1, first - 1 do table.remove(entries, 1) end end
	if #entries >= self._limit then return false end
	table.insert(entries, now)
	if math.random() < 0.02 then for candidate, values in pairs(self._entries) do if #values == 0 or now - values[#values] > self._window then self._entries[candidate] = nil end end end
	return true
end
function RateLimiter:Reset(key: any) self._entries[key] = nil end
return RateLimiter
