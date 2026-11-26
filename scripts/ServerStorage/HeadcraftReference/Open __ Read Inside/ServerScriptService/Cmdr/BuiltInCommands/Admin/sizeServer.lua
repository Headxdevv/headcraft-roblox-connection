return function(context, players, scale)
	local affectedPlayers = 0

	-- 0.1 ~ 10 사이로 제한 (필요시 최대/최소값 조정 가능)
	scale = math.clamp(scale, 0.1, 10)

	for _, player in ipairs(players) do
		local character = player.Character
		if character then
			local humanoid = character:FindFirstChildOfClass("Humanoid")

			if humanoid then
				-- 1. Roblox 표준 HumanoidDescription 사용 (R15 계열)
				local description = humanoid:FindFirstChildOfClass("HumanoidDescription") or humanoid:GetAppliedDescription()

				if description then
					-- 스케일 값 설정 (중첩 안 됨)
					description.BodyTypeScale = 0 -- 커스텀 스케일 적용 시 기본 체형 고정
					description.DepthScale = scale
					description.HeightScale = scale
					description.WidthScale = scale
					description.HeadScale = scale

					humanoid:ApplyDescription(description)
				else
					-- 2. Humanoid 스케일 Value 객체 변경 (R15 fallback)
					local depth = humanoid:FindFirstChild("BodyDepthScale")
					local height = humanoid:FindFirstChild("BodyHeightScale")
					local width = humanoid:FindFirstChild("BodyWidthScale")
					local head = humanoid:FindFirstChild("HeadScale")

					if depth and height and width and head then
						depth.Value = scale
						height.Value = scale
						width.Value = scale
						head.Value = scale
					else
						-- 3. R6 또는 custom rig 수동 Scale (Model:ScaleTo 사용)
						-- ★ 중첩 방지 핵심: 최초 기본 크기를 기억해두고 항상 최초 크기 대비로 변경
						if not character:FindFirstChild("OriginalScale") then
							local origVal = Instance.new("NumberValue")
							origVal.Name = "OriginalScale"
							origVal.Value = 1
							origVal.Parent = character
						end

						local currentScale = character.OriginalScale.Value
						if currentScale > 0 then
							-- 기존에 커져있던 스케일을 1로 되돌린 후 새로운 scale 적용
							local relativeScale = scale / currentScale
							character:ScaleTo(relativeScale)
							character.OriginalScale.Value = scale
						end
					end
				end

				affectedPlayers = affectedPlayers + 1
			end
		end
	end

	if scale == 1 then
		return string.format("Reset body size to normal (1) for %d player(s).", affectedPlayers)
	else
		return string.format("Set body size scale to %g for %d player(s).", scale, affectedPlayers)
	end
end