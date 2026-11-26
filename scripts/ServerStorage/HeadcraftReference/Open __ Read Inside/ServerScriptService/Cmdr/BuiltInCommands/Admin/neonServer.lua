-- 미리 지정된 주요 네온 색상표
local COLOR_MAP = {
	cyan    = Color3.fromRGB(0, 255, 255),
	red     = Color3.fromRGB(255, 50, 50),
	green   = Color3.fromRGB(50, 255, 50),
	blue    = Color3.fromRGB(50, 100, 255),
	yellow  = Color3.fromRGB(255, 255, 0),
	pink    = Color3.fromRGB(255, 105, 180),
	purple  = Color3.fromRGB(180, 50, 255),
	orange  = Color3.fromRGB(255, 140, 0),
	white   = Color3.fromRGB(255, 255, 255),
}

return function(context, players, colorArg)
	local affectedPlayers = 0
	local colorLower = string.lower(colorArg or "cyan")

	-- 끄기 옵션 처리 ("off", "false", "reset" 입력 시)
	local isTurningOff = (colorLower == "off" or colorLower == "false" or colorLower == "reset")
	local neonColor = COLOR_MAP[colorLower] or COLOR_MAP["cyan"]

	for _, player in ipairs(players) do
		local character = player.Character
		if character then
			if not isTurningOff then
				-- [1] 네온 상태 적용
				for _, obj in ipairs(character:GetDescendants()) do
					if obj:IsA("BasePart") then
						-- 기존 속성 백업
						if not obj:FindFirstChild("OriginalColor") then
							local colorVal = Instance.new("Color3Value")
							colorVal.Name = "OriginalColor"
							colorVal.Value = obj.Color
							colorVal.Parent = obj

							local matVal = Instance.new("StringValue")
							matVal.Name = "OriginalMaterial"
							matVal.Value = obj.Material.Name
							matVal.Parent = obj
						end

						-- 네온 재질 및 색상 적용
						obj.Color = neonColor
						obj.Material = Enum.Material.Neon

						-- MeshPart 텍스처 지우기 (몸통 옷 모양 가리기)
						if obj:IsA("MeshPart") then
							if not obj:FindFirstChild("OriginalTexture") then
								local texVal = Instance.new("StringValue")
								texVal.Name = "OriginalTexture"
								texVal.Value = obj.TextureID
								texVal.Parent = obj
							end
							obj.TextureID = ""
						end

						-- 셔츠, 바지 등 의상 텍스처 숨기기
					elseif obj:IsA("Clothing") or obj:IsA("ShirtGraphic") then
						if not obj:FindFirstChild("WasHidden") then
							local boolVal = Instance.new("BoolValue")
							boolVal.Name = "WasHidden"
							boolVal.Value = true
							boolVal.Parent = obj
						end
						obj.Parent = nil

						-- 얼굴 데칼 숨기기
					elseif obj:IsA("Decal") and obj.Name == "face" then
						obj.Transparency = 1
					end
				end
			else
				-- [2] 원래 상태로 복구
				for _, obj in ipairs(character:GetDescendants()) do
					if obj:IsA("BasePart") then
						local origColor = obj:FindFirstChild("OriginalColor")
						local origMat = obj:FindFirstChild("OriginalMaterial")

						if origColor and origMat then
							obj.Color = origColor.Value
							local success, enumMat = pcall(function()
								return Enum.Material[origMat.Value]
							end)
							obj.Material = (success and enumMat) and enumMat or Enum.Material.Plastic

							origColor:Destroy()
							origMat:Destroy()
						end

						local origTex = obj:FindFirstChild("OriginalTexture")
						if origTex then
							obj.TextureID = origTex.Value
							origTex:Destroy()
						end

					elseif obj:IsA("Decal") and obj.Name == "face" then
						obj.Transparency = 0
					end
				end
			end

			affectedPlayers = affectedPlayers + 1
		end
	end

	if not isTurningOff then
		return string.format("Turned %d player(s) into %s neon!", affectedPlayers, colorLower)
	else
		return string.format("Reset neon effect for %d player(s).", affectedPlayers)
	end
end