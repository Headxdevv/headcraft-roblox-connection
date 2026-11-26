return function (context, victims, power)
	for _, player in ipairs(victims) do
		local character = player.Character
		if not character then continue end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			if humanoid.UseJumpPower then
				-- JumpPower 방식 (기본값: 50)
				humanoid.JumpPower = power
			else
				-- JumpHeight 방식 (기본값: 7.2, JumpPower 비례 계산 적용)
				-- JumpPower 50일 때 JumpHeight는 약 7.2입니다.
				humanoid.JumpHeight = power * 0.144
			end
		end
	end

	return "Set jump power to " .. power .. " for " .. #victims .. " player(s)."
end