--!nonstrict
-- Übersicht: Serverstatus, Live-Aktivität und letzte Erkennungen.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)
local Util = require(ReplicatedStorage.Headcraft.Shared.Utilities.Util)

local Page = {}

local ACTIVITY_LIMIT = 200
local DETECTION_LIMIT = 200
local REFRESH_SECONDS = 30

local function has(ctx: any, permission: string): boolean
	if type(ctx.HasPermission) == "function" then
		local ok, result = pcall(function()
			return ctx:HasPermission(permission)
		end)
		if ok then
			return result == true
		end
	end
	if type(ctx.Has) == "function" then
		local ok, result = pcall(function()
			return ctx:Has(permission)
		end)
		if ok then
			return result == true
		end
	end
	local perms = ctx.Permissions
	if type(perms) == "table" then
		if perms["*"] == true or perms[permission] == true then
			return true
		end
		for _, value in pairs(perms) do
			if value == permission or value == "*" then
				return true
			end
		end
		local family = string.match(permission, "^([%w]+)%.")
		if family and (perms[family .. ".*"] == true) then
			return true
		end
	end
	return false
end

local function callRequest(ctx: any, action: string, args: any?): (boolean, any)
	if type(ctx.Request) == "function" then
		return ctx:Request(action, args)
	end
	if ctx.Client and type(ctx.Client.Request) == "function" then
		return ctx.Client:Request(action, args)
	end
	return false, "Request ist nicht verfügbar."
end

local function notify(ctx: any, kind: string, title: string, message: string)
	if type(ctx.Notify) == "function" then
		pcall(function()
			ctx:Notify(kind, title, message)
		end)
	end
end

local function onPush(ctx: any, channel: string, fn: (any) -> ())
	if type(ctx.OnPush) == "function" then
		return ctx:OnPush(channel, fn)
	end
	if ctx.Client and type(ctx.Client.OnPush) == "function" then
		return ctx.Client:OnPush(channel, fn)
	end
	return { Disconnect = function() end }
end

local function formatTime(timestamp: any): string
	if type(timestamp) ~= "number" then
		return "-"
	end
	local localTime = os.date("*t", timestamp)
	if type(localTime) ~= "table" then
		return "-"
	end
	return string.format("%02d:%02d:%02d", localTime.hour or 0, localTime.min or 0, localTime.sec or 0)
end

local function trimList(list: { any }, limit: number)
	while #list > limit do
		table.remove(list)
	end
end

local function severityText(severity: any): string
	local value = tostring(severity or "Information")
	return value
end

local function detectionMessage(item: any): string
	if type(item) ~= "table" then
		return "Erkennung empfangen"
	end
	local userId = tostring(item.UserId or "?")
	local category = tostring(item.Category or "Unbekannt")
	local severity = severityText(item.Severity)
	local confidence = type(item.Confidence) == "number" and math.floor(item.Confidence * 100) or 0
	return string.format("[%s] %s · Spieler %s · %d%%", severity, category, userId, confidence)
end

local function activityMessage(item: any): string
	if type(item) ~= "table" then
		return "Aktivität"
	end
	local kind = tostring(item.Kind or "Aktivität")
	local message = tostring(item.Message or "")
	if message == "" then
		message = kind
	end
	return string.format("[%s] %s", kind, message)
end

function Page.new(parentFrame: Frame, ctx: any)
	local maid = Maid.new()
	local Components = ctx.Components
	local Theme = ctx.Theme
	local visible = false
	local destroyed = false
	local loading = false
	local refreshToken = 0

	local activities: { any } = {}
	local detections: { any } = {}

	local root = Instance.new("Frame")
	root.Name = "OverviewPage"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = parentFrame

	local title = Components.Label("Übersicht", Theme.TextSize.Title, Theme.Colors.Text, true)
	title.Size = UDim2.new(1, 0, 0, 32)
	title.Parent = root

	local subtitle = Components.Label("Serverstatus, Live-Aktivität und letzte Erkennungen.", Theme.TextSize.Body, Theme.Colors.TextSecondary)
	subtitle.Position = UDim2.fromOffset(0, 30)
	subtitle.Size = UDim2.new(1, 0, 0, 20)
	subtitle.Parent = root

	local refreshButton = Components.Button("Aktualisieren", "secondary")
	refreshButton.AnchorPoint = Vector2.new(1, 0)
	refreshButton.Position = UDim2.new(1, 0, 0, 0)
	refreshButton.Size = UDim2.fromOffset(128, 34)
	refreshButton.Parent = root

	local statsRow = Components.Frame("Stats", UDim2.new(1, 0, 0, 96), Color3.new())
	statsRow.BackgroundTransparency = 1
	statsRow.Position = UDim2.fromOffset(0, 64)
	statsRow.Parent = root
	local statsLayout = Instance.new("UIListLayout")
	statsLayout.FillDirection = Enum.FillDirection.Horizontal
	statsLayout.Padding = UDim.new(0, 12)
	statsLayout.Parent = statsRow

	local function makeStat(name: string, value: string, color: Color3?)
		local card, valueLabel = Components.StatTile(name, value, color)
		card.Size = UDim2.new(0.25, -9, 1, 0)
		card.Parent = statsRow
		return valueLabel
	end

	local playersValue = makeStat("Spieler", "-", Theme.Colors.Accent)
	local uptimeValue = makeStat("Uptime", "-", Theme.Colors.Text)
	local detectionsValue = makeStat("Erkennungen (1h)", "-", Theme.Colors.Warning)
	local moderatorsValue = makeStat("Moderatoren online", "-", Theme.Colors.Success)

	local content = Components.Frame("Content", UDim2.new(1, 0, 1, -176), Color3.new())
	content.BackgroundTransparency = 1
	content.Position = UDim2.fromOffset(0, 176)
	content.Parent = root

	local leftCard = Components.Card("Live-Aktivität")
	leftCard.Size = UDim2.new(0.58, -8, 1, 0)
	leftCard.Parent = content

	local rightCard = Components.Card("Letzte Erkennungen")
	rightCard.Position = UDim2.new(0.58, 8, 0, 0)
	rightCard.Size = UDim2.new(0.42, -8, 1, 0)
	rightCard.Parent = content

	local leftBody = Components.Frame("Body", UDim2.new(1, -32, 1, -56), Color3.new())
	leftBody.BackgroundTransparency = 1
	leftBody.Position = UDim2.fromOffset(16, 44)
	leftBody.Parent = leftCard

	local rightBody = Components.Frame("Body", UDim2.new(1, -32, 1, -56), Color3.new())
	rightBody.BackgroundTransparency = 1
	rightBody.Position = UDim2.fromOffset(16, 44)
	rightBody.Parent = rightCard

	local function setBodyState(body: Frame, state: string, message: string?)
		body:ClearAllChildren()
		if state == "loading" then
			Components.Spinner(message or "Wird geladen …").Parent = body
		elseif state == "error" then
			Components.ErrorState(message or "Daten konnten nicht geladen werden.", function()
				-- wird unten ersetzt
			end).Parent = body
		elseif state == "empty" then
			Components.EmptyState(message or "Keine Daten vorhanden.").Parent = body
		end
	end

	local function renderActivity()
		leftBody:ClearAllChildren()
		if #activities == 0 then
			Components.EmptyState("Noch keine Live-Aktivität empfangen.").Parent = leftBody
			return
		end
		local list = Instance.new("ScrollingFrame")
		list.BackgroundTransparency = 1
		list.BorderSizePixel = 0
		list.Size = UDim2.fromScale(1, 1)
		list.CanvasSize = UDim2.fromOffset(0, 0)
		list.AutomaticCanvasSize = Enum.AutomaticSize.Y
		list.ScrollBarThickness = 5
		list.Parent = leftBody
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 6)
		layout.Parent = list
		for index, item in ipairs(activities) do
			local row = Components.Frame("Activity" .. index, UDim2.new(1, -4, 0, 30), Theme.Colors.SurfaceRaised)
			Theme.corner(Theme.Radius.Small).Parent = row
			row.Parent = list
			local text = Components.Label(activityMessage(item), Theme.TextSize.Small, Theme.Colors.Text)
			text.Position = UDim2.fromOffset(10, 0)
			text.Size = UDim2.new(1, -80, 1, 0)
			text.TextTruncate = Enum.TextTruncate.AtEnd
			text.Parent = row
			local timeLabel = Components.Label(formatTime(item.Timestamp), Theme.TextSize.Small, Theme.Colors.TextSecondary)
			timeLabel.AnchorPoint = Vector2.new(1, 0)
			timeLabel.Position = UDim2.new(1, -10, 0, 0)
			timeLabel.Size = UDim2.fromOffset(60, 30)
			timeLabel.TextXAlignment = Enum.TextXAlignment.Right
			timeLabel.Parent = row
		end
	end

	local function renderDetections()
		rightBody:ClearAllChildren()
		if #detections == 0 then
			Components.EmptyState("Noch keine Erkennungen empfangen.").Parent = rightBody
			return
		end
		local list = Instance.new("ScrollingFrame")
		list.BackgroundTransparency = 1
		list.BorderSizePixel = 0
		list.Size = UDim2.fromScale(1, 1)
		list.CanvasSize = UDim2.fromOffset(0, 0)
		list.AutomaticCanvasSize = Enum.AutomaticSize.Y
		list.ScrollBarThickness = 5
		list.Parent = rightBody
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 6)
		layout.Parent = list
		for index, item in ipairs(detections) do
			local row = Components.Frame("Detection" .. index, UDim2.new(1, -4, 0, 34), Theme.Colors.SurfaceRaised)
			Theme.corner(Theme.Radius.Small).Parent = row
			row.Parent = list
			local msg = detectionMessage(item)
			local text = Components.Label(msg, Theme.TextSize.Small, Theme.Colors.Text)
			text.Position = UDim2.fromOffset(10, 0)
			text.Size = UDim2.new(1, -84, 1, 0)
			text.TextTruncate = Enum.TextTruncate.AtEnd
			text.Parent = row
			local badge = Components.Badge(severityText(item.Severity), severityText(item.Severity))
			badge.AnchorPoint = Vector2.new(1, 0.5)
			badge.Position = UDim2.new(1, -8, 0.5, 0)
			badge.Size = UDim2.fromOffset(64, 22)
			badge.TextSize = 11
			badge.Parent = row
		end
	end

	local loadOverview

	local function setError(body: Frame, message: string)
		body:ClearAllChildren()
		local err = Components.ErrorState(message, function()
			loadOverview()
		end)
		err.Parent = body
	end

	loadOverview = function()
		if destroyed or loading then
			return
		end
		loading = true
		refreshToken += 1
		local token = refreshToken
		setBodyState(leftBody, "loading", "Übersicht wird geladen …")
		setBodyState(rightBody, "loading", "Erkennungen werden geladen …")
		if type(ctx.SetStatus) == "function" then
			pcall(function()
				ctx:SetStatus("Übersicht wird geladen …")
			end)
		end

		task.spawn(function()
			local ok, data = callRequest(ctx, "GetOverview")
			if destroyed or token ~= refreshToken then
				return
			end
			loading = false
			if not ok or type(data) ~= "table" then
				local message = tostring(data or "Übersicht konnte nicht geladen werden.")
				playersValue.Text = "-"
				uptimeValue.Text = "-"
				detectionsValue.Text = "-"
				moderatorsValue.Text = "-"
				setError(leftBody, message)
				setError(rightBody, message)
				notify(ctx, "error", "Übersicht", message)
				if type(ctx.SetStatus) == "function" then
					pcall(function()
						ctx:SetStatus("Übersicht konnte nicht geladen werden.")
					end)
				end
				return
			end

			local server = type(data.server) == "table" and data.server or {}
			local players = tonumber(server.players) or 0
			local maxPlayers = tonumber(server.maxPlayers) or 0
			playersValue.Text = maxPlayers > 0 and string.format("%d/%d", players, maxPlayers) or tostring(players)
			uptimeValue.Text = type(server.uptime) == "number" and Util.formatDuration(server.uptime) or "-"
			detectionsValue.Text = tostring(tonumber(data.detectionsLastHour) or 0)
			local moderators = type(data.moderatorsOnline) == "table" and data.moderatorsOnline or {}
			moderatorsValue.Text = tostring(#moderators)

			local recent = type(data.recentActivity) == "table" and data.recentActivity or {}
			table.clear(activities)
			for _, item in ipairs(recent) do
				if type(item) == "table" then
					table.insert(activities, item)
				end
			end
			trimList(activities, ACTIVITY_LIMIT)
			renderActivity()
			renderDetections()

			if type(ctx.SetStatus) == "function" then
				pcall(function()
					ctx:SetStatus("Übersicht aktualisiert.")
				end)
			end
		end)
	end

	refreshButton.Activated:Connect(function()
		loadOverview()
	end)

	maid:Give(onPush(ctx, "Activity", function(payload)
		if type(payload) ~= "table" then
			return
		end
		table.insert(activities, 1, payload)
		trimList(activities, ACTIVITY_LIMIT)
		if visible then
			renderActivity()
		end
	end))

	maid:Give(onPush(ctx, "Detection", function(payload)
		if type(payload) ~= "table" then
			return
		end
		table.insert(detections, 1, payload)
		trimList(detections, DETECTION_LIMIT)
		if visible then
			renderDetections()
		end
	end))

	local refreshRunning = true
	maid:Give(function()
		refreshRunning = false
	end)
	task.spawn(function()
		while refreshRunning and not destroyed do
			task.wait(REFRESH_SECONDS)
			if refreshRunning and not destroyed and visible then
				loadOverview()
			end
		end
	end)

	local api = {}

	function api:OnShow()
		visible = true
		if #activities == 0 and #detections == 0 then
			loadOverview()
		else
			renderActivity()
			renderDetections()
		end
	end

	function api:Destroy()
		if destroyed then
			return
		end
		destroyed = true
		visible = false
		refreshRunning = false
		maid:Clean()
		root:Destroy()
	end

	return api
end

return Page
