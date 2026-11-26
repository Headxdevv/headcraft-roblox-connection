--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Headcraft.Shared.Utilities.Signal)
local Ring = require(ReplicatedStorage.Headcraft.Shared.Utilities.Ring)
local Log = {}; Log.__index = Log
function Log.new(maxEntries: number)
	return setmetatable({ _max = maxEntries, _all = Ring.new(maxEntries), _categories = {} :: {[string]: any}, Written = Signal.new() }, Log)
end
function Log:Write(category: string, level: string, tag: string, message: string, data: any?)
	category = ({Admin=true,Security=true,System=true} :: {[string]: boolean})[category] and category or "System"
	local entry = { timestamp = os.time(), category = category, level = level, tag = tag, message = message, data = data }
	self._all:Push(entry); if not self._categories[category] then self._categories[category] = Ring.new(self._max) end; self._categories[category]:Push(entry); self.Written:Fire(entry)
end
function Log:Info(tag: string, message: string, data: any?) self:Write("System", "Info", tag, message, data) end
function Log:Warn(tag: string, message: string, data: any?) self:Write("System", "Warn", tag, message, data) end
function Log:Error(tag: string, message: string, data: any?) self:Write("System", "Error", tag, message, data) end
function Log:Debug(tag: string, message: string, data: any?) self:Write("System", "Debug", tag, message, data) end
function Log:Get(category: string?, limit: number?) local source = category and self._categories[category] or self._all; if not source then return {} end; local values = source:ToArray(true); while limit and #values > limit do table.remove(values) end; return values end
function Log:Clear(category: string?) if category then self._categories[category] = Ring.new(self._max) else self._all:Clear(); table.clear(self._categories) end end
return Log
