--!nonstrict
-- Einstellungen: Framework-/Backend-Status und erlaubte Konfigurationsänderungen.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)
local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)

local Page = {}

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

-- Erstes Argument, das nicht nil ist. Ersetzt "a ~= nil and a or b", das bei a == false fälschlich b liefert.
local function firstNonNil(a: any, b: any): any
	if a ~= nil then
		return a
	end
	return b
end

local function boolText(value: any): string
	if value == true then
		return "Ja"
	end
	if value == false then
		return "Nein"
	end
	return "-"
end

local function stringValue(value: any, fallback: string): string
	if value == nil then
		return fallback
	end
	local text = tostring(value)
	if text == "" then
		return fallback
	end
	return text
end

function Page.new(parentFrame: Frame, ctx: any)
	local maid = Maid.new()
	local Components = ctx.Components
	local Theme = ctx.Theme
	local destroyed = false
	local visible = false
	local loading = false

	local root = Instance.new("Frame")
	root.Name = "SettingsPage"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = parentFrame

	local title = Components.Label("Einstellungen", Theme.TextSize.Title, Theme.Colors.Text, true)
	title.Size = UDim2.new(1, -140, 0, 32)
	title.Parent = root

	local subtitle = Components.Label("Systemstatus und erlaubte Konfigurationsänderungen.", Theme.TextSize.Body, Theme.Colors.TextSecondary)
	subtitle.Position = UDim2.fromOffset(0, 30)
	subtitle.Size = UDim2.new(1, -140, 0, 20)
	subtitle.Parent = root

	local refreshButton = Components.Button("Aktualisieren", "secondary")
	refreshButton.AnchorPoint = Vector2.new(1, 0)
	refreshButton.Position = UDim2.new(1, 0, 0, 0)
	refreshButton.Size = UDim2.fromOffset(128, 34)
	refreshButton.Parent = root

	local content = Instance.new("ScrollingFrame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.BorderSizePixel = 0
	content.Position = UDim2.fromOffset(0, 64)
	content.Size = UDim2.new(1, 0, 1, -64)
	content.CanvasSize = UDim2.fromOffset(0, 0)
	content.AutomaticCanvasSize = Enum.AutomaticSize.Y
	content.ScrollBarThickness = 5
	content.Parent = root
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 12)
	layout.Parent = content

	local function makeSection(sectionTitle: string): Frame
		local card = Components.Card(sectionTitle)
		card.Size = UDim2.new(1, -4, 0, 0)
		card.AutomaticSize = Enum.AutomaticSize.Y
		card.Parent = content
		local body = Instance.new("Frame")
		body.Name = "Body"
		body.BackgroundTransparency = 1
		body.Position = UDim2.fromOffset(16, 44)
		body.Size = UDim2.new(1, -32, 0, 0)
		body.AutomaticSize = Enum.AutomaticSize.Y
		body.Parent = card
		local vlayout = Instance.new("UIListLayout")
		vlayout.Padding = UDim.new(0, 8)
		vlayout.Parent = body
		local pad = Instance.new("UIPadding")
		pad.PaddingBottom = UDim.new(0, 16)
		pad.Parent = body
		return body
	end

	local premiumBody = makeSection("Headcraft Premium")
	local statusBody = makeSection("Status")
	local configBody = makeSection("Konfiguration")

	local function clearSection(body: Frame)
		for _, child in ipairs(body:GetChildren()) do
			if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
				child:Destroy()
			end
		end
	end

	local function addInfoLine(body: Frame, label: string, value: string)
		local row = Components.Frame("Info", UDim2.new(1, 0, 0, 22), Color3.new())
		row.BackgroundTransparency = 1
		row.Parent = body
		local l = Components.Label(label, Theme.TextSize.Small, Theme.Colors.TextSecondary)
		l.Size = UDim2.new(0.45, 0, 1, 0)
		l.Parent = row
		local v = Components.Label(value, Theme.TextSize.Small, Theme.Colors.Text)
		v.Position = UDim2.new(0.45, 0, 0, 0)
		v.Size = UDim2.new(0.55, 0, 1, 0)
		v.TextXAlignment = Enum.TextXAlignment.Right
		v.TextTruncate = Enum.TextTruncate.AtEnd
		v.Parent = row
	end

	local function canUpdatePath(path: string): boolean
		if string.sub(path, 1, 10) == "AntiCheat." then
			return has(ctx, "AntiCheat.Manage")
		end
		return has(ctx, "Server.Manage")
	end

	local loadSettings

	local function updateSetting(path: string, value: any)
		if not canUpdatePath(path) then
			notify(ctx, "warning", "Berechtigung", "Dir fehlt die Berechtigung für diese Einstellung.")
			return
		end
		setStatus(ctx, "Einstellung wird gespeichert …")
		task.spawn(function()
			local ok, result = callRequest(ctx, "UpdateSetting", { path = path, value = value })
			if destroyed then
				return
			end
			if ok then
				notify(ctx, "success", "Einstellungen", string.format("%s wurde aktualisiert.", path))
				setStatus(ctx, "Einstellung gespeichert.")
				loadSettings()
			else
				notify(ctx, "error", "Einstellungen", tostring(result or "Einstellung konnte nicht gespeichert werden."))
				setStatus(ctx, "Einstellung konnte nicht gespeichert werden.")
			end
		end)
	end

	local function promptPremium(feature: string)
		task.spawn(function()
			local ok, result = callRequest(ctx, "PromptPremium", { feature = feature })
			if destroyed then
				return
			end
			if not ok then
				notify(ctx, "warning", "Headcraft Premium", tostring(result or "Der Kauf konnte nicht geöffnet werden."))
			end
		end)
	end

	-- Kaufen-Knöpfe sieht jeder mit Admin.Panel, aktiv sind sie nur für den Spielbesitzer.
	local function renderPremium(premium: any)
		clearSection(premiumBody)
		if type(premium) ~= "table" or premium.available ~= true or type(premium.features) ~= "table" then
			addInfoLine(premiumBody, "Premium", "Nicht verfügbar")
			return
		end
		for _, feature in ipairs(premium.features) do
			if type(feature) == "table" then
				local row = Components.Frame("PremiumFeature", UDim2.new(1, 0, 0, 52), Color3.new())
				row.BackgroundTransparency = 1
				row.Parent = premiumBody
				local name = Components.Label(tostring(feature.Title), Theme.TextSize.Body, Theme.Colors.Text, true)
				name.Size = UDim2.new(1, -150, 0, 20)
				name.Parent = row
				local description = Components.Label(tostring(feature.Description or ""), Theme.TextSize.Small, Theme.Colors.TextSecondary)
				description.Position = UDim2.fromOffset(0, 22)
				description.Size = UDim2.new(1, -150, 0, 28)
				description.TextWrapped = true
				description.Parent = row
				if feature.Owned == true then
					local active = Components.Label("Aktiv", Theme.TextSize.Body, Theme.Colors.Text, true)
					active.AnchorPoint = Vector2.new(1, 0)
					active.Position = UDim2.new(1, 0, 0, 8)
					active.Size = UDim2.fromOffset(136, 34)
					active.TextXAlignment = Enum.TextXAlignment.Right
					active.Parent = row
				else
					local label = premium.isOwner == true and (tostring(feature.Price) .. " Robux") or "Nur Besitzer"
					local buy = Components.Button(label, premium.isOwner == true and "primary" or "secondary")
					buy.AnchorPoint = Vector2.new(1, 0)
					buy.Position = UDim2.new(1, 0, 0, 8)
					buy.Size = UDim2.fromOffset(136, 34)
					buy.Parent = row
					if premium.isOwner == true and type(feature.Key) == "string" then
						local key = feature.Key
						maid:Give(buy.Activated:Connect(function()
							promptPremium(key)
						end))
					else
						buy.Active = false
						buy.AutoButtonColor = false
					end
				end
			end
		end
		local note = Components.Label("Der Spielbesitzer kauft jede Funktion einmal, danach gilt sie auf allen Servern. Die Prüfung läuft auf dem Server.",
			Theme.TextSize.Small, Theme.Colors.TextSecondary)
		note.Size = UDim2.new(1, 0, 0, 32)
		note.TextWrapped = true
		note.Parent = premiumBody
	end

	local function renderSettings(data: any)
		clearSection(statusBody)
		clearSection(configBody)
		renderPremium(data.premium)
		local enforceUnlocked = false
		if type(data.premium) == "table" and type(data.premium.features) == "table" then
			for _, feature in ipairs(data.premium.features) do
				if type(feature) == "table" and feature.Key == "AntiCheatEnforce" and feature.Owned == true then
					enforceUnlocked = true
				end
			end
		end

		local version = stringValue(data.version or data.Version or ctx.Version, Constants.Version)
		addInfoLine(statusBody, "Framework-Version", version)

		-- Server (AdminRequests:_getSettings) liefert { framework = { status = { [Service] = "Ok" | "Failed" | "Disabled" } } }
		local frameworkStatus = (type(data.framework) == "table" and data.framework.status)
			or data.frameworkStatus or data.FrameworkStatus or data.status
		if type(frameworkStatus) == "table" then
			local okCount, failCount, disabledCount = 0, 0, 0
			for _, state in pairs(frameworkStatus) do
				if state == "Ok" then
					okCount += 1
				elseif state == "Failed" then
					failCount += 1
				elseif state == "Disabled" then
					disabledCount += 1
				end
			end
			addInfoLine(statusBody, "Services OK", tostring(okCount))
			addInfoLine(statusBody, "Services fehlgeschlagen", tostring(failCount))
			addInfoLine(statusBody, "Services deaktiviert", tostring(disabledCount))
		else
			addInfoLine(statusBody, "Framework-Status", stringValue(frameworkStatus, "Unbekannt"))
		end

		local antiCheat = data.antiCheat or data.AntiCheat or {}
		if type(antiCheat) ~= "table" then
			antiCheat = {}
		end
		addInfoLine(statusBody, "Anti-Cheat aktiviert", boolText(firstNonNil(antiCheat.enabled, antiCheat.Enabled)))
		addInfoLine(statusBody, "Anti-Cheat-Modus", stringValue(antiCheat.mode or antiCheat.Mode or antiCheat.detectionMode or antiCheat.DetectionMode, "-"))
		addInfoLine(statusBody, "Automatische Aktionen", boolText(firstNonNil(antiCheat.automaticActions, antiCheat.AutomaticActions)))

		local backend = data.backend or data.Backend or {}
		if type(backend) ~= "table" then
			backend = {}
		end
		addInfoLine(statusBody, "Backend verbunden", boolText(firstNonNil(backend.connected, backend.Connected)))
		addInfoLine(statusBody, "Letzter Erfolg", stringValue(backend.lastSuccess or backend.LastSuccess, "-"))
		addInfoLine(statusBody, "Letzter Fehler", stringValue(backend.lastError or backend.LastError, "-"))
		addInfoLine(statusBody, "Latenz", backend.latencyMs and (tostring(backend.latencyMs) .. " ms") or (backend.LatencyMs and (tostring(backend.LatencyMs) .. " ms") or "-"))
		addInfoLine(statusBody, "Circuit offen", boolText(firstNonNil(backend.circuitOpen, backend.CircuitOpen)))

		-- Config controls
		local acEnabled = antiCheat.enabled
		if acEnabled == nil then acEnabled = antiCheat.Enabled end
		local acEnabledBool = acEnabled == true
		local acMode = stringValue(antiCheat.mode or antiCheat.Mode or antiCheat.detectionMode or antiCheat.DetectionMode, "Monitor")
		local acAuto = antiCheat.automaticActions
		if acAuto == nil then acAuto = antiCheat.AutomaticActions end
		local acAutoBool = acAuto == true

		local enabledRow, setEnabled = Components.Toggle("Anti-Cheat aktiviert", acEnabledBool, function(value)
			updateSetting("AntiCheat.Enabled", value)
		end)
		enabledRow.Parent = configBody
		local enabledAllowed = canUpdatePath("AntiCheat.Enabled")
		enabledRow.BackgroundTransparency = enabledAllowed and 0 or 0.3

		local modeLabel = Components.Label("Anti-Cheat-Modus", Theme.TextSize.Small, Theme.Colors.TextSecondary)
		modeLabel.Size = UDim2.new(1, 0, 0, 18)
		modeLabel.Parent = configBody
		local modeSelect = Components.Select({ "Monitor", "Enforce" }, acMode, function(value)
			updateSetting("AntiCheat.DetectionMode", value)
		end)
		modeSelect.Size = UDim2.new(1, 0, 0, 34)
		modeSelect.Parent = configBody
		local modeAllowed = canUpdatePath("AntiCheat.DetectionMode")
		modeSelect.Active = modeAllowed
		modeSelect.AutoButtonColor = modeAllowed
		modeSelect.TextTransparency = modeAllowed and 0 or 0.45

		local autoRow, setAuto = Components.Toggle("Automatische Aktionen", acAutoBool, function(value)
			updateSetting("AntiCheat.AutomaticActions", value)
		end)
		autoRow.Parent = configBody
		local autoAllowed = canUpdatePath("AntiCheat.AutomaticActions")
		autoRow.BackgroundTransparency = autoAllowed and 0 or 0.3

		if not enforceUnlocked then
			local locked = Components.Label("Enforce und automatische Aktionen brauchen Anti-Cheat Enforce (Premium). Ohne Premium protokolliert der Anti-Cheat nur.",
				Theme.TextSize.Small, Theme.Colors.TextSecondary)
			locked.Size = UDim2.new(1, 0, 0, 32)
			locked.TextWrapped = true
			locked.Parent = configBody
		end

		local info = Components.Label("Nur whitelisted Einstellungen werden serverseitig akzeptiert. Berechtigungen werden serverseitig geprüft.", Theme.TextSize.Small, Theme.Colors.TextSecondary)
		info.Size = UDim2.new(1, 0, 0, 32)
		info.TextWrapped = true
		info.Parent = configBody
	end

	loadSettings = function()
		if destroyed or loading then
			return
		end
		loading = true
		setStatus(ctx, "Einstellungen werden geladen …")
		clearSection(statusBody)
		clearSection(configBody)
		Components.Spinner("Einstellungen werden geladen …").Parent = statusBody
		task.spawn(function()
			local ok, data = callRequest(ctx, "GetSettings")
			if destroyed then
				return
			end
			loading = false
			if not ok or type(data) ~= "table" then
				local message = tostring(data or "Einstellungen konnten nicht geladen werden.")
				clearSection(statusBody)
				Components.ErrorState(message, loadSettings).Parent = statusBody
				clearSection(configBody)
				Components.EmptyState("Keine Konfiguration verfügbar.").Parent = configBody
				notify(ctx, "error", "Einstellungen", message)
				return
			end
			renderSettings(data)
			setStatus(ctx, "Einstellungen geladen.")
		end)
	end

	refreshButton.Activated:Connect(loadSettings)

	local api = {}
	function api:OnShow()
		visible = true
		loadSettings()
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
