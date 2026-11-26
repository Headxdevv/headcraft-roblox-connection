local Players = game:GetService("Players")

return function(context, targetInput, reason)
	local targetUserId = tonumber(targetInput)

	-- 입력값이 숫자가 아닌 '유저네임'일 경우 UserId로 변환
	if not targetUserId then
		local success, id = pcall(function()
			return Players:GetUserIdFromNameAsync(targetInput)
		end)

		if success and id then
			targetUserId = id
		else
			return string.format("Could not find any user named '%s'.", targetInput)
		end
	end

	-- UnbanAsync 실행
	local success, err = pcall(function()
		Players:UnbanAsync({
			UserIds = { targetUserId },
			ApplyToAnyPlace = true
		})
	end)

	if success then
		return string.format("Successfully unbanned UserID %d. (Reason: %s)", targetUserId, reason)
	else
		warn("Unban failed for UserID " .. tostring(targetUserId) .. ": " .. tostring(err))
		return string.format("Failed to unban UserID %d. Error: %s", targetUserId, tostring(err))
	end
end