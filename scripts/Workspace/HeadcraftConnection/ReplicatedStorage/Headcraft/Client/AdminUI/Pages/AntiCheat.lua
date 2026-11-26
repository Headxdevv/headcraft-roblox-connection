--!nonstrict
-- Anti-Cheat: Live-Erkennungen, Risikowerte, Details und Whitelist.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)

local Page = {}

local DETECTION_LIMIT = 200

local function has(ctx: any, permission: string): boolean
	if type(ctx.HasPermission) == "function" then
		local ok, result = pcall(function()
			return ctx:HasPermission(permission)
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
		return family ~= nil and perms[family .. ".*"] == true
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

local function setStatus(ctx: any, text: string)
	if type(ctx.SetStatus) == "function" then
		pcall(function()
			ctx:SetStatus(text)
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
	local t = os.date("*t", timestamp)
	if type(t) ~= "table" then
		return "-"
	end
	return string.format("%02d.%02d.%04d %02d:%02d:%02d", t.day or 0, t.month or 0, t.year or 0, t.hour or 0, t.min or 0, t.sec or 0)
end

local function toArray(data: any): { any }
	if type(data) ~= "table" then
		return {}
	end
	if type(data.items) == "table" then
		return data.items
	end
	if type(data.detections) == "table" then
		return data.detections
	end
	if type(data.scores) == "table" then
		return data.scores
	end
	if type(data.whitelist) == "table" then
		return data.whitelist
	end
	if #data > 0 then
		return data
	end
	local out = {}
	for _, value in pairs(data) do
		if type(value) == "table" or type(value) == "number" then
			table.insert(out, value)
		end
	end
	return out
end

local SEVERITY_ORDER = { Information = 0, Low = 1, Medium = 2, High = 3, Critical = 4 }

local function severityRank(value: any): number
	local key = tostring(value or "Information")
	return SEVERITY_ORDER[key] or 0
end

function Page.new(parentFrame: Frame, ctx: any)
	local maid = Maid.new()
	local Components = ctx.Components
	local Theme = ctx.Theme
	local destroyed = false
	local visible = false

	local detections: { any } = {}
	local riskScores: { any } = {}
	local whitelist: { [number]: boolean } = {}
	local selectedDetection: any? = nil
	local categoryFilter = "Alle"
	local severityFilter = "Alle"

	local renderDetections: () -> ()
	local renderDetails: () -> ()

	local root = Instance.new("Frame")
	root.Name = "AntiCheatPage"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = parentFrame

	local title = Components.Label("Anti-Cheat", Theme.TextSize.Title, Theme.Colors.Text, true)
	title.Size = UDim2.new(1, -140, 0, 32)
	title.Parent = root

	local subtitle = Components.Label("Live-Erkennungen, Risikowerte und Whitelist.", Theme.TextSize.Body, Theme.Colors.TextSecondary)
	subtitle.Position = UDim2.fromOffset(0, 30)
	subtitle.Size = UDim2.new(1, -140, 0, 20)
	subtitle.Parent = root

	local refreshButton = Components.Button("Aktualisieren", "secondary")
	refreshButton.AnchorPoint = Vector2.new(1, 0)
	refreshButton.Position = UDim2.new(1, 0, 0, 0)
	refreshButton.Size = UDim2.fromOffset(128, 34)
	refreshButton.Parent = root

	local filters = Components.Frame("Filters", UDim2.new(1, 0, 0, 40), Color3.new())
	filters.BackgroundTransparency = 1
	filters.Position = UDim2.fromOffset(0, 64)
	filters.Parent = root
	local filterLayout = Instance.new("UIListLayout")
	filterLayout.FillDirection = Enum.FillDirection.Horizontal
	filterLayout.Padding = UDim.new(0, 8)
	filterLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	filterLayout.Parent = filters

	local categoryLabel = Components.Label("Kategorie:", Theme.TextSize.Small, Theme.Colors.TextSecondary)
	categoryLabel.Size = UDim2.fromOffset(70, 24)
	categoryLabel.Parent = filters

	local categorySelect, setCategoryOptions = Components.Select({ "Alle" }, "Alle", function(value)
		categoryFilter = tostring(value or "Alle")
		renderDetections()
	end)
	categorySelect.Size = UDim2.fromOffset(160, 34)
	categorySelect.Parent = filters

	local severityLabel = Components.Label("Schweregrad:", Theme.TextSize.Small, Theme.Colors.TextSecondary)
	severityLabel.Size = UDim2.fromOffset(86, 24)
	severityLabel.Parent = filters

	local severitySelect = Components.Select({ "Alle", "Information", "Low", "Medium", "High", "Critical" }, "Alle", function(value)
		severityFilter = tostring(value or "Alle")
		renderDetections()
	end)
	severitySelect.Size = UDim2.fromOffset(140, 34)
	severitySelect.Parent = filters

	local whitelistUserInput = Components.TextInput("UserId für Whitelist …")
	whitelistUserInput.Size = UDim2.fromOffset(170, 34)
	whitelistUserInput.Parent = filters

	local whitelistAdd = Components.Button("Whitelist setzen", "secondary")
	whitelistAdd.Size = UDim2.fromOffset(140, 34)
	whitelistAdd.Parent = filters

	local whitelistRemove = Components.Button("Entfernen", "ghost")
	whitelistRemove.Size = UDim2.fromOffset(96, 34)
	whitelistRemove.Parent = filters

	local left = Components.Card("Erkennungen")
	left.Position = UDim2.fromOffset(0, 116)
	left.Size = UDim2.new(0.64, -8, 1, -116)
	left.Parent = root

	local right = Components.Card("Details & Risiko")
	right.Position = UDim2.new(0.64, 8, 0, 116)
	right.Size = UDim2.new(0.36, -8, 1, -116)
	right.Parent = root

	local leftBody = Components.Frame("Body", UDim2.new(1, -32, 1, -56), Color3.new())
	leftBody.BackgroundTransparency = 1
	leftBody.Position = UDim2.fromOffset(16, 44)
	leftBody.Parent = left

	local rightBody = Components.Frame("Body", UDim2.new(1, -32, 1, -56), Color3.new())
	rightBody.BackgroundTransparency = 1
	rightBody.Position = UDim2.fromOffset(16, 44)
	rightBody.Parent = right

	local canManage = has(ctx, "AntiCheat.Manage")
	whitelistAdd.Active = canManage
	whitelistAdd.AutoButtonColor = canManage
	whitelistAdd.TextTransparency = canManage and 0 or 0.45
	whitelistRemove.Active = canManage
	whitelistRemove.AutoButtonColor = canManage
	whitelistRemove.TextTransparency = canManage and 0 or 0.45

	local columns = {
		{ key = "Timestamp", title = "Zeit", width = 1.5, format = function(v)
			return formatTime(v)
		end },
		{ key = "UserId", title = "UserId", width = 0.9 },
		{ key = "Category", title = "Kategorie", width = 1.2 },
		{ key = "Severity", title = "Schweregrad", width = 1 },
		{ key = "Confidence", title = "Konf.", width = 0.7, format = function(v)
			local n = tonumber(v)
			return n and string.format("%d%%", math.floor(n * 100)) or "-"
		end },
		{ key = "RiskScore", title = "Risiko", width = 0.7 },
	}

	local tableRoot, renderTable = Components.Table(columns, {}, function(item)
		selectedDetection = item
		renderDetails()
	end, { filter = true, pageSize = 100, emptyText = "Keine Erkennungen vorhanden." })
	tableRoot.Parent = leftBody

	renderDetails = function()
		rightBody:ClearAllChildren()
		local scroll = Instance.new("ScrollingFrame")
		scroll.BackgroundTransparency = 1
		scroll.BorderSizePixel = 0
		scroll.Size = UDim2.fromScale(1, 1)
		scroll.CanvasSize = UDim2.fromOffset(0, 0)
		scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		scroll.ScrollBarThickness = 5
		scroll.Parent = rightBody
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 8)
		layout.Parent = scroll

		local function line(label: string, value: string)
			local l = Components.Label(label .. ": " .. value, Theme.TextSize.Small, Theme.Colors.Text)
			l.Size = UDim2.new(1, 0, 0, 18)
			l.TextWrapped = true
			l.Parent = scroll
		end

		local heading = Components.Label("Ausgewählte Erkennung", Theme.TextSize.Subheading, Theme.Colors.Text, true)
		heading.Size = UDim2.new(1, 0, 0, 24)
		heading.Parent = scroll

		if type(selectedDetection) == "table" then
			line("ID", tostring(selectedDetection.Id or "-"))
			line("UserId", tostring(selectedDetection.UserId or "-"))
			line("Kategorie", tostring(selectedDetection.Category or "-"))
			line("Schweregrad", tostring(selectedDetection.Severity or "-"))
			local conf = tonumber(selectedDetection.Confidence)
			line("Konfidenz", conf and string.format("%d%%", math.floor(conf * 100)) or "-")
			line("Risiko", tostring(selectedDetection.RiskScore or "-"))
			line("Zeit", formatTime(selectedDetection.Timestamp))
			local meta = selectedDetection.Metadata
			if type(meta) == "table" then
				local metaLabel = Components.Label("Metadaten", Theme.TextSize.Small, Theme.Colors.TextSecondary, true)
				metaLabel.Size = UDim2.new(1, 0, 0, 18)
				metaLabel.Parent = scroll
				local count = 0
				for k, v in pairs(meta) do
					count += 1
					if count > 20 then
						line("…", "weitere Metadaten ausgeblendet")
						break
					end
					local valueText
					if type(v) == "table" then
						valueText = "[Tabelle]"
					else
						valueText = tostring(v)
					end
					if #valueText > 120 then
						valueText = string.sub(valueText, 1, 117) .. "..."
					end
					line(tostring(k), valueText)
				end
				if count == 0 then
					line("Metadaten", "Keine")
				end
			end
		else
			local empty = Components.Label("Wähle eine Erkennung aus, um Details zu sehen.", Theme.TextSize.Small, Theme.Colors.TextSecondary)
			empty.Size = UDim2.new(1, 0, 0, 20)
			empty.TextWrapped = true
			empty.Parent = scroll
		end

		local riskTitle = Components.Label("Risikowerte (Top)", Theme.TextSize.Subheading, Theme.Colors.Text, true)
		riskTitle.Size = UDim2.new(1, 0, 0, 24)
		riskTitle.Parent = scroll

		if #riskScores == 0 then
			local emptyRisk = Components.Label("Keine Risikowerte verfügbar.", Theme.TextSize.Small, Theme.Colors.TextSecondary)
			emptyRisk.Size = UDim2.new(1, 0, 0, 18)
			emptyRisk.Parent = scroll
		else
			local max = math.min(#riskScores, 10)
			for i = 1, max do
				local entry = riskScores[i]
				if type(entry) == "table" then
					local uidNum = tonumber(entry.UserId or entry.userId)
					local uid = uidNum and tostring(uidNum) or "?"
					local score = tonumber(entry.Score or entry.score or entry.RiskScore or 0) or 0
					local wl = uidNum ~= nil and whitelist[uidNum] == true
					local text = string.format("Spieler %s · Risiko %d%s", uid, math.floor(score), wl and " · Whitelist" or "")
					local l = Components.Label(text, Theme.TextSize.Small, wl and Theme.Colors.Success or Theme.Colors.Text)
					l.Size = UDim2.new(1, 0, 0, 18)
					l.Parent = scroll
				end
			end
		end
	end

	local function passesFilters(item: any): boolean
		if type(item) ~= "table" then
			return false
		end
		if categoryFilter ~= "Alle" and tostring(item.Category or "") ~= categoryFilter then
			return false
		end
		if severityFilter ~= "Alle" and tostring(item.Severity or "") ~= severityFilter then
			return false
		end
		return true
	end

	local function rebuildCategoryOptions()
		local seen: { [string]: boolean } = { Alle = true }
		local list = { "Alle" }
		for _, item in ipairs(detections) do
			if type(item) == "table" then
				local cat = tostring(item.Category or "")
				if cat ~= "" and not seen[cat] then
					seen[cat] = true
					table.insert(list, cat)
				end
			end
		end
		table.sort(list, function(a, b)
			if a == "Alle" then
				return true
			end
			if b == "Alle" then
				return false
			end
			return a < b
		end)
		if not seen[categoryFilter] then
			categoryFilter = "Alle"
		end
		setCategoryOptions(list, categoryFilter)
	end

	renderDetections = function()
		local filtered = {}
		for _, item in ipairs(detections) do
			if passesFilters(item) then
				table.insert(filtered, item)
			end
		end
		table.sort(filtered, function(a, b)
			local ta = tonumber(a.Timestamp) or 0
			local tb = tonumber(b.Timestamp) or 0
			if ta == tb then
				return severityRank(a.Severity) > severityRank(b.Severity)
			end
			return ta > tb
		end)
		renderTable(filtered)
		renderDetails()
	end

	local function setWhitelistState(whitelisted: boolean)
		if not has(ctx, "AntiCheat.Manage") then
			notify(ctx, "warning", "Berechtigung", "Dir fehlt die Berechtigung AntiCheat.Manage.")
			return
		end
		local userId = tonumber(whitelistUserInput.Text)
		if not userId or userId < 1 or userId % 1 ~= 0 then
			notify(ctx, "warning", "Whitelist", "Bitte eine gültige numerische UserId eingeben.")
			return
		end
		setStatus(ctx, "Whitelist wird aktualisiert …")
		task.spawn(function()
			local ok, result = callRequest(ctx, "SetWhitelist", { userId = userId, whitelisted = whitelisted })
			if destroyed then
				return
			end
			if ok then
				whitelist[userId] = whitelisted and true or nil
				notify(ctx, "success", "Whitelist", whitelisted and "Spieler wurde zur Whitelist hinzugefügt." or "Spieler wurde von der Whitelist entfernt.")
				renderDetails()
			else
				notify(ctx, "error", "Whitelist", tostring(result or "Whitelist konnte nicht aktualisiert werden."))
				setStatus(ctx, "Whitelist konnte nicht aktualisiert werden.")
			end
		end)
	end

	whitelistAdd.Activated:Connect(function()
		setWhitelistState(true)
	end)
	whitelistRemove.Activated:Connect(function()
		setWhitelistState(false)
	end)

	local function loadAll()
		if destroyed then
			return
		end
		setStatus(ctx, "Anti-Cheat-Daten werden geladen …")
		task.spawn(function()
			local okDet, detData = callRequest(ctx, "GetDetections", { limit = DETECTION_LIMIT })
			local okRisk, riskData = callRequest(ctx, "GetRiskScores")
			local okWl, wlData = callRequest(ctx, "GetWhitelist")
			if destroyed then
				return
			end

			if okDet then
				table.clear(detections)
				for _, item in ipairs(toArray(detData)) do
					if type(item) == "table" then
						table.insert(detections, item)
					end
				end
				while #detections > DETECTION_LIMIT do
					table.remove(detections)
				end
			else
				notify(ctx, "error", "Anti-Cheat", tostring(detData or "Erkennungen konnten nicht geladen werden."))
			end

			if okRisk then
				table.clear(riskScores)
				for _, item in ipairs(toArray(riskData)) do
					if type(item) == "table" then
						table.insert(riskScores, item)
					end
				end
				table.sort(riskScores, function(a, b)
					return (tonumber(a.Score or a.score or a.RiskScore) or 0) > (tonumber(b.Score or b.score or b.RiskScore) or 0)
				end)
			end

			if okWl then
				table.clear(whitelist)
				local wlList = toArray(wlData)
				if #wlList > 0 then
					for _, item in ipairs(wlList) do
						if type(item) == "number" then
							whitelist[item] = true
						elseif type(item) == "string" then
							local uid = tonumber(item)
							if uid then
								whitelist[uid] = true
							end
						elseif type(item) == "table" then
							local uid = tonumber(item.UserId or item.userId or item.Id)
							local wl = item.whitelisted
							if wl == nil then
								wl = item.Whitelisted
							end
							if uid and wl == true then
								whitelist[uid] = true
							end
						end
					end
				elseif type(wlData) == "table" then
					for k, v in pairs(wlData) do
						local uid = tonumber(k)
						if uid and v == true then
							whitelist[uid] = true
						end
					end
				end
			end

			rebuildCategoryOptions()
			renderDetections()
			setStatus(ctx, string.format("Anti-Cheat geladen: %d Erkennungen.", #detections))
		end)
	end

	refreshButton.Activated:Connect(loadAll)

	maid:Give(onPush(ctx, "Detection", function(payload)
		if type(payload) ~= "table" then
			return
		end
		table.insert(detections, 1, payload)
		while #detections > DETECTION_LIMIT do
			table.remove(detections)
		end
		if visible then
			rebuildCategoryOptions()
			renderDetections()
		end
	end))

	local api = {}

	function api:OnShow()
		visible = true
		loadAll()
	end

	function api:Destroy()
		if destroyed then
			return
		end
		destroyed = true
		visible = false
		maid:Clean()
		root:Destroy()
	end

	return api
end

return Page
