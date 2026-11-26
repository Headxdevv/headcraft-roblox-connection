-- 지원되는 주요 색상 리스트
local COLOR_MAP = {
	red     = Color3.fromRGB(255, 60, 60),
	blue    = Color3.fromRGB(50, 120, 255),
	green   = Color3.fromRGB(60, 220, 60),
	yellow  = Color3.fromRGB(255, 220, 50),
	pink    = Color3.fromRGB(255, 130, 200),
	purple  = Color3.fromRGB(160, 60, 255),
	black   = Color3.fromRGB(30, 30, 30),
	white   = Color3.fromRGB(245, 245, 245),
	orange  = Color3.fromRGB(255, 140, 30),
	cyan    = Color3.fromRGB(50, 230, 255),
	magenta = Color3.fromRGB(255, 0, 150),
}

return function(context, players, colorArg)
	local affectedPlayers = 0
	local colorLower = string.lower(colorArg or "red")
	local isReset = (colorLower == "reset" or colorLower == "off" or colorLower == "false")

	local targetColor = COLOR_MAP[colorLower] or COLOR_MAP["red"]

	for _, player in ipairs(players) do
		local character = player.Character
		if character then
			if not isReset then
				-- [1] 지정한 색상 적용
				for _, obj in ipairs(character:GetDescendants()) do
					if obj:IsA("BasePart") then
						-- 기존 원본 색상 백업
						if not obj:FindFirstChild("OriginalPartColor") then
							local origVal = Instance.new("Color3Value")
							origVal.Name = "OriginalPartColor"
							origVal.Value = obj.Color
							origVal.Parent = obj
						end

						-- 파츠 색상 변경
						obj.Color = targetColor

						-- MeshPart 텍스처 지우기 (몸통 옷 모양 가리기)
						if obj:IsA("MeshPart") and obj.TextureID ~= "" then
							if not obj:FindFirstChild("OriginalTexture") then
								local texVal = Instance.new("StringValue")
								texVal.Name = "OriginalTexture"
								texVal.Value = obj.TextureID
								texVal.Parent = obj
							end
							obj.TextureID = ""
						end

						-- 셔츠, 바지 등 의상 텍스처 잠시 제거
					elseif obj:IsA("Clothing") or obj:IsA("ShirtGraphic") then
						if not obj:FindFirstChild("WasHiddenByColor") then
							local boolVal = Instance.new("BoolValue")
							boolVal.Name = "WasHiddenByColor"
							boolVal.Value = true
							boolVal.Parent = obj
						end
						obj.Parent = nil
					end
				end
			else
				-- [2] 원래 색상 및 의상 복구
				for _, obj in ipairs(character:GetDescendants()) do
					if obj:IsA("BasePart") then
						local origVal = obj:FindFirstChild("OriginalPartColor")
						if origVal then
							obj.Color = origVal.Value
							origVal:Destroy()
						end

						local origTex = obj:FindFirstChild("OriginalTexture")
						if origTex then
							if obj:IsA("MeshPart") then
								obj.TextureID = origTex.Value
							end
							origTex:Destroy()
						end
					end
				end
			end

			affectedPlayers = affectedPlayers + 1
		end
	end

	if not isReset then
		return string.format("Changed color of %d player(s) to %s!", affectedPlayers, colorLower)
	else
		return string.format("Reset color for %d player(s).", affectedPlayers)
	end
end