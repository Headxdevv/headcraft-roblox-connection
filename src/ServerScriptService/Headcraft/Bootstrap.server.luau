--!strict
local root = script.Parent

-- Als Paket (z. B. aus der Toolbox) liegt das Framework zunächst im Workspace.
-- Es startet erst, wenn der Ordner in ServerScriptService verschoben wurde.
if not script:IsDescendantOf(game:GetService("ServerScriptService")) then
	return
end

if root:GetAttribute("HeadcraftStarted") == true then
	return
end
root:SetAttribute("HeadcraftStarted", true)

local ok, FrameworkOrError = pcall(function()
	return require(root.Core.Framework)
end)
if not ok then
	warn("Headcraft: Framework konnte nicht geladen werden: " .. tostring(FrameworkOrError))
	return
end

local startOk, startError = pcall(FrameworkOrError.Start, FrameworkOrError)
if not startOk then
	warn("Headcraft: Start fehlgeschlagen: " .. tostring(startError))
end
