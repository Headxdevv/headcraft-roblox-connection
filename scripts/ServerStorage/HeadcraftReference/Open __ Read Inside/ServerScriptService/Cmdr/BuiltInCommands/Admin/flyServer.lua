local ReplicatedStorage = game:GetService("ReplicatedStorage")

return function(context, players, toggle, speed)
	local affectedPlayers = 0
	local flySpeed = speed or 50

	-- ReplicatedStorage에 스크립트가 있는지 확인
	local templateScript = ReplicatedStorage:FindFirstChild("CmdrFlyClient")
	if not templateScript then
		return "Error: 'CmdrFlyClient' LocalScript was not found in ReplicatedStorage!"
	end

	for _, player in ipairs(players) do
		local character = player.Character
		if character then
			local rootPart = character:FindFirstChild("HumanoidRootPart")
			local humanoid = character:FindFirstChildOfClass("Humanoid")

			if rootPart and humanoid then
				-- 기존 비행 관련 스크립트 및 객체 제거
				local oldFlyScript = character:FindFirstChild("CmdrFlyClient")
				local oldAlign = rootPart:FindFirstChild("CmdrFlyAlign")
				local oldVelocity = rootPart:FindFirstChild("CmdrFlyVelocity")
				local oldAttachment = rootPart:FindFirstChild("CmdrFlyAttachment")

				if oldFlyScript then oldFlyScript:Destroy() end
				if oldAlign then oldAlign:Destroy() end
				if oldVelocity then oldVelocity:Destroy() end
				if oldAttachment then oldAttachment:Destroy() end

				if toggle then
					-- [1] 비행 활성화
					humanoid.PlatformStand = true

					local attachment = Instance.new("Attachment")
					attachment.Name = "CmdrFlyAttachment"
					attachment.Parent = rootPart

					local velocity = Instance.new("LinearVelocity")
					velocity.Name = "CmdrFlyVelocity"
					velocity.Attachment0 = attachment
					velocity.MaxForce = math.huge
					velocity.VectorVelocity = Vector3.zero
					velocity.RelativeTo = Enum.ActuatorRelativeTo.World
					velocity.Parent = rootPart

					local align = Instance.new("AlignOrientation")
					align.Name = "CmdrFlyAlign"
					align.Mode = Enum.OrientationAlignmentMode.OneAttachment
					align.Attachment0 = attachment
					align.MaxTorque = math.huge
					align.Responsiveness = 200
					align.CFrame = rootPart.CFrame
					align.Parent = rootPart

					-- ReplicatedStorage에 저장해둔 클라이언트 스크립트를 복사해서 적용
					local flyScript = templateScript:Clone()
					flyScript:SetAttribute("FlySpeed", flySpeed)
					flyScript.Parent = character
				else
					-- [2] 비행 해제
					humanoid.PlatformStand = false
				end

				affectedPlayers = affectedPlayers + 1
			end
		end
	end

	if toggle then
		return string.format("Enabled fly for %d player(s) at speed %d!", affectedPlayers, flySpeed)
	else
		return string.format("Disabled fly for %d player(s).", affectedPlayers)
	end
end