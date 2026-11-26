local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local Cmdr = require(ReplicatedStorage:WaitForChild("Cmdr"))

-- Load role configuration
local RoleConfig = require(ServerStorage:WaitForChild("RoleConfig"))

-- Build a lookup table: userId -> role title
local userRoles = {}

-- Automatically add the game creator as an Owner
if game.CreatorType == Enum.CreatorType.User then
	userRoles[game.CreatorId] = "Owner"
end

for _, userId in ipairs(RoleConfig.Owners) do
	userRoles[userId] = "Owner"
end
for _, userId in ipairs(RoleConfig.Admins) do
	userRoles[userId] = "Admin"
end
for _, userId in ipairs(RoleConfig.AllowedUsers) do
	userRoles[userId] = "Allowed"
end

-- Returns the role title for a player, or nil if they have no role
local function getRole(player)
	return userRoles[player.UserId]
end

-- Sets the CmdrRole attribute on the player so the client can display it in the console prompt
local function updateRoleAttribute(player)
	local role = getRole(player)
	player:SetAttribute("CmdrRole", role or "")
end

-- Apply to players already in the game
for _, player in ipairs(Players:GetPlayers()) do
	updateRoleAttribute(player)
end

-- Apply to players who join later
Players.PlayerAdded:Connect(updateRoleAttribute)

-- Register all built-in commands
Cmdr:RegisterDefaultCommands()

-- Authorization hook: only allow users listed in RoleConfig
Cmdr:RegisterHook("BeforeRun", function(context)
	local player = context.Executor
	local role = getRole(player)

	if not role then
		return "You are not authorized to use commands."
	end
end)

local creatorNote = (game.CreatorType == Enum.CreatorType.User)
	and " (game creator auto-added as Owner)"
	or " (group-owned game — add group owner manually)"

print("[Cmdr Role Manager] Loaded with " ..
	#RoleConfig.Owners .. " owner(s), " ..
	#RoleConfig.Admins .. " admin(s), and " ..
	#RoleConfig.AllowedUsers .. " allowed user(s)." .. creatorNote)
