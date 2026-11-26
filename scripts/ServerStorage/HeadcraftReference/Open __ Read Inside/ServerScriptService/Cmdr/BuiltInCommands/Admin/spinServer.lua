local RunService = game:GetService("RunService")

return function (context, victims, degreesOrSpeed)
	local count = 0

	for _, player in ipairs(victims) do
		local character = player.Character
		if not character then continue end

		local rootPart = character:FindFirstChild("HumanoidRootPart")
		if not rootPart then continue end

		-- 기존에 적용되어 있던 회전 효과 제거
		local existingSpin = rootPart:FindFirstChild("CmdrSpinAttachment")
		if existingSpin then
			existingSpin:Destroy()
		end
		local existingAngular = rootPart:FindFirstChild("CmdrSpinAngular")
		if existingAngular then
			existingAngular:Destroy()
		end

		-- 속도가 0이면 정지 후 다음 플레이어로
		if degreesOrSpeed == 0 then
			count = count + 1
			continue
		end

		-- 회전 전용 Attachment 및 AngularVelocity 생성
		local attachment = Instance.new("Attachment")
		attachment.Name = "CmdrSpinAttachment"
		attachment.Parent = rootPart

		local angularVelocity = Instance.new("AngularVelocity")
		angularVelocity.Name = "CmdrSpinAngular"
		angularVelocity.Attachment0 = attachment
		angularVelocity.RelativeTo = Enum.ActuatorRelativeTo.World
		-- Y축(상하 축) 기준으로 회전 (Degrees를 Radians로 변환)
		angularVelocity.AngularVelocity = Vector3.new(0, math.rad(degreesOrSpeed), 0)
		angularVelocity.MaxTorque = 999999
		angularVelocity.Parent = rootPart

		count = count + 1
	end

	if degreesOrSpeed == 0 then
		return "Stopped spinning for " .. count .. " player(s)."
	else
		return "Started spinning " .. count .. " player(s) at " .. degreesOrSpeed .. " deg/sec!"
	end
end