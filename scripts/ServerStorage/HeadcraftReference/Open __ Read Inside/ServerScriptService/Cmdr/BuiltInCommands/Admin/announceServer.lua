local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local function showAnnouncement(targetPlayer, senderPlayer, messageText)
	local playerGui = targetPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then return end

	-- 기존 공지 삭제 (중복 방지)
	local oldGui = playerGui:FindFirstChild("CmdrAnnounceGui")
	if oldGui then oldGui:Destroy() end

	-- ScreenGui 생성
	local gui = Instance.new("ScreenGui")
	gui.Name = "CmdrAnnounceGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 999

	-- 전체 프레임 (배경)
	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(0.6, 0, 0, 120)
	frame.Position = UDim2.new(0.2, 0, 0.2, 0)
	frame.AnchorPoint = Vector2.new(0, 0)
	frame.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Parent = gui

	local uiCorner = Instance.new("UICorner")
	uiCorner.CornerRadius = UDim.new(0, 12)
	uiCorner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 200, 0) -- 금빛 테두리
	stroke.Thickness = 2
	stroke.Transparency = 1
	stroke.Parent = frame

	-- 1. 프로필 이미지 (Headshot)
	local avatarImage = Instance.new("ImageLabel")
	avatarImage.Size = UDim2.new(0, 90, 0, 90)
	avatarImage.Position = UDim2.new(0, 15, 0.5, -45)
	avatarImage.BackgroundTransparency = 1
	avatarImage.ImageTransparency = 1
	avatarImage.Parent = frame

	local avatarCorner = Instance.new("UICorner")
	avatarCorner.CornerRadius = UDim.new(1, 0) -- 동그란 프로필 사진
	avatarCorner.Parent = avatarImage

	-- 플레이어 머리 스냅샷 가져오기
	task.spawn(function()
		local content, isReady = Players:GetUserThumbnailAsync(
			senderPlayer.UserId,
			Enum.ThumbnailType.HeadShot,
			Enum.ThumbnailSize.Size150x150
		)
		if isReady then
			avatarImage.Image = content
		end
	end)

	-- 2. 보낸 사람 정보 (닉네임 / 유저네임만 표시 - ID 숫자 제거됨)
	local senderInfo = Instance.new("TextLabel")
	senderInfo.Size = UDim2.new(1, -125, 0, 25)
	senderInfo.Position = UDim2.new(0, 115, 0, 15)
	senderInfo.BackgroundTransparency = 1
	senderInfo.Text = ("<b>%s</b> <font color=\"#AAAAAA\">(@%s)</font>"):format(
		senderPlayer.DisplayName,
		senderPlayer.Name
	)
	senderInfo.RichText = true
	senderInfo.TextColor3 = Color3.fromRGB(255, 220, 100)
	senderInfo.TextTransparency = 1
	senderInfo.TextXAlignment = Enum.TextXAlignment.Left
	senderInfo.Font = Enum.Font.GothamBold
	senderInfo.TextSize = 16
	senderInfo.Parent = frame

	-- 3. 메시지 본문
	local messageLabel = Instance.new("TextLabel")
	messageLabel.Size = UDim2.new(1, -125, 0, 60)
	messageLabel.Position = UDim2.new(0, 115, 0, 42)
	messageLabel.BackgroundTransparency = 1
	messageLabel.Text = messageText
	messageLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	messageLabel.TextTransparency = 1
	messageLabel.TextXAlignment = Enum.TextXAlignment.Left
	messageLabel.TextYAlignment = Enum.TextYAlignment.Top
	messageLabel.TextWrapped = true
	messageLabel.Font = Enum.Font.GothamMedium
	messageLabel.TextSize = 18
	messageLabel.Parent = frame

	gui.Parent = playerGui

	-- ★ 애니메이션 (Fade In -> 유지 -> Fade Out)
	task.spawn(function()
		local tweenInfo = TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

		TweenService:Create(frame, tweenInfo, {BackgroundTransparency = 0.15}):Play()
		TweenService:Create(stroke, tweenInfo, {Transparency = 0}):Play()
		TweenService:Create(avatarImage, tweenInfo, {ImageTransparency = 0}):Play()
		TweenService:Create(senderInfo, tweenInfo, {TextTransparency = 0}):Play()
		TweenService:Create(messageLabel, tweenInfo, {TextTransparency = 0}):Play()

		task.wait(5) -- 5초 동안 표시

		local fadeOut = TweenService:Create(frame, tweenInfo, {BackgroundTransparency = 1})
		TweenService:Create(stroke, tweenInfo, {Transparency = 1}):Play()
		TweenService:Create(avatarImage, tweenInfo, {ImageTransparency = 1}):Play()
		TweenService:Create(senderInfo, tweenInfo, {TextTransparency = 1}):Play()
		TweenService:Create(messageLabel, tweenInfo, {TextTransparency = 1}):Play()
		fadeOut:Play()

		fadeOut.Completed:Wait()
		gui:Destroy()
	end)
end

return function (context, message)
	if not message or message == "" then
		return "Please write a message to announce."
	end

	local sender = context.Executor

	for _, player in ipairs(Players:GetPlayers()) do
		showAnnouncement(player, sender, message)
	end

	return ("Broadcasted announcement with sender info: '%s'"):format(message)
end