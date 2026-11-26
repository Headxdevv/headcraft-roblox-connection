local Workspace = game:GetService("Workspace")

return function (context)
	local existingSound = Workspace:FindFirstChild("CmdrGlobalMusic")
	if existingSound then
		existingSound:Stop()
		existingSound:Destroy()
		return "Stopped the background music."
	else
		return "No music is currently playing."
	end
end