return function (context, victims)
	for _, player in ipairs(victims) do
		local character = player.Character
		if not character then continue end

		local jailCell = character:FindFirstChild("JailCell")
		local humanoid = character:FindFirstChildOfClass("Humanoid")

		-- 1. 감옥 파트(JailCell) 삭제
		if jailCell then
			jailCell:Destroy()
		end

		-- 2. 이동 및 점프 능력 복구
		if humanoid then
			humanoid.WalkSpeed = 16
			if humanoid.UseJumpPower then
				humanoid.JumpPower = 50
			else
				humanoid.JumpHeight = 7.2
			end
		end
	end

	return "Unjailed " .. #victims .. " player(s)."
end