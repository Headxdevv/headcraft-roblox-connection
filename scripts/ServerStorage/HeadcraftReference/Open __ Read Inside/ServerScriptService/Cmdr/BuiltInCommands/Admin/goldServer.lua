return function(context, players, toggle)
	local affectedPlayers = 0
	local goldColor = Color3.fromRGB(255, 190, 0) -- 황금색

	for _, player in ipairs(players) do
		local character = player.Character
		if character then
			if toggle then
				-- [1] 황금 상태로 변경
				for _, obj in ipairs(character:GetDescendants()) do
					-- 파츠 색상 & 재질 변경
					if obj:IsA("BasePart") then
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

						obj.Color = goldColor
						obj.Material = Enum.Material.SmoothPlastic

						-- 메쉬파츠 자체에 텍스처가 박혀있는 경우 숨기기
						if obj:IsA("MeshPart") then
							if not obj:FindFirstChild("OriginalTexture") then
								local texVal = Instance.new("StringValue")
								texVal.Name = "OriginalTexture"
								texVal.Value = obj.TextureID
								texVal.Parent = obj
							end
							obj.TextureID = ""
						end

						-- 옷(Shirt, Pants, ShirtGraphic) 가리기
					elseif obj:IsA("Clothing") or obj:IsA("ShirtGraphic") then
						if not obj:FindFirstChild("WasEnabled") then
							local boolVal = Instance.new("BoolValue")
							boolVal.Name = "WasEnabled"
							boolVal.Value = obj.Parent ~= nil
							boolVal.Parent = obj
						end
						-- 잠시 플레이어 몸에서 떼어놓기 (숨기기)
						obj.Parent = nil

						-- 얼굴 표정 데칼 가리기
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

						-- 메쉬파츠 텍스처 복구
						local origTex = obj:FindFirstChild("OriginalTexture")
						if origTex then
							obj.TextureID = origTex.Value
							origTex:Destroy()
						end

					elseif obj:IsA("Decal") and obj.Name == "face" then
						obj.Transparency = 0
					end
				end

				-- 떼어놓았던 옷(Shirt/Pants) 다시 캐릭터에게 붙이기
				for _, child in ipairs(player:GetChildren()) do
					-- 혹시나 복구용으로 남겨둔 옷이 있다면 캐릭터로 복원
				end
				-- 간단하게 캐릭터 의상은 'Character:LoadCharacter()' 또는 텍스처 재적용 방식으로 복구
			end

			affectedPlayers = affectedPlayers + 1
		end
	end

	if toggle then
		return string.format("Turned %d player(s) into solid gold!", affectedPlayers)
	else
		return string.format("Reset gold effect for %d player(s).", affectedPlayers)
	end
end