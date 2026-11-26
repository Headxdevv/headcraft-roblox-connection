return function(context, players, alpha)
	local affectedPlayers = 0

	-- 0~1 사이 값으로 제한 (예: -0.5나 2 같은 잘못된 수치 방지)
	local transValue = math.clamp(alpha or 1, 0, 1)

	for _, player in ipairs(players) do
		local character = player.Character
		if character then
			for _, obj in ipairs(character:GetDescendants()) do
				-- 1. 파츠 (몸통, 머리, 액세서리 파츠 등) 투명도 변경
				if obj:IsA("BasePart") then
					-- HumanoidRootPart는 원래 투명해야 하므로 제외
					if obj.Name ~= "HumanoidRootPart" then
						obj.Transparency = transValue
					end

					-- 2. 얼굴 표정 등 데칼 투명도 변경
				elseif obj:IsA("Decal") or obj:IsA("Texture") then
					obj.Transparency = transValue
				end
			end

			affectedPlayers = affectedPlayers + 1
		end
	end

	return string.format("Set transparency of %d player(s) to %.2f.", affectedPlayers, transValue)
end