--Your Id Here
local ADMIN_USERNAMES = {
	"Player1",
	"Player2",
	"Player3",
	"Player4",
	-- like odo0892
}

-- 빠른 검색을 위한 테이블 변환
local adminSet = {}
for _, name in ipairs(ADMIN_USERNAMES) do
	adminSet[string.lower(name)] = true
end

return function(registry)
	registry:RegisterHook("BeforeRun", function(context)
		-- 실행하려는 명령어 그룹이 Admin(또는 DefaultAdmin)인 경우
		if context.Group == "Admin" or context.Group == "DefaultAdmin" then
			local executorName = string.lower(context.Executor.Name)

			-- 관리자 목록에 없는 플레이어라면 실행 차단
			if not adminSet[executorName] then
				return "You don't have permission to run this command."
			end
		end
	end)
end