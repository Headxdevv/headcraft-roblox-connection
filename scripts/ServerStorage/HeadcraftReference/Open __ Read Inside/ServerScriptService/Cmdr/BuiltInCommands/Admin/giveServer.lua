local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- 툴 탐색 전용 함수 (대소문자 무시 및 대안 경로 전체 검색)
local function findTool(name)
	local targetName = name:lower()

	-- Searching places: ServerStorage, ReplicatedStorage
	local searchContainers = { ServerStorage, ReplicatedStorage }

	for _, container in ipairs(searchContainers) do
		for _, descendant in ipairs(container:GetDescendants()) do
			if descendant:IsA("Tool") then
				-- 이름이 완벽히 일치하거나 소문자로 변환했을 때 일치하면 반환
				if descendant.Name:lower() == targetName then
					return descendant
				end
			end
		end
	end

	return nil
end

return function (context, targets, toolName)
	if not toolName or toolName == "" then
		return "Please specify a tool name."
	end

	local targetTool = findTool(toolName)

	if not targetTool then
		return ("Tool '%s' was not found in ServerStorage or ReplicatedStorage."):format(toolName)
	end

	local count = 0
	for _, player in ipairs(targets) do
		local backpack = player:FindFirstChildOfClass("Backpack")
		if backpack then
			-- 복사본을 만들어 플레이어 가방에 넣음
			local clonedTool = targetTool:Clone()
			clonedTool.Parent = backpack
			count = count + 1
		end
	end

	return ("Gave '%s' to %d player(s)."):format(targetTool.Name, count)
end