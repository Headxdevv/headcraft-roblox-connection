--!nonstrict
-- Legitime Bewegungsänderungen werden ausschließlich serverseitig registriert.
local Players = game:GetService("Players")

local MovementExceptions = {
	Name = "MovementExceptions",
	Dependencies = {},
}

local VALID_KINDS = { Teleport = true, Launch = true, Vehicle = true, Knockback = true, Custom = true }

function MovementExceptions:Init(framework)
	self._framework = framework
	self._entries = {}
	self._connections = {}
	self._connections.playerRemoving = Players.PlayerRemoving:Connect(function(player)
		self._entries[player] = nil
	end)
end

function MovementExceptions:Grant(player, kind, seconds, data)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false, "Ungültiger Spieler"
	end
	if not VALID_KINDS[kind] then
		return false, "Ungültige Ausnahmeart"
	end
	if type(seconds) ~= "number" or seconds <= 0 or seconds > 120 then
		return false, "Ungültige Dauer"
	end
	local expiresAt = os.clock() + seconds
	local entries = self._entries[player] or {}
	entries[kind] = { expiresAt = expiresAt, data = data }
	self._entries[player] = entries
	local character = player.Character
	if character then
		character:SetAttribute("HeadcraftMovementException", expiresAt)
	end
	return true
end

function MovementExceptions:IsExempt(player, kind)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false
	end
	local now = os.clock()
	local character = player.Character
	if character then
		local attribute = character:GetAttribute("HeadcraftMovementException")
		if type(attribute) == "number" and attribute > now then
			return true
		end
	end
	local entries = self._entries[player]
	if not entries then
		return false
	end
	local found = false
	for entryKind, entry in entries do
		if entry.expiresAt <= now then
			entries[entryKind] = nil
		elseif kind == nil or kind == entryKind then
			found = true
		end
	end
	return found
end

function MovementExceptions:Teleport(player, cframe)
	if not (typeof(player) == "Instance" and player:IsA("Player")) or typeof(cframe) ~= "CFrame" then
		return false, "Ungültige Teleportdaten"
	end
	local character = player.Character
	if not character then
		return false, "Kein Character vorhanden"
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return false, "Kein HumanoidRootPart vorhanden"
	end
	self:Grant(player, "Teleport", 2, { destination = cframe.Position })
	root.CFrame = cframe
	return true
end

function MovementExceptions:Destroy()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._entries)
end

return MovementExceptions
