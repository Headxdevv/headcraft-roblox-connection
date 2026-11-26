-- Smoke-Test (Client-DataModel): welche Headcraft-GUIs existieren, Bootstrap-Antwort.
task.wait(4)
local HttpService = game:GetService("HttpService")
local player = game:GetService("Players").LocalPlayer
local out = {}
for _, gui in ipairs(player:WaitForChild("PlayerGui"):GetChildren()) do
	if string.find(gui.Name, "Headcraft") then
		table.insert(out, string.format("%s desc=%d enabled=%s", gui.Name, #gui:GetDescendants(), tostring(gui:IsA("ScreenGui") and gui.Enabled)))
	end
end
local remotes = game:GetService("ReplicatedStorage").Headcraft.Remotes
local ok, res = pcall(function() return remotes.Request:InvokeServer("GetBootstrap") end)
table.insert(out, "GetBootstrap: " .. tostring(ok) .. " " .. string.sub(ok and HttpService:JSONEncode(res) or tostring(res), 1, 200))
return table.concat(out, "\n")
