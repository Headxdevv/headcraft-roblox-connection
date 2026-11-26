local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

return function (context, assetId, volume, pitch)
	-- 기존에 Cmdr로 재생 중이던 음악이 있다면 제거
	local existingSound = Workspace:FindFirstChild("CmdrGlobalMusic")
	if existingSound then
		existingSound:Stop()
		existingSound:Destroy()
	end

	-- assetId가 0이면 정지 기능
	if assetId == 0 then
		return "Music stopped."
	end

	-- 새로운 Sound 객체 생성
	local sound = Instance.new("Sound")
	sound.Name = "CmdrGlobalMusic"
	sound.SoundId = "rbxassetid://" .. tostring(assetId)
	sound.Volume = math.clamp(volume or 1, 0, 10)
	sound.PlaybackSpeed = pitch or 1
	sound.Looped = true
	sound.Parent = Workspace

	sound:Play()

	return ("Now playing Music ID: %d (Volume: %.1f, Pitch: %.1f)"):format(assetId, sound.Volume, sound.PlaybackSpeed)
end