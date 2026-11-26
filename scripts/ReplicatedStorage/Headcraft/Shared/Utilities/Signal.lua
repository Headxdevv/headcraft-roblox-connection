--!strict
local Signal = {}; Signal.__index = Signal
function Signal.new()
	return setmetatable({ _listeners = {} :: {[any]: (...any) -> ()}, _destroyed = false }, Signal)
end
function Signal:Connect(fn: (...any) -> ())
	assert(type(fn) == "function", "Signal:Connect erwartet eine Funktion")
	local token = {}; self._listeners[token] = fn
	local connection = {}; function connection:Disconnect() self._signal._listeners[self._token] = nil end
	connection._signal = self; connection._token = token
	return connection
end
function Signal:Once(fn: (...any) -> ())
	local connection: any; connection = self:Connect(function(...) connection:Disconnect(); fn(...) end); return connection
end
function Signal:Fire(...: any)
	for _, fn in pairs(self._listeners) do task.spawn(fn, ...) end
end
function Signal:Wait()
	local thread = coroutine.running()
	self:Once(function(...) task.spawn(thread, ...) end)
	return coroutine.yield()
end
function Signal:DisconnectAll() table.clear(self._listeners); self._destroyed = true end
return Signal
