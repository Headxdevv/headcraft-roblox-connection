return function(context, players, statName, newValue)
	local successCount = 0
	local failedPlayers = {}

	for _, player in ipairs(players) do
		local leaderstats = player:FindFirstChild("leaderstats")
		if leaderstats then
			local stat = leaderstats:FindFirstChild(statName)
			if stat and (stat:IsA("IntValue") or stat:IsA("NumberValue") or stat:IsA("StringValue")) then
				stat.Value = newValue
				successCount = successCount + 1
			else
				table.insert(failedPlayers, player.Name)
			end
		else
			table.insert(failedPlayers, player.Name)
		end
	end

	local msg = string.format("Successfully changed '%s' to %s for %d player(s).", statName, tostring(newValue), successCount)

	if #failedPlayers > 0 then
		msg = msg .. string.format(" (Failed for: %s - leaderstat or stat not found)", table.concat(failedPlayers, ", "))
	end

	return msg
end