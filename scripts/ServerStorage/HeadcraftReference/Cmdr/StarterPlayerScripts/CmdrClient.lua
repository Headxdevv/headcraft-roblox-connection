local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

-- CmdrClient is moved to ReplicatedStorage by the server's Initialize script
local CmdrClient = require(ReplicatedStorage:WaitForChild("CmdrClient"))

local player = Players.LocalPlayer

-- Update the console based on the player's role
-- Whitelisted players see their role in the prompt; non-whitelisted players can't open the console at all
local function updateAccess()
	local role = player:GetAttribute("CmdrRole")
	if role and role ~= "" then
		CmdrClient:SetEnabled(true)
		CmdrClient:SetPlaceName(role)
	else
		CmdrClient:SetEnabled(false)
		CmdrClient:Hide()
	end
end

-- Apply now and update whenever the server sets/changes the role attribute
updateAccess()
player:GetAttributeChangedSignal("CmdrRole"):Connect(updateAccess)

-- Set the activation key to F2
CmdrClient:SetActivationKeys({Enum.KeyCode.F2})
