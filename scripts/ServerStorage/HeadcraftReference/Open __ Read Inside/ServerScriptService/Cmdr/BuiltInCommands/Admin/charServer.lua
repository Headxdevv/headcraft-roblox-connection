local Players = game:GetService("Players")

return function (context, victims, targetUser)
	-- 입력받은 targetUser가 닉네임인지 유저 ID인지 판별
	local targetUserId = tonumber(targetUser)

	if not targetUserId then
		-- 닉네임인 경우 UserId 가져오기
		local success, id = pcall(function()
			return Players:GetUserIdFromNameAsync(targetUser)
		end)

		if success and id then
			targetUserId = id
		else
			return "Could not find a user named '" .. tostring(targetUser) .. "'."
		end
	end

	-- 아바타 외형 데이터(HumanoidDescription) 가져오기
	local success, description = pcall(function()
		return Players:GetHumanoidDescriptionFromUserId(targetUserId)
	end)

	if not success or not description then
		return "Failed to load avatar description for UserId: " .. tostring(targetUserId)
	end

	local changedCount = 0

	for _, player in ipairs(victims) do
		local character = player.Character
		if not character then continue end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid then continue end

		-- 아바타 외형 적용
		pcall(function()
			humanoid:ApplyDescription(description)
			changedCount = changedCount + 1
		end)
	end

	return "Transformed " .. changedCount .. " player(s) into " .. targetUser .. "'s character!"
end