local Players = game:GetService("Players")

return {
	Name = "banlist",
	Aliases = { "bans", "banned" },
	Description = "Displays a list of all currently banned players and their details.",
	Group = "Admin",
	Args = {},

	-- 1. 서버(Server) 측: 로블록스 DB에서 밴 목록 데이터 가져오기
	Data = function(context)
		local success, result = pcall(function()
			return Players:GetBansAsync()
		end)

		if not success or not result then
			return { Success = false }
		end

		local list = {}
		pcall(function()
			while true do
				local currentPage = result:GetCurrentPage()

				for _, banInfo in ipairs(currentPage) do
					local userId = banInfo.UserIds and banInfo.UserIds[1] or "Unknown"
					local reason = banInfo.DisplayReason or banInfo.Reason or "No reason provided"

					local banType = "Permanent"
					if banInfo.Duration and banInfo.Duration > 0 then
						banType = tostring(banInfo.Duration) .. "s"
					end

					local username = "UnknownUser"
					if typeof(userId) == "number" then
						pcall(function()
							username = Players:GetNameFromUserIdAsync(userId)
						end)
					end

					table.insert(list, {
						Name = username,
						UserId = userId,
						BanType = banType,
						Reason = reason
					})
				end

				if result.IsFinished then break end
				result:AdvanceToNextPageAsync()
			end
		end)

		return { Success = true, Items = list }
	end,

	-- 2. 클라이언트(Client) 측: 서버에서 넘겨받은 데이터 화면 출력
	ClientRun = function(context, data)
		context:Reply("=== BANNED PLAYERS LIST ===", Color3.fromRGB(230, 126, 34))

		if not data or not data.Success then
			context:Reply("Failed to retrieve ban list from Roblox servers.", Color3.fromRGB(255, 80, 80))
			return ""
		end

		if #data.Items == 0 then
			context:Reply("No banned players found in Roblox Database.", Color3.fromRGB(100, 255, 100))
			return ""
		end

		for idx, item in ipairs(data.Items) do
			context:Reply(string.format("#%d %s (ID: %s) | Type: %s", idx, item.Name, tostring(item.UserId), item.BanType), Color3.fromRGB(255, 200, 80))
			context:Reply(string.format("   Reason: %s", item.Reason), Color3.fromRGB(220, 220, 220))
		end

		context:Reply(string.format("Total Banned Players: %d", #data.Items), Color3.fromRGB(230, 126, 34))

		return ""
	end
}