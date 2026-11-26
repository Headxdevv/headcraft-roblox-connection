return function (context, victims)
	for _, player in ipairs(victims) do
		local character = player.Character
		if not character then continue end

		local rootPart = character:FindFirstChild("HumanoidRootPart")
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not rootPart or not humanoid then continue end

		-- 이미 감옥에 가둬진 상태라면 스킵
		if character:FindFirstChild("JailCell") then continue end

		-- 감옥 모델 생성
		local jailModel = Instance.new("Model")
		jailModel.Name = "JailCell"

		local cf = rootPart.CFrame
		local size = 8

		-- 벽 생성 함수
		local function createWall(wallSize, wallOffset)
			local wall = Instance.new("Part")
			wall.Size = wallSize
			wall.CFrame = cf * wallOffset
			wall.Anchored = true
			wall.CanCollide = true
			wall.Material = Enum.Material.ForceField -- 대소문자 수정 완료
			wall.Color = Color3.fromRGB(50, 50, 50)
			wall.Parent = jailModel
		end

		-- 6방향 벽면 생성
		createWall(Vector3.new(size, 0.5, size), CFrame.new(0, -3.5, 0))
		createWall(Vector3.new(size, 0.5, size), CFrame.new(0, 4.5, 0))
		createWall(Vector3.new(0.5, 8, size), CFrame.new(-size/2, 0.5, 0))
		createWall(Vector3.new(0.5, 8, size), CFrame.new(size/2, 0.5, 0))
		createWall(Vector3.new(size, 8, 0.5), CFrame.new(0, 0.5, -size/2))
		createWall(Vector3.new(size, 8, 0.5), CFrame.new(0, 0.5, size/2))

		jailModel.Parent = character
		rootPart.CFrame = cf * CFrame.new(0, 0.5, 0)

		-- 이동 제한
		humanoid.WalkSpeed = 0
		if humanoid.UseJumpPower then
			humanoid.JumpPower = 0
		else
			humanoid.JumpHeight = 0
		end
	end

	return "Jailed " .. #victims .. " player(s)."
end