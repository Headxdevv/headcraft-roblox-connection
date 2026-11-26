local Players = game:GetService("Players")

local function parseBanType(str)
	if not str then return "perm", -1 end
	local lower = str:lower()

	if lower == "server" or lower == "sv" or lower == "0" or lower == "kick" then
		return "server", 0
	end

	if lower == "perm" or lower == "permanent" or lower == "-1" then
		return "perm", -1
	end

	local num, unit = lower:match("^(%d+)([smhd])$")
	if not num or not unit then
		local plainNum = tonumber(str)
		if plainNum then return "time", plainNum * 60 end
		return nil, nil
	end

	num = tonumber(num)
	if unit == "s" then return "time", num
	elseif unit == "m" then return "time", num * 60
	elseif unit == "h" then return "time", num * 3600
	elseif unit == "d" then return "time", num * 86400
	end

	return nil, nil
end

return function(context, players, typeOrDuration, reason)
	local banCategory, seconds = parseBanType(typeOrDuration)
	if not banCategory then
		return "Invalid type or duration! Use 'perm', 'server', or duration like '30m', '2h', '1d'."
	end

	local count = 0

	for _, player in ipairs(players) do
		-- 1. 스튜디오 가상 유저 (UserId < 0) 또는 서버 밴일 경우 -> 즉시 Kick
		if player.UserId < 0 or banCategory == "server" then
			player:Kick(string.format("\n[%s Banned]\nReason: %s", banCategory:upper(), reason))
			count = count + 1
		else
			-- 2. 실제 플레이어 (UserId > 0) -> Roblox BanAsync DB 적용
			local success, err = pcall(function()
				Players:BanAsync({
					UserIds = { player.UserId },
					Duration = seconds,
					DisplayReason = reason,
					Reason = reason,
					ApplyToAnyPlace = true,
					ExcludeAltAccounts = false
				})
			end)

			if success then
				count = count + 1
			else
				warn("Ban failed for " .. player.Name .. ": " .. tostring(err))
			end
		end
	end

	local displayType = (banCategory == "perm") and "Permanently" or ((banCategory == "server") and "Server" or string.format("Temporarily (%s)", typeOrDuration))
	return string.format("%s banned %d player(s). (Reason: %s)", displayType, count, reason)
end