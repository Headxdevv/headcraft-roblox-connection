--!strict
-- Headcraft AntiCheat — Detektion: Tool
-- Erkennt Tools im Character oder Backpack, die nicht vom Server vergeben wurden.
-- Der Server tagt vergebene Tools (Attribut/Tag) und kann Namen zusätzlich über
-- DetectionManager:AllowTool freigeben. Geprüft wird nur der Observed-Zustand.
local Players = game:GetService("Players")

local Tool = {
	Name = "Tool",
	Category = "Tool",
}

local SERVER_ATTRIBUTE = "HeadcraftServerTool"
local OWNER_ATTRIBUTE = "HeadcraftServerToolOwner"
local SERVER_TAG = "HeadcraftServerTool"

local DEFAULTS = {
	CheckInterval = 1,
	MinAgeSeconds = 1.5,
	MaxTools = 32,
}

function Tool:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Tool or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Tool) or "Medium"
	self._granted = {}
	self._removeConnection = Players.PlayerRemoving:Connect(function(player)
		self._granted[player.UserId] = nil
	end)
end

-- Vergibt ein Tool serverseitig: wird getaggt und der Name freigeschaltet.
function Tool:Grant(player, tool)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false, "ungültiger Spieler"
	end
	if typeof(tool) ~= "Instance" or not tool:IsA("Tool") then
		return false, "ungültiges Tool"
	end
	local ok = pcall(function()
		tool:SetAttribute(SERVER_ATTRIBUTE, true)
		tool:SetAttribute(OWNER_ATTRIBUTE, player.UserId)
	end)
	if not ok then
		return false, "Tool konnte nicht getaggt werden"
	end
	self:_allowName(player.UserId, tool.Name)
	return true
end

function Tool:Allow(player, toolName)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false
	end
	if type(toolName) ~= "string" or #toolName == 0 or #toolName > 200 then
		return false
	end
	self:_allowName(player.UserId, toolName)
	return true
end

function Tool:_allowName(userId, toolName)
	self._granted[userId] = self._granted[userId] or {}
	self._granted[userId][toolName] = true
	local framework = self._ctx.Framework
	if framework and type(framework.TryGetService) == "function" then
		local ok, manager = pcall(function()
			return framework:TryGetService("DetectionManager")
		end)
		if ok and manager and type(manager.AllowTool) == "function" then
			pcall(function()
				manager:AllowTool(self._ctx.Players and self._ctx.Players:GetPlayerByUserId(userId), toolName)
			end)
		end
	end
end

function Tool:_isAuthorized(tool, player)
	if tool:GetAttribute(SERVER_ATTRIBUTE) == true then
		return true
	end
	if tool:GetAttribute(OWNER_ATTRIBUTE) == player.UserId then
		return true
	end
	if tool:HasTag(SERVER_TAG) then
		return true
	end
	local granted = self._granted[player.UserId]
	if granted and granted[tool.Name] == true then
		return true
	end
	local names = self._config.AllowedNames
	if type(names) == "table" and names[tool.Name] == true then
		return true
	end
	return false
end

function Tool:OnCharacter(_player, _character)
	-- Pro-Character-Cache liegt im State und wird beim Wechsel zurückgesetzt.
end

function Tool:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	-- Opt-in: Clients können keine Tools erzeugen, die zum Server replizieren. Jedes Tool, das der Server
	-- sieht, stammt also vom Spiel (StarterPack, Shop, Pickup). Sinnvoll ist die Prüfung nur, wenn das
	-- Spiel alle Vergaben über Tool:Grant / DetectionManager:AllowTool meldet → Modules.Tool.Strict = true.
	if cfg.Enabled == false or cfg.Strict ~= true then
		return
	end

	local player = state.Player
	local character = state.Character
	local backpack = player.Backpack
	if not character or not backpack then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local now = os.clock()
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 0.25)
	if now - (state._ToolLastCheck or 0) < interval then
		return
	end
	state._ToolLastCheck = now

	if state._ToolCharacter ~= character then
		state._ToolCharacter = character
		state._ToolSeen = {}
	end
	local seen = state._ToolSeen or {}
	state._ToolSeen = seen

	local maxTools = math.clamp(math.floor(tonumber(cfg.MaxTools) or DEFAULTS.MaxTools), 1, 128)
	local minAge = math.max(tonumber(cfg.MinAgeSeconds) or DEFAULTS.MinAgeSeconds, 0.1)
	local checked = 0

	local function examine(container, location)
		for _, child in ipairs(container:GetChildren()) do
			if checked >= maxTools then
				return
			end
			if child:IsA("Tool") then
				checked += 1
				if self:_isAuthorized(child, player) then
					seen[child] = nil
				else
					local record = seen[child]
					if not record then
						seen[child] = { Since = now }
					elseif now - record.Since >= minAge then
						record.Since = now
						ctx.Report(player.UserId, "Tool", self._severity, 0.5, {
							Reason = "UnauthorizedTool",
							Tool = child.Name,
							Class = child.ClassName,
							Location = location,
						})
					end
				end
			end
		end
	end

	examine(character, "Character")
	examine(backpack, "Backpack")

	for tool in pairs(seen) do
		if tool.Parent ~= character and tool.Parent ~= backpack then
			seen[tool] = nil
		end
	end
end

function Tool:Destroy()
	if self._removeConnection then
		self._removeConnection:Disconnect()
		self._removeConnection = nil
	end
	table.clear(self._granted)
end

return Tool
