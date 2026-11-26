return function (context, targets, amount)
	local setAmount = math.max(0, amount or 100) -- 음수 입력 방지
	local affectedPlayers = 0

	for _, player in ipairs(targets) do
		local character = player.Character
		if character then
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				-- 체력이 최대 체력보다 크면 MaxHealth도 같이 확장
				if setAmount > humanoid.MaxHealth then
					humanoid.MaxHealth = setAmount
				end

				humanoid.Health = setAmount
				affectedPlayers = affectedPlayers + 1
			end
		end
	end

	return ("Set health of %d player(s) to %d."):format(affectedPlayers, setAmount)
end