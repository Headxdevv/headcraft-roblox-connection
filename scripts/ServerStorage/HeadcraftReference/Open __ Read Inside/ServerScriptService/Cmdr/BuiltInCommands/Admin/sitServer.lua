return function(context, players)
	local affectedPlayers = 0

	for _, player in ipairs(players) do
		local character = player.Character
		if character then
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			local rootPart = character:FindFirstChild("HumanoidRootPart")

			if humanoid and rootPart and humanoid.Health > 0 then
				-- 기존 임시 의자 제거
				local oldSeat = character:FindFirstChild("TempCmdrSeat")
				if oldSeat then
					oldSeat:Destroy()
				end

				-- 1. 높이를 바닥 수준으로 낮춘 임시 의자 생성
				local tempSeat = Instance.new("Seat")
				tempSeat.Name = "TempCmdrSeat"
				tempSeat.Size = Vector3.new(2, 0.1, 2)

				-- ★ Y축 오프셋을 -2.8로 설정하여 바닥에 딱 안착시킴
				tempSeat.CFrame = rootPart.CFrame - Vector3.new(0, 2.8, 0)
				tempSeat.Transparency = 1
				tempSeat.CanCollide = false
				tempSeat.Anchored = true
				tempSeat.Parent = workspace

				-- 2. 의자에 앉히기
				tempSeat:Sit(humanoid)

				-- 3. 일어서면 의자 자동 삭제
				local connection
				connection = tempSeat:GetPropertyChangedSignal("Occupant"):Connect(function()
					if not tempSeat.Occupant then
						connection:Disconnect()
						tempSeat:Destroy()
					end
				end)

				affectedPlayers = affectedPlayers + 1
			end
		end
	end

	return string.format("Made %d player(s) sit down.", affectedPlayers)
end