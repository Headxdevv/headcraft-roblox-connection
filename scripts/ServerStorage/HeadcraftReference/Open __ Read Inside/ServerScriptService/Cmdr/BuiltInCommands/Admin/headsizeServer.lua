return function(context, players, scale)
	local affectedPlayers = 0

	-- Clamp scale value strictly between 0.2 and 5
	scale = math.clamp(scale, 0.2, 5)

	for _, player in ipairs(players) do
		local character = player.Character
		if character then
			local humanoid = character:FindFirstChildOfClass("Humanoid")

			if humanoid then
				-- 1. Roblox Standard HumanoidDescription Scaling
				local description = humanoid:FindFirstChildOfClass("HumanoidDescription") or humanoid:GetAppliedDescription()

				if description then
					description.HeadScale = scale
					humanoid:ApplyDescription(description)
				else
					-- 2. Fallback for custom rigs without HumanoidDescription
					local headScaleVal = character:FindFirstChild("HeadScale", true) or humanoid:FindFirstChild("HeadScale")
					if headScaleVal then
						headScaleVal.Value = scale
					else
						-- 3. Manual Head and Neck offset adjustment
						local head = character:FindFirstChild("Head")
						local torso = character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso")

						if head then
							if not head:FindFirstChild("BaseSize") then
								local baseVal = Instance.new("Vector3Value")
								baseVal.Name = "BaseSize"
								baseVal.Value = head.Size
								baseVal.Parent = head
							end

							local baseSize = head.BaseSize.Value
							head.Size = baseSize * scale

							local neck = (torso and torso:FindFirstChild("Neck")) or head:FindFirstChild("Neck")
							if neck then
								if not neck:FindFirstChild("DefaultC0") then
									local defaultVal = Instance.new("CFrameValue")
									defaultVal.Name = "DefaultC0"
									defaultVal.Value = neck.C0
									defaultVal.Parent = neck
								end

								local defaultC0 = neck.DefaultC0.Value
								local yOffset = (baseSize.Y * (scale - 1)) * 1.2
								neck.C0 = defaultC0 * CFrame.new(0, yOffset, 0)
							end
						end
					end
				end

				affectedPlayers = affectedPlayers + 1
			end
		end
	end

	if scale == 1 then
		return string.format("Reset head size to default (1) for %d player(s).", affectedPlayers)
	else
		return string.format("Set head size scale to %g (Range: 0.2 ~ 5) for %d player(s).", scale, affectedPlayers)
	end
end