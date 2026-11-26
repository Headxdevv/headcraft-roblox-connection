--!strict
local Maid = {}; Maid.__index = Maid
function Maid.new() return setmetatable({ _tasks = {} :: {any} }, Maid) end
function Maid:Give(task: any)
	table.insert(self._tasks, task); return task
end
function Maid:Clean()
	for _, item in ipairs(self._tasks) do
		if typeof(item) == "RBXScriptConnection" then item:Disconnect()
		elseif typeof(item) == "Instance" then item:Destroy()
		elseif type(item) == "function" then item()
		elseif type(item) == "table" and type(item.Destroy) == "function" then item:Destroy()
		elseif type(item) == "table" and type(item.Disconnect) == "function" then item:Disconnect() end
	end
	table.clear(self._tasks)
end
return Maid
