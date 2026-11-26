-- ================================================================
--  ADMIN PANEL CLIENT SCRIPT
--  Place in: StarterPlayerScripts as a LocalScript
-- ================================================================

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")
local UserInputService  = game:GetService("UserInputService")
local RunService        = game:GetService("RunService")
local ContentProvider   = game:GetService("ContentProvider")

local player = Players.LocalPlayer
local pGui   = player:WaitForChild("PlayerGui")

local remotes = ReplicatedStorage:WaitForChild("AdminRemotes", 15)
if not remotes then return warn("[AdminClient] Remotes not found!") end

local RE_Execute  = remotes:WaitForChild("ExecuteCommand")
local RE_Feedback = remotes:WaitForChild("Feedback")
local RE_Event    = remotes:WaitForChild("ExecuteEvent")
local RF_GetRank  = remotes:WaitForChild("GetRank")
local RF_GetEvts  = remotes:WaitForChild("GetEvents")

-- Styled announcement remote
local MessageEvent = ReplicatedStorage:WaitForChild("MessageEvent", 15)

local myRank = RF_GetRank:InvokeServer()
local RANK_NAMES  = {[0]="Player",[1]="Mod",[2]="Admin",[3]="Owner"}
local RANK_COLORS = {
	[0]=Color3.fromRGB(150,150,150),
	[1]=Color3.fromRGB(80,210,120),
	[2]=Color3.fromRGB(90,150,255),
	[3]=Color3.fromRGB(255,195,50),
}

-- ── SOUNDS ──────────────────────────────────────────────────────
local SFX = {
	click   = "rbxassetid://6895079853",
	open    = "rbxassetid://6042053626",
	success = "rbxassetid://4612364468",
	error_  = "rbxassetid://2865227271",
}
local function playSound(id)
	local s = Instance.new("Sound")
	s.SoundId=id; s.Volume=0.35
	s.Parent=pGui; s:Play()
	game:GetService("Debris"):AddItem(s,4)
end

-- ── TWEEN ────────────────────────────────────────────────────────
local function tw(obj, props, t, style, dir)
	return TweenService:Create(obj,
		TweenInfo.new(t or 0.2,
			style or Enum.EasingStyle.Quart,
			dir   or Enum.EasingDirection.Out),
		props)
end

-- ── UI HELPERS ───────────────────────────────────────────────────
local function corner(p, r)
	local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,r or 8); c.Parent=p
end
local function stroke(p, col, th)
	local s=Instance.new("UIStroke"); s.Color=col or Color3.fromRGB(60,60,70)
	s.Thickness=th or 1; s.Parent=p
end
local function uipad(p, t, b, l, r)
	local u=Instance.new("UIPadding")
	u.PaddingTop=UDim.new(0,t or 0); u.PaddingBottom=UDim.new(0,b or 0)
	u.PaddingLeft=UDim.new(0,l or 0); u.PaddingRight=UDim.new(0,r or 0)
	u.Parent=p
end

-- ================================================================
--  SCREEN GUI
-- ================================================================
local sg = Instance.new("ScreenGui")
sg.Name="CmdrGui"; sg.ResetOnSpawn=false
sg.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
sg.IgnoreGuiInset=true; sg.Parent=pGui

local BAR_W = 480

-- ================================================================
--  STYLED ANNOUNCEMENT SYSTEM (from @simplyIeaf1)
-- ================================================================
local SPACING = 8

if MessageEvent then
	MessageEvent.OnClientEvent:Connect(function(message)
		local existingGui = pGui:FindFirstChild("Message")
		if existingGui then existingGui:Destroy() end

		local username    = type(message)=="table" and message.username or "Unknown"
		local messageText = type(message)=="table" and message.text    or tostring(message)
		if #messageText > 100 then messageText = messageText:sub(1,97).."..." end

		local gui = Instance.new("ScreenGui")
		gui.Name            = "Message"
		gui.IgnoreGuiInset  = false
		gui.ResetOnSpawn    = false
		gui.ZIndexBehavior  = Enum.ZIndexBehavior.Sibling
		gui.Parent          = pGui

		local uiScale = Instance.new("UIScale")
		uiScale.Parent = gui

		local frame = Instance.new("Frame")
		frame.AnchorPoint       = Vector2.new(0.5,0)
		frame.Position          = UDim2.new(0.5,0,-0.2,0)
		frame.BackgroundTransparency = 1
		frame.BorderSizePixel   = 0
		frame.Size              = UDim2.new(0,400,0,60)
		frame.AutomaticSize     = Enum.AutomaticSize.Y
		frame.ClipsDescendants  = false
		frame.ZIndex            = 10
		frame.Parent            = gui

		local sizeConstraint = Instance.new("UISizeConstraint")
		sizeConstraint.MaxSize = Vector2.new(800,math.huge)
		sizeConstraint.MinSize = Vector2.new(200,0)
		sizeConstraint.Parent  = frame

		local frameCorner = Instance.new("UICorner")
		frameCorner.CornerRadius = UDim.new(0,12)
		frameCorner.Parent       = frame

		local padding = Instance.new("UIPadding")
		padding.PaddingTop    = UDim.new(0,12)
		padding.PaddingBottom = UDim.new(0,12)
		padding.PaddingLeft   = UDim.new(0,16)
		padding.PaddingRight  = UDim.new(0,16)
		padding.Parent        = frame

		local layout = Instance.new("UIListLayout")
		layout.FillDirection        = Enum.FillDirection.Horizontal
		layout.HorizontalAlignment  = Enum.HorizontalAlignment.Center
		layout.VerticalAlignment    = Enum.VerticalAlignment.Center
		layout.SortOrder            = Enum.SortOrder.LayoutOrder
		layout.Padding              = UDim.new(0,SPACING)
		layout.Parent               = frame

		-- Username label
		local usernameLabel = Instance.new("TextLabel")
		usernameLabel.Size                = UDim2.new(0,0,0,0)
		usernameLabel.AutomaticSize       = Enum.AutomaticSize.XY
		usernameLabel.BackgroundTransparency = 1
		usernameLabel.Text               = username
		usernameLabel.TextWrapped        = false
		usernameLabel.TextScaled         = false
		usernameLabel.TextSize           = 20
		usernameLabel.Font               = Enum.Font.GothamBold
		usernameLabel.TextColor3         = Color3.new(1,1,1)
		usernameLabel.TextXAlignment     = Enum.TextXAlignment.Center
		usernameLabel.TextYAlignment     = Enum.TextYAlignment.Center
		usernameLabel.TextTransparency   = 1
		usernameLabel.ZIndex             = 10
		usernameLabel.LayoutOrder        = 1
		usernameLabel.Parent             = frame

		local usernameTextSize = Instance.new("UITextSizeConstraint")
		usernameTextSize.MaxTextSize = 24
		usernameTextSize.MinTextSize = 14
		usernameTextSize.Parent      = usernameLabel

		local usernameStroke = Instance.new("UIStroke")
		usernameStroke.Color       = Color3.new(0,0,0)
		usernameStroke.Thickness   = 2
		usernameStroke.Transparency = 0
		usernameStroke.Parent      = usernameLabel

		-- Verified icon
		local verifiedIcon = Instance.new("ImageLabel")
		verifiedIcon.Size               = UDim2.new(0,20,0,20)
		verifiedIcon.BackgroundTransparency = 1
		verifiedIcon.ImageTransparency  = 1
		verifiedIcon.ZIndex             = 10
		verifiedIcon.LayoutOrder        = 2
		verifiedIcon.Parent             = frame

		local iconAspect = Instance.new("UIAspectRatioConstraint")
		iconAspect.AspectRatio = 1
		iconAspect.Parent      = verifiedIcon

		-- Colon label
		local colonLabel = Instance.new("TextLabel")
		colonLabel.Size               = UDim2.new(0,0,0,0)
		colonLabel.AutomaticSize      = Enum.AutomaticSize.XY
		colonLabel.BackgroundTransparency = 1
		colonLabel.Text               = ":"
		colonLabel.TextWrapped        = false
		colonLabel.TextScaled         = false
		colonLabel.TextSize           = 20
		colonLabel.Font               = Enum.Font.GothamBold
		colonLabel.TextColor3         = Color3.new(1,1,1)
		colonLabel.TextXAlignment     = Enum.TextXAlignment.Center
		colonLabel.TextYAlignment     = Enum.TextYAlignment.Center
		colonLabel.TextTransparency   = 1
		colonLabel.ZIndex             = 10
		colonLabel.LayoutOrder        = 3
		colonLabel.Parent             = frame

		local colonTextSize = Instance.new("UITextSizeConstraint")
		colonTextSize.MaxTextSize = 24
		colonTextSize.MinTextSize = 14
		colonTextSize.Parent      = colonLabel

		local colonStroke = Instance.new("UIStroke")
		colonStroke.Color       = Color3.new(0,0,0)
		colonStroke.Thickness   = 2
		colonStroke.Transparency = 0
		colonStroke.Parent      = colonLabel

		-- Message label
		local textLabel = Instance.new("TextLabel")
		textLabel.Size               = UDim2.new(0,0,0,0)
		textLabel.AutomaticSize      = Enum.AutomaticSize.XY
		textLabel.BackgroundTransparency = 1
		textLabel.Text               = " "..messageText
		textLabel.TextWrapped        = true
		textLabel.TextScaled         = false
		textLabel.TextSize           = 20
		textLabel.Font               = Enum.Font.GothamBold
		textLabel.TextColor3         = Color3.new(1,1,1)
		textLabel.TextXAlignment     = Enum.TextXAlignment.Left
		textLabel.TextYAlignment     = Enum.TextYAlignment.Center
		textLabel.TextTransparency   = 1
		textLabel.ZIndex             = 10
		textLabel.LayoutOrder        = 4
		textLabel.Parent             = frame

		local textSizeConstraint = Instance.new("UISizeConstraint")
		textSizeConstraint.MaxSize = Vector2.new(500,math.huge)
		textSizeConstraint.Parent  = textLabel

		local textTextSize = Instance.new("UITextSizeConstraint")
		textTextSize.MaxTextSize = 24
		textTextSize.MinTextSize = 14
		textTextSize.Parent      = textLabel

		local textStroke = Instance.new("UIStroke")
		textStroke.Color       = Color3.new(0,0,0)
		textStroke.Thickness   = 2
		textStroke.Transparency = 0
		textStroke.Parent      = textLabel

		-- Load verified icon
		local assetId      = "105931397495778"
		local primaryAsset = "rbxthumb://type=Asset&id="..assetId.."&w=150&h=150"
		local success, _   = pcall(function()
			ContentProvider:PreloadAsync({primaryAsset}, 2)
		end)
		verifiedIcon.Image = success and primaryAsset or primaryAsset

		-- Animate IN
		local slideIn       = TweenService:Create(frame,   TweenInfo.new(0.5,Enum.EasingStyle.Quad,Enum.EasingDirection.Out), {Position=UDim2.new(0.5,0,0.05,0)})
		local iconFadeIn    = TweenService:Create(verifiedIcon,  TweenInfo.new(0.5), {ImageTransparency=0})
		local usernameFadeIn= TweenService:Create(usernameLabel, TweenInfo.new(0.5), {TextTransparency=0})
		local colonFadeIn   = TweenService:Create(colonLabel,    TweenInfo.new(0.5), {TextTransparency=0})
		local textFadeIn    = TweenService:Create(textLabel,     TweenInfo.new(0.5), {TextTransparency=0})

		slideIn:Play()
		iconFadeIn:Play()
		usernameFadeIn:Play()
		colonFadeIn:Play()
		textFadeIn:Play()
		playSound(SFX.open)

		task.wait(7)

		-- Animate OUT
		local slideOut       = TweenService:Create(frame,   TweenInfo.new(0.5,Enum.EasingStyle.Quad,Enum.EasingDirection.In), {Position=UDim2.new(0.5,0,-0.2,0)})
		local iconFadeOut    = TweenService:Create(verifiedIcon,  TweenInfo.new(0.5), {ImageTransparency=1})
		local usernameFadeOut= TweenService:Create(usernameLabel, TweenInfo.new(0.5), {TextTransparency=1})
		local colonFadeOut   = TweenService:Create(colonLabel,    TweenInfo.new(0.5), {TextTransparency=1})
		local textFadeOut    = TweenService:Create(textLabel,     TweenInfo.new(0.5), {TextTransparency=1})

		slideOut:Play()
		iconFadeOut:Play()
		usernameFadeOut:Play()
		colonFadeOut:Play()
		textFadeOut:Play()

		slideOut.Completed:Connect(function()
			task.defer(function() gui:Destroy() end)
		end)
	end)
end

-- ================================================================
--  CMDR TOGGLE BUTTON  (small black pill, bottom-left)
-- ================================================================
local toggleBtn = Instance.new("TextButton")
toggleBtn.Size             = UDim2.new(0,62,0,26)
toggleBtn.Position         = UDim2.new(0,10,1,-38)
toggleBtn.BackgroundColor3 = Color3.fromRGB(6,6,8)
toggleBtn.TextColor3       = Color3.fromRGB(200,200,200)
toggleBtn.Text             = "cmdr"
toggleBtn.Font             = Enum.Font.GothamBold
toggleBtn.TextSize         = 12
toggleBtn.BorderSizePixel  = 0
toggleBtn.Parent           = sg
corner(toggleBtn,13)
stroke(toggleBtn,Color3.fromRGB(50,50,58),1)

local dot = Instance.new("Frame")
dot.Size=UDim2.new(0,5,0,5); dot.Position=UDim2.new(1,-9,0,5)
dot.BackgroundColor3=RANK_COLORS[myRank]; dot.BorderSizePixel=0
dot.Parent=toggleBtn; corner(dot,3)

toggleBtn.MouseEnter:Connect(function()
	tw(toggleBtn,{BackgroundColor3=Color3.fromRGB(18,18,22)},0.12):Play()
end)
toggleBtn.MouseLeave:Connect(function()
	tw(toggleBtn,{BackgroundColor3=Color3.fromRGB(6,6,8)},0.12):Play()
end)

-- ================================================================
--  COMMAND BAR
-- ================================================================
local barContainer = Instance.new("Frame")
barContainer.Name             = "CmdrBar"
barContainer.AnchorPoint      = Vector2.new(0.5,0)
barContainer.Size             = UDim2.new(0,BAR_W,0,38)
barContainer.Position         = UDim2.new(0.5,0,0,8)
barContainer.BackgroundColor3 = Color3.fromRGB(8,8,11)
barContainer.BorderSizePixel  = 0
barContainer.Visible          = false
barContainer.Parent           = sg
corner(barContainer,10)
stroke(barContainer,Color3.fromRGB(55,55,68),1)

local rankTag = Instance.new("TextLabel")
rankTag.Size             = UDim2.new(0,52,1,-10)
rankTag.Position         = UDim2.new(0,6,0,5)
rankTag.BackgroundColor3 = Color3.fromRGB(16,16,20)
rankTag.TextColor3       = RANK_COLORS[myRank]
rankTag.Text             = RANK_NAMES[myRank] or "Player"
rankTag.Font             = Enum.Font.GothamBold
rankTag.TextSize         = 9
rankTag.BorderSizePixel  = 0
rankTag.Parent           = barContainer
corner(rankTag,6)

local cmdInput = Instance.new("TextBox")
cmdInput.Size             = UDim2.new(1,-120,1,-10)
cmdInput.Position         = UDim2.new(0,62,0,5)
cmdInput.BackgroundTransparency = 1
cmdInput.TextColor3       = Color3.fromRGB(230,230,235)
cmdInput.PlaceholderText  = "enter command..."
cmdInput.PlaceholderColor3= Color3.fromRGB(75,75,90)
cmdInput.Font             = Enum.Font.Gotham
cmdInput.TextSize         = 13
cmdInput.TextXAlignment   = Enum.TextXAlignment.Left
cmdInput.ClearTextOnFocus = false
cmdInput.Parent           = barContainer

local runBtn = Instance.new("TextButton")
runBtn.Size              = UDim2.new(0,44,0,24)
runBtn.Position          = UDim2.new(1,-50,0.5,-12)
runBtn.BackgroundColor3  = Color3.fromRGB(55,110,255)
runBtn.TextColor3        = Color3.fromRGB(255,255,255)
runBtn.Text              = "▶"
runBtn.Font              = Enum.Font.GothamBold
runBtn.TextSize          = 13
runBtn.BorderSizePixel   = 0
runBtn.Parent            = barContainer
corner(runBtn,7)

-- ================================================================
--  AUTOCOMPLETE DROPDOWN
-- ================================================================
local ALL_CMDS = {
	"kick","ban","tempban","unban","mute","unmute",
	"warn","warnings","clearwarnings","logs","chatlogs",
	"kill","respawn","heal","damage","god","ungod",
	"freeze","unfreeze","speed","jump","sit","unsit",
	"bring","goto","teleport","tpall","tpto",
	"shutdown","restart","rejoin","lockserver","unlockserver",
	"announce","hint","time","day","night","gravity",
	"give","giveall","removetools","forcefield","unforcefield",
	"fly","unfly","invisible","visible","sparkles","unsparkles",
	"fire","unfire","explode","dance",
	"admin","unadmin","mod","unmod","owner","unowner","rank","perms",
	"events","event","help",
}
local CMD_HINTS = {
	kick="<player> <reason>", ban="<player> <reason>",
	tempban="<player> <secs> <reason>", unban="<player>",
	mute="<player>", unmute="<player>",
	warn="<player> <reason>", warnings="<player>",
	clearwarnings="<player>", logs="", chatlogs="",
	kill="<player>", respawn="<player>", heal="<player>",
	damage="<player> <amount>", god="<player>", ungod="<player>",
	freeze="<player>", unfreeze="<player>",
	speed="<player> <num>", jump="<player> <num>",
	sit="<player>", unsit="<player>",
	bring="<player>", goto_="<player>",
	teleport="<p1> <p2>", tpall="", tpto="<placeId>",
	shutdown="", restart="", rejoin="", lockserver="", unlockserver="",
	announce="<message>", hint="<message>",
	time="<0-24>", day="", night="", gravity="<num>",
	give="<player> <tool>", giveall="<tool>",
	removetools="<player>", forcefield="<player>", unforcefield="<player>",
	fly="<player>", unfly="<player>", invisible="<player>", visible="<player>",
	sparkles="<player>", unsparkles="<player>",
	fire="<player>", unfire="<player>", explode="<player>", dance="<player>",
	admin="<player>", unadmin="<player>",
	mod="<player>", unmod="<player>",
	owner="<player>", unowner="<player>",
	rank="<player> <0-3>", perms="<player>",
	events="", event="<global|server> <name>", help="[command]",
}

local MAX_SUG = 6

local dropdown = Instance.new("Frame")
dropdown.AnchorPoint      = Vector2.new(0.5,0)
dropdown.Size             = UDim2.new(0,BAR_W,0,0)
dropdown.Position         = UDim2.new(0.5,0,0,50)
dropdown.BackgroundColor3 = Color3.fromRGB(10,10,14)
dropdown.BorderSizePixel  = 0
dropdown.ClipsDescendants = true
dropdown.Visible          = false
dropdown.Parent           = sg
corner(dropdown,10)
stroke(dropdown,Color3.fromRGB(50,50,62),1)

local dropLayout = Instance.new("UIListLayout")
dropLayout.SortOrder = Enum.SortOrder.LayoutOrder
dropLayout.Parent    = dropdown
uipad(dropdown,4,4,0,0)

local dropItems  = {}
local hintLabels = {}

for i = 1, MAX_SUG do
	local item = Instance.new("TextButton")
	item.Size              = UDim2.new(1,0,0,32)
	item.BackgroundColor3  = Color3.fromRGB(10,10,14)
	item.BorderSizePixel   = 0
	item.TextXAlignment    = Enum.TextXAlignment.Left
	item.Font              = Enum.Font.Gotham
	item.TextSize          = 12
	item.TextColor3        = Color3.fromRGB(200,200,215)
	item.Text              = ""
	item.Visible           = false
	item.LayoutOrder       = i
	item.Parent            = dropdown
	uipad(item,0,0,12,8)

	item.MouseEnter:Connect(function()
		tw(item,{BackgroundColor3=Color3.fromRGB(22,22,30)},0.1):Play()
	end)
	item.MouseLeave:Connect(function()
		tw(item,{BackgroundColor3=Color3.fromRGB(10,10,14)},0.1):Play()
	end)
	dropItems[i] = item

	local h = Instance.new("TextLabel")
	h.Size              = UDim2.new(0.55,0,1,0)
	h.Position          = UDim2.new(0.45,0,0,0)
	h.BackgroundTransparency = 1
	h.TextColor3        = Color3.fromRGB(80,80,100)
	h.Font              = Enum.Font.Gotham
	h.TextSize          = 10
	h.TextXAlignment    = Enum.TextXAlignment.Right
	h.TextTruncate      = Enum.TextTruncate.AtEnd
	h.Text              = ""
	h.Parent            = item
	hintLabels[i]       = h
end

local function updateDropdown(query)
	query = query:lower():gsub("^%s+","")
	local matches = {}
	if query ~= "" then
		for _, cmd in ipairs(ALL_CMDS) do
			if cmd:sub(1,#query)==query or cmd:find(query,1,true) then
				table.insert(matches, cmd)
				if #matches >= MAX_SUG then break end
			end
		end
	end
	for i = 1, MAX_SUG do
		if matches[i] then
			dropItems[i].Text    = "  "..matches[i]
			hintLabels[i].Text   = CMD_HINTS[matches[i]] or ""
			dropItems[i].Visible = true
		else
			dropItems[i].Text    = ""
			dropItems[i].Visible = false
		end
	end
	local count = #matches
	if count > 0 then
		dropdown.Visible = true
		tw(dropdown,{Size=UDim2.new(0,BAR_W,0,count*32+8)},0.15):Play()
	else
		tw(dropdown,{Size=UDim2.new(0,BAR_W,0,0)},0.12):Play()
		task.delay(0.12, function() dropdown.Visible=false end)
	end
end

for i = 1, MAX_SUG do
	local idx = i
	dropItems[i].MouseButton1Click:Connect(function()
		local cmd = dropItems[idx].Text:gsub("^%s+","")
		cmdInput.Text = cmd.." "
		cmdInput:CaptureFocus()
		playSound(SFX.click)
		tw(dropdown,{Size=UDim2.new(0,BAR_W,0,0)},0.12):Play()
		task.delay(0.12, function() dropdown.Visible=false end)
	end)
end

cmdInput:GetPropertyChangedSignal("Text"):Connect(function()
	local txt = cmdInput.Text
	local firstWord = txt:match("^(%S+)")
	if firstWord and #txt > 0 then
		updateDropdown(firstWord)
	else
		tw(dropdown,{Size=UDim2.new(0,BAR_W,0,0)},0.1):Play()
		task.delay(0.1, function() dropdown.Visible=false end)
	end
end)

-- ================================================================
--  QUICK COMMAND TRAY
-- ================================================================
local trayContainer = Instance.new("Frame")
trayContainer.Name             = "QuickTray"
trayContainer.AnchorPoint      = Vector2.new(0.5,0)
trayContainer.Size             = UDim2.new(0,BAR_W,0,34)
trayContainer.Position         = UDim2.new(0.5,0,0,52)
trayContainer.BackgroundTransparency = 1
trayContainer.Visible          = false
trayContainer.Parent           = sg

local trayScroll = Instance.new("ScrollingFrame")
trayScroll.Size                   = UDim2.new(1,0,1,0)
trayScroll.BackgroundTransparency = 1
trayScroll.BorderSizePixel        = 0
trayScroll.ScrollBarThickness     = 0
trayScroll.ScrollingDirection     = Enum.ScrollingDirection.X
trayScroll.AutomaticCanvasSize    = Enum.AutomaticSize.X
trayScroll.CanvasSize             = UDim2.new(0,0,0,0)
trayScroll.Parent                 = trayContainer

local trayLayout = Instance.new("UIListLayout")
trayLayout.FillDirection  = Enum.FillDirection.Horizontal
trayLayout.Padding        = UDim.new(0,4)
trayLayout.SortOrder      = Enum.SortOrder.LayoutOrder
trayLayout.Parent         = trayScroll
uipad(trayScroll,0,0,2,2)

local QUICK_CMDS = {
	{"heal","💚",Color3.fromRGB(25,140,65)},
	{"kill","💀",Color3.fromRGB(160,25,25)},
	{"kick","🔨",Color3.fromRGB(170,55,20)},
	{"ban","🚫",Color3.fromRGB(150,15,15)},
	{"mute","🔇",Color3.fromRGB(150,80,15)},
	{"god","⭐",Color3.fromRGB(170,145,10)},
	{"freeze","🧊",Color3.fromRGB(40,110,185)},
	{"bring","📍",Color3.fromRGB(35,95,170)},
	{"fly","✈️",Color3.fromRGB(25,130,210)},
	{"sparkles","✨",Color3.fromRGB(160,60,180)},
	{"fire","🔥",Color3.fromRGB(200,65,15)},
	{"explode","💥",Color3.fromRGB(185,80,15)},
	{"day","☀️",Color3.fromRGB(185,145,15)},
	{"night","🌙",Color3.fromRGB(35,35,90)},
	{"events","🎉",Color3.fromRGB(180,50,130)},
	{"logs","📋",Color3.fromRGB(45,80,120)},
	{"announce","📢",Color3.fromRGB(20,105,175)},
}

for i, q in ipairs(QUICK_CMDS) do
	local b = Instance.new("TextButton")
	b.Size              = UDim2.new(0,70,0,26)
	b.BackgroundColor3  = q[3]
	b.TextColor3        = Color3.fromRGB(255,255,255)
	b.Text              = q[2].." "..q[1]
	b.Font              = Enum.Font.GothamBold
	b.TextSize          = 10
	b.BorderSizePixel   = 0
	b.LayoutOrder       = i
	b.Parent            = trayScroll
	corner(b,6)
	b.MouseButton1Click:Connect(function()
		playSound(SFX.click)
		cmdInput.Text = q[1].." "
		cmdInput:CaptureFocus()
	end)
end

-- ================================================================
--  TOAST NOTIFICATION
-- ================================================================
local function showToast(msg, isErr)
	local toast = Instance.new("Frame")
	toast.AnchorPoint      = Vector2.new(1,0)
	toast.Size             = UDim2.new(0,260,0,46)
	toast.Position         = UDim2.new(1,280,0,56)
	toast.BackgroundColor3 = isErr and Color3.fromRGB(140,22,22) or Color3.fromRGB(14,110,55)
	toast.BorderSizePixel  = 0
	toast.ZIndex           = 15
	toast.Parent           = sg
	corner(toast,9)
	stroke(toast, isErr and Color3.fromRGB(200,40,40) or Color3.fromRGB(30,180,80), 1)

	local icon = Instance.new("TextLabel")
	icon.Size=UDim2.new(0,30,1,0); icon.BackgroundTransparency=1
	icon.Text=isErr and "✕" or "✓"
	icon.TextColor3=Color3.fromRGB(255,255,255)
	icon.Font=Enum.Font.GothamBold; icon.TextSize=14
	icon.ZIndex=16; icon.Parent=toast

	local lbl = Instance.new("TextLabel")
	lbl.Size=UDim2.new(1,-38,1,0); lbl.Position=UDim2.new(0,32,0,0)
	lbl.BackgroundTransparency=1
	lbl.TextColor3=Color3.fromRGB(235,235,235)
	lbl.Font=Enum.Font.Gotham; lbl.TextSize=11
	lbl.TextWrapped=true; lbl.TextXAlignment=Enum.TextXAlignment.Left
	lbl.Text=msg:sub(1,120); lbl.ZIndex=16; lbl.Parent=toast

	tw(toast,{Position=UDim2.new(1,-10,0,56)},0.25,Enum.EasingStyle.Back):Play()
	task.wait(3)
	tw(toast,{Position=UDim2.new(1,280,0,56)},0.2):Play()
	task.wait(0.2); toast:Destroy()
end

-- ================================================================
--  EVENTS PANEL
-- ================================================================
local evtPanel = Instance.new("Frame")
evtPanel.AnchorPoint      = Vector2.new(0.5,0)
evtPanel.Size             = UDim2.new(0,BAR_W,0,280)
evtPanel.Position         = UDim2.new(0.5,0,0,96)
evtPanel.BackgroundColor3 = Color3.fromRGB(9,9,13)
evtPanel.BorderSizePixel  = 0
evtPanel.Visible          = false
evtPanel.ZIndex           = 8
evtPanel.Parent           = sg
corner(evtPanel,10)
stroke(evtPanel,Color3.fromRGB(180,50,130),1)

local evtHeader = Instance.new("Frame")
evtHeader.Size=UDim2.new(1,0,0,34)
evtHeader.BackgroundColor3=Color3.fromRGB(14,14,18)
evtHeader.BorderSizePixel=0; evtHeader.ZIndex=8; evtHeader.Parent=evtPanel
corner(evtHeader,10)

local evtTitleLbl = Instance.new("TextLabel")
evtTitleLbl.Size=UDim2.new(1,-44,1,0); evtTitleLbl.Position=UDim2.new(0,12,0,0)
evtTitleLbl.BackgroundTransparency=1; evtTitleLbl.Text="🎉  Events"
evtTitleLbl.TextColor3=Color3.fromRGB(230,230,235)
evtTitleLbl.Font=Enum.Font.GothamBold; evtTitleLbl.TextSize=13
evtTitleLbl.TextXAlignment=Enum.TextXAlignment.Left
evtTitleLbl.ZIndex=9; evtTitleLbl.Parent=evtHeader

local evtCloseBtn = Instance.new("TextButton")
evtCloseBtn.Size=UDim2.new(0,24,0,24); evtCloseBtn.Position=UDim2.new(1,-30,0.5,-12)
evtCloseBtn.BackgroundColor3=Color3.fromRGB(180,35,35)
evtCloseBtn.TextColor3=Color3.fromRGB(255,255,255); evtCloseBtn.Text="✕"
evtCloseBtn.Font=Enum.Font.GothamBold; evtCloseBtn.TextSize=11
evtCloseBtn.BorderSizePixel=0; evtCloseBtn.ZIndex=9; evtCloseBtn.Parent=evtHeader
corner(evtCloseBtn,6)

local evtScroll = Instance.new("ScrollingFrame")
evtScroll.Size=UDim2.new(1,-16,1,-42); evtScroll.Position=UDim2.new(0,8,0,38)
evtScroll.BackgroundTransparency=1; evtScroll.BorderSizePixel=0
evtScroll.ScrollBarThickness=3
evtScroll.ScrollBarImageColor3=Color3.fromRGB(60,60,80)
evtScroll.AutomaticCanvasSize=Enum.AutomaticSize.Y
evtScroll.CanvasSize=UDim2.new(0,0,0,0)
evtScroll.ZIndex=8; evtScroll.Parent=evtPanel

local evtList = Instance.new("UIListLayout")
evtList.Padding   = UDim.new(0,5)
evtList.SortOrder = Enum.SortOrder.LayoutOrder
evtList.Parent    = evtScroll
uipad(evtScroll,4,4,0,0)

-- ── SCOPE PICKER ─────────────────────────────────────────────────
local scopePicker = Instance.new("Frame")
scopePicker.AnchorPoint      = Vector2.new(0.5,0)
scopePicker.Size             = UDim2.new(0,280,0,114)
scopePicker.Position         = UDim2.new(0.5,0,0,96)
scopePicker.BackgroundColor3 = Color3.fromRGB(11,11,16)
scopePicker.BorderSizePixel  = 0
scopePicker.Visible          = false
scopePicker.ZIndex           = 12
scopePicker.Parent           = sg
corner(scopePicker,10)
stroke(scopePicker,Color3.fromRGB(180,50,130),1)

local spTitle = Instance.new("TextLabel")
spTitle.Size=UDim2.new(1,0,0,32); spTitle.BackgroundTransparency=1
spTitle.TextColor3=Color3.fromRGB(220,220,230)
spTitle.Font=Enum.Font.GothamBold; spTitle.TextSize=12
spTitle.Text="Choose scope"; spTitle.ZIndex=13; spTitle.Parent=scopePicker

local spGlobal = Instance.new("TextButton")
spGlobal.Size=UDim2.new(1,-16,0,30); spGlobal.Position=UDim2.new(0,8,0,34)
spGlobal.BackgroundColor3=Color3.fromRGB(180,50,130)
spGlobal.TextColor3=Color3.fromRGB(255,255,255)
spGlobal.Text="🌐  Global  (all players)"
spGlobal.Font=Enum.Font.GothamBold; spGlobal.TextSize=12
spGlobal.BorderSizePixel=0; spGlobal.ZIndex=13; spGlobal.Parent=scopePicker
corner(spGlobal,8)

local spServer = Instance.new("TextButton")
spServer.Size=UDim2.new(1,-16,0,30); spServer.Position=UDim2.new(0,8,0,72)
spServer.BackgroundColor3=Color3.fromRGB(40,70,155)
spServer.TextColor3=Color3.fromRGB(255,255,255)
spServer.Text="🖥️  Server only"
spServer.Font=Enum.Font.GothamBold; spServer.TextSize=12
spServer.BorderSizePixel=0; spServer.ZIndex=13; spServer.Parent=scopePicker
corner(spServer,8)

local pendingEvent = nil

local function openScope(name)
	pendingEvent=name; spTitle.Text="🎉  "..name
	scopePicker.Visible=true
end

spGlobal.MouseButton1Click:Connect(function()
	if pendingEvent then
		playSound(SFX.click)
		RE_Event:FireServer(pendingEvent,"Global")
		scopePicker.Visible=false; pendingEvent=nil
	end
end)
spServer.MouseButton1Click:Connect(function()
	if pendingEvent then
		playSound(SFX.click)
		RE_Event:FireServer(pendingEvent,"Server")
		scopePicker.Visible=false; pendingEvent=nil
	end
end)
evtCloseBtn.MouseButton1Click:Connect(function()
	playSound(SFX.click); evtPanel.Visible=false
end)

local function populateEvents()
	for _,c in ipairs(evtScroll:GetChildren()) do
		if not c:IsA("UILayout") and not c:IsA("UIPadding") then c:Destroy() end
	end
	local evts = RF_GetEvts:InvokeServer()
	if not evts or #evts==0 then
		local none=Instance.new("TextLabel")
		none.Size=UDim2.new(1,0,0,40); none.BackgroundTransparency=1
		none.TextColor3=Color3.fromRGB(100,100,115)
		none.Font=Enum.Font.Gotham; none.TextSize=12
		none.Text="No events configured."; none.Parent=evtScroll; return
	end
	for i,e in ipairs(evts) do
		local row=Instance.new("Frame")
		row.Size=UDim2.new(1,0,0,50)
		row.BackgroundColor3=Color3.fromRGB(16,16,22)
		row.BorderSizePixel=0; row.LayoutOrder=i; row.Parent=evtScroll
		corner(row,8)

		local nameL=Instance.new("TextLabel")
		nameL.Size=UDim2.new(1,-80,0,20); nameL.Position=UDim2.new(0,10,0,6)
		nameL.BackgroundTransparency=1; nameL.Text=e.name
		nameL.TextColor3=Color3.fromRGB(220,220,230)
		nameL.Font=Enum.Font.GothamBold; nameL.TextSize=12
		nameL.TextXAlignment=Enum.TextXAlignment.Left; nameL.Parent=row

		local descL=Instance.new("TextLabel")
		descL.Size=UDim2.new(1,-80,0,16); descL.Position=UDim2.new(0,10,0,26)
		descL.BackgroundTransparency=1
		descL.Text=e.desc.."  · "..e.duration.."s"
		descL.TextColor3=Color3.fromRGB(90,90,110)
		descL.Font=Enum.Font.Gotham; descL.TextSize=10
		descL.TextXAlignment=Enum.TextXAlignment.Left
		descL.TextTruncate=Enum.TextTruncate.AtEnd; descL.Parent=row

		local startB=Instance.new("TextButton")
		startB.Size=UDim2.new(0,62,0,32); startB.Position=UDim2.new(1,-70,0.5,-16)
		startB.BackgroundColor3=Color3.fromRGB(180,50,130)
		startB.TextColor3=Color3.fromRGB(255,255,255); startB.Text="▶ Start"
		startB.Font=Enum.Font.GothamBold; startB.TextSize=11
		startB.BorderSizePixel=0; startB.Parent=row
		corner(startB,7)
		startB.MouseButton1Click:Connect(function()
			playSound(SFX.click); evtPanel.Visible=false; openScope(e.name)
		end)
	end
end

-- ================================================================
--  FLY SYSTEM
-- ================================================================
local flying  = false
local flyBody = nil
local flyGyro = nil

local function enableFly()
	if flying then return end
	flying=true
	local char=player.Character
	if not char then return end
	local hrp=char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end

	flyBody=Instance.new("BodyVelocity")
	flyBody.Velocity=Vector3.zero; flyBody.MaxForce=Vector3.new(1e5,1e5,1e5)
	flyBody.Parent=hrp

	flyGyro=Instance.new("BodyGyro")
	flyGyro.MaxTorque=Vector3.new(1e5,1e5,1e5); flyGyro.D=100; flyGyro.Parent=hrp

	RunService.Heartbeat:Connect(function()
		if not flying then
			if flyBody and flyBody.Parent then flyBody:Destroy() end
			if flyGyro and flyGyro.Parent then flyGyro:Destroy() end
			return
		end
		local cam=workspace.CurrentCamera
		local v=Vector3.zero; local spd=40
		if UserInputService:IsKeyDown(Enum.KeyCode.W) then v=v+cam.CFrame.LookVector*spd end
		if UserInputService:IsKeyDown(Enum.KeyCode.S) then v=v-cam.CFrame.LookVector*spd end
		if UserInputService:IsKeyDown(Enum.KeyCode.A) then v=v-cam.CFrame.RightVector*spd end
		if UserInputService:IsKeyDown(Enum.KeyCode.D) then v=v+cam.CFrame.RightVector*spd end
		if UserInputService:IsKeyDown(Enum.KeyCode.Space)       then v=v+Vector3.new(0,spd,0) end
		if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then v=v-Vector3.new(0,spd,0) end
		if flyBody and flyBody.Parent then flyBody.Velocity=v end
	end)
end

local function disableFly()
	flying=false
end

-- ================================================================
--  OPEN / CLOSE BAR
-- ================================================================
local barOpen=false

local function openBar()
	barOpen=true
	barContainer.Visible=true; trayContainer.Visible=true
	barContainer.Size=UDim2.new(0,0,0,38)
	tw(barContainer,{Size=UDim2.new(0,BAR_W,0,38)},0.22,
	Enum.EasingStyle.Back,Enum.EasingDirection.Out):Play()
	playSound(SFX.open)
	task.wait(0.1); cmdInput:CaptureFocus()
end

local function closeBar()
	barOpen=false
	dropdown.Visible=false; evtPanel.Visible=false; scopePicker.Visible=false
	tw(barContainer,{Size=UDim2.new(0,0,0,38)},0.18):Play()
	task.delay(0.18,function()
		barContainer.Visible=false; trayContainer.Visible=false
	end)
end

toggleBtn.MouseButton1Click:Connect(function()
	if barOpen then closeBar() else openBar() end
end)

UserInputService.InputBegan:Connect(function(inp,gp)
	if gp then return end
	if inp.KeyCode==Enum.KeyCode.Escape and barOpen then closeBar() end
end)

-- ================================================================
--  SEND COMMAND
-- ================================================================
local function sendCmd()
	local txt=cmdInput.Text:match("^%s*(.-)%s*$")
	if txt=="" then return end
	playSound(SFX.click)
	RE_Execute:FireServer(txt)
	cmdInput.Text=""
	dropdown.Visible=false
end

runBtn.MouseButton1Click:Connect(sendCmd)
cmdInput.FocusLost:Connect(function(enter)
	if enter then sendCmd() end
end)

-- ================================================================
--  FEEDBACK HANDLER
-- ================================================================
RE_Feedback.OnClientEvent:Connect(function(msg, isErr)
	if msg=="FLY_ENABLE"  then enableFly();  showToast("✈️ Fly enabled!",false); return end
	if msg=="FLY_DISABLE" then disableFly(); showToast("Fly disabled.",false);   return end
	if msg=="OPEN_EVENTS" then
		populateEvents(); evtPanel.Visible=true; return
	end
	playSound(isErr and SFX.error_ or SFX.success)
	showToast(msg, isErr)
end)

-- ================================================================
--  DRAGGABLE BAR
-- ================================================================
local dragging,dragStart,startPos=false,nil,nil
barContainer.InputBegan:Connect(function(inp)
	if inp.UserInputType==Enum.UserInputType.MouseButton1
		or inp.UserInputType==Enum.UserInputType.Touch then
		dragging=true; dragStart=inp.Position; startPos=barContainer.Position
	end
end)
UserInputService.InputChanged:Connect(function(inp)
	if dragging and (inp.UserInputType==Enum.UserInputType.MouseMovement
		or inp.UserInputType==Enum.UserInputType.Touch) then
		local delta=inp.Position-dragStart
		barContainer.Position=UDim2.new(
			startPos.X.Scale, startPos.X.Offset+delta.X,
			startPos.Y.Scale, startPos.Y.Offset+delta.Y)
	end
end)
UserInputService.InputEnded:Connect(function(inp)
	if inp.UserInputType==Enum.UserInputType.MouseButton1
		or inp.UserInputType==Enum.UserInputType.Touch then
		dragging=false
	end
end)

print("[AdminClient] ✅ Loaded · "..player.Name.." · "..(RANK_NAMES[myRank] or "Player"))
