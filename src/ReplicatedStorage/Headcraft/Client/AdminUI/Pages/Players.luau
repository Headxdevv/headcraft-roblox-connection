--!nonstrict
-- Spielerverwaltung: Liste, Profil, Moderations- und Teleport-Aktionen.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)
local Util = require(ReplicatedStorage.Headcraft.Shared.Utilities.Util)

local Page = {}

local REFRESH_SECONDS = 20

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

local function callCommand(ctx: any, text: string): any
	if type(ctx.Command) == "function" then
		return ctx:Command(text)
	end
	if ctx.Client and type(ctx.Client.Command) == "function" then
		return ctx.Client:Command(text)
	end
	return { success = false, message = "Command ist nicht verfügbar." }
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

local function escapeArg(ctx: any, value: any): string
	if type(ctx.Escape) == "function" then
		local ok, result = pcall(function()
			return ctx:Escape(value)
		end)
		if ok and type(result) == "string" then
			return result
		end
	end
	local text = string.gsub(tostring(value or ""), "[\r\n]", " ")
	text = string.gsub(text, "\\", "\\\\")
	text = string.gsub(text, '"', '\\"')
	return '"' .. text .. '"'
end

local function buildCommand(ctx: any, name: string, userId: number, reason: string?): string
	if type(ctx.BuildCommand) == "function" then
		local ok, result = pcall(function()
			return ctx:BuildCommand(name, userId, reason)
		end)
		if ok and type(result) == "string" and result ~= "" then
			return result
		end
	end
	local text = string.format("%s %d", name, userId)
	if type(reason) == "string" and reason ~= "" then
		text ..= " " .. escapeArg(ctx, reason)
	end
	return text
end

local function formatTime(timestamp: any): string
	if type(timestamp) ~= "number" then
		return "-"
	end
	local t = os.date("*t", timestamp)
	if type(t) ~= "table" then
		return "-"
	end
	return string.format("%02d.%02d.%04d %02d:%02d", t.day or 0, t.month or 0, t.year or 0, t.hour or 0, t.min or 0)
end

local function safeNumber(value: any, default: number): number
	local n = tonumber(value)
	if n == nil then
		return default
	end
	return n
end

local function asString(value: any, fallback: string?): string
	if value == nil then
		return fallback or "-"
	end
	local text = tostring(value)
	if text == "" then
		return fallback or "-"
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
	local selectedUserId: number? = nil
	local selectedPlayer: any? = nil
	local playersList: { any } = {}

	local root = Instance.new("Frame")
	root.Name = "PlayersPage"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = parentFrame

	local title = Components.Label("Spieler", Theme.TextSize.Title, Theme.Colors.Text, true)
	title.Size = UDim2.new(1, -140, 0, 32)
	title.Parent = root

	local subtitle = Components.Label("Spielerliste, Profil und Moderationsaktionen.", Theme.TextSize.Body, Theme.Colors.TextSecondary)
	subtitle.Position = UDim2.fromOffset(0, 30)
	subtitle.Size = UDim2.new(1, -140, 0, 20)
	subtitle.Parent = root

	local refreshButton = Components.Button("Aktualisieren", "secondary")
	refreshButton.AnchorPoint = Vector2.new(1, 0)
	refreshButton.Position = UDim2.new(1, 0, 0, 0)
	refreshButton.Size = UDim2.fromOffset(128, 34)
	refreshButton.Parent = root

	local left = Components.Card("Spieler auf dem Server")
	left.Position = UDim2.fromOffset(0, 64)
	left.Size = UDim2.new(0.62, -8, 1, -64)
	left.Parent = root

	local right = Components.Card("Spielerdetails")
	right.Position = UDim2.new(0.62, 8, 0, 64)
	right.Size = UDim2.new(0.38, -8, 1, -64)
	right.Parent = root

	local leftBody = Components.Frame("Body", UDim2.new(1, -32, 1, -56), Color3.new())
	leftBody.BackgroundTransparency = 1
	leftBody.Position = UDim2.fromOffset(16, 44)
	leftBody.Parent = left

	local rightBody = Components.Frame("Body", UDim2.new(1, -32, 1, -56), Color3.new())
	rightBody.BackgroundTransparency = 1
	rightBody.Position = UDim2.fromOffset(16, 44)
	rightBody.Parent = right

	local columns = {
		{ key = "name", title = "Name", width = 2.2 },
		{ key = "userId", title = "UserId", width = 1.1 },
		{ key = "rank", title = "Rang", width = 1.2 },
		{ key = "risk", title = "Risiko", width = 0.8 },
		{ key = "ping", title = "Ping", width = 0.8, format = function(value)
			local n = tonumber(value)
			if not n then
				return "-"
			end
			return string.format("%d ms", math.floor(n))
		end },
	}

	local detailLoading = false
	local detailToken = 0

	local function renderDetailEmpty(message: string)
		rightBody:ClearAllChildren()
		Components.EmptyState(message).Parent = rightBody
	end

	local renderPlayers, setPlayers
	local tableRoot, renderTable, tableController = Components.Table(columns, {}, function(item)
		if type(item) ~= "table" then
			return
		end
		selectedPlayer = item
		selectedUserId = tonumber(item.userId)
	end, { filter = true, pageSize = 100, emptyText = "Keine Spieler gefunden." })
	tableRoot.Parent = leftBody

	local function runAction(commandName: string, permission: string, promptTitle: string, promptText: string, reasonRequired: boolean, extraBuilder: ((number, string) -> string?)?)
		if not selectedUserId then
			notify(ctx, "warning", "Spieler", "Bitte zuerst einen Spieler auswählen.")
			return
		end
		if not has(ctx, permission) then
			notify(ctx, "warning", "Berechtigung", "Dir fehlt die Berechtigung für diese Aktion.")
			return
		end
		local targetId = selectedUserId
		Components.Dialog(root, promptTitle, promptText, function(reason)
			local text
			if extraBuilder then
				text = extraBuilder(targetId, reason)
			else
				text = buildCommand(ctx, commandName, targetId, reason)
			end
			if type(text) ~= "string" or text == "" then
				notify(ctx, "error", "Aktion", "Der Command konnte nicht erstellt werden.")
				return
			end
			setStatus(ctx, "Aktion wird ausgeführt …")
			task.spawn(function()
				local result = callCommand(ctx, text)
				if destroyed then
					return
				end
				if type(result) == "table" and result.success == true then
					notify(ctx, "success", "Aktion", tostring(result.message or "Aktion erfolgreich ausgeführt."))
					setStatus(ctx, "Aktion erfolgreich ausgeführt.")
				else
					local message = type(result) == "table" and tostring(result.message or "Aktion fehlgeschlagen.") or "Aktion fehlgeschlagen."
					notify(ctx, "error", "Aktion", message)
					setStatus(ctx, "Aktion fehlgeschlagen.")
				end
			end)
		end, { reasonRequired = reasonRequired, danger = commandName ~= "teleport" and commandName ~= "freeze" and commandName ~= "unfreeze" })
	end

	local function runTeleportAction(mode: string)
		if not selectedUserId then
			notify(ctx, "warning", "Teleport", "Bitte zuerst einen Spieler auswählen.")
			return
		end
		if not has(ctx, "Player.Teleport") then
			notify(ctx, "warning", "Berechtigung", "Dir fehlt die Berechtigung Player.Teleport.")
			return
		end
		local targetId = selectedUserId
		if mode == "bring" then
			local text = string.format("bring %d", targetId)
			task.spawn(function()
				local result = callCommand(ctx, text)
				if destroyed then return end
				if type(result) == "table" and result.success then
					notify(ctx, "success", "Teleport", tostring(result.message or "Spieler wurde teleportiert."))
				else
					notify(ctx, "error", "Teleport", type(result) == "table" and tostring(result.message or "Teleport fehlgeschlagen.") or "Teleport fehlgeschlagen.")
				end
			end)
			return
		end
		if mode == "to" then
			local text = string.format("to %d", targetId)
			task.spawn(function()
				local result = callCommand(ctx, text)
				if destroyed then return end
				if type(result) == "table" and result.success then
					notify(ctx, "success", "Teleport", tostring(result.message or "Du wurdest teleportiert."))
				else
					notify(ctx, "error", "Teleport", type(result) == "table" and tostring(result.message or "Teleport fehlgeschlagen.") or "Teleport fehlgeschlagen.")
				end
			end)
			return
		end
	end

	local function loadProfile(userId: number)
		if destroyed then
			return
		end
		detailLoading = true
		detailToken += 1
		local token = detailToken
		rightBody:ClearAllChildren()
		Components.Spinner("Profil wird geladen …").Parent = rightBody
		task.spawn(function()
			local ok, data = callRequest(ctx, "GetPlayerProfile", { userId = userId })
			if destroyed or token ~= detailToken then
				return
			end
			detailLoading = false
			rightBody:ClearAllChildren()
			if not ok or type(data) ~= "table" then
				local message = tostring(data or "Profil konnte nicht geladen werden.")
				local err = Components.ErrorState(message, function()
					loadProfile(userId)
				end)
				err.Parent = rightBody
				return
			end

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

			local session = type(data.session) == "table" and data.session or selectedPlayer or {}
			local profileName = asString(session.name or session.Name or (selectedPlayer and selectedPlayer.name), "Unbekannt")
			local profileUserId = tonumber(session.userId or session.UserId or userId) or userId
			local rank = asString(session.rank or session.Rank or (selectedPlayer and selectedPlayer.rank), "Player")
			local risk = tonumber(data.riskScore or data.RiskScore or (selectedPlayer and selectedPlayer.risk) or 0) or 0

			local header = Components.Label(string.format("%s (%d)", profileName, profileUserId), Theme.TextSize.Subheading, Theme.Colors.Text, true)
			header.Size = UDim2.new(1, 0, 0, 24)
			header.Parent = scroll

			local meta = Components.Label(string.format("Rang: %s · Risiko: %d", rank, risk), Theme.TextSize.Small, Theme.Colors.TextSecondary)
			meta.Size = UDim2.new(1, 0, 0, 18)
			meta.Parent = scroll

			local function infoLine(label: string, value: string)
				local line = Components.Label(label .. ": " .. value, Theme.TextSize.Small, Theme.Colors.Text)
				line.Size = UDim2.new(1, 0, 0, 18)
				line.TextWrapped = true
				line.Parent = scroll
			end

			infoLine("Accountalter", tostring(session.accountAge or session.AccountAge or "-") .. " Tage")
			infoLine("Ping", session.ping and string.format("%d ms", math.floor(tonumber(session.ping) or 0)) or "-")
			infoLine("Stummgeschaltet", session.muted == true and "Ja" or "Nein")
			infoLine("Eingefroren", session.frozen == true and "Ja" or "Nein")

			local warnings = type(data.warnings) == "table" and data.warnings or {}
			local bans = type(data.bans) == "table" and data.bans or {}
			local history = type(data.history) == "table" and data.history or {}
			local detections = type(data.detections) == "table" and data.detections or {}

			infoLine("Warnungen", tostring(#warnings))
			infoLine("Bans/Einträge", tostring(#bans))
			infoLine("History", tostring(#history))
			infoLine("Erkennungen", tostring(#detections))

			local actionsTitle = Components.Label("Aktionen", Theme.TextSize.Subheading, Theme.Colors.Text, true)
			actionsTitle.Size = UDim2.new(1, 0, 0, 24)
			actionsTitle.Parent = scroll

			local actionGrid = Components.Frame("Actions", UDim2.new(1, 0, 0, 0), Color3.new())
			actionGrid.BackgroundTransparency = 1
			actionGrid.AutomaticSize = Enum.AutomaticSize.Y
			actionGrid.Size = UDim2.new(1, 0, 0, 0)
			actionGrid.Parent = scroll
			local gridLayout = Instance.new("UIGridLayout")
			gridLayout.CellSize = UDim2.new(0.5, -6, 0, 32)
			gridLayout.CellPadding = UDim2.fromOffset(8, 8)
			gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
			gridLayout.Parent = actionGrid

			local function addAction(text: string, permission: string, variant: string, callback: () -> ())
				local button = Components.Button(text, variant)
				button.Size = UDim2.new(0.5, -6, 0, 32)
				button.Parent = actionGrid
				local allowed = has(ctx, permission)
				button.Active = allowed
				button.AutoButtonColor = allowed
				button.TextTransparency = allowed and 0 or 0.45
				button.BackgroundTransparency = allowed and 0 or 0.35
				if allowed then
					button.Activated:Connect(callback)
				end
			end

			addAction("Kick", "Player.Kick", "secondary", function()
				runAction("kick", "Player.Kick", "Spieler kicken", "Grund für den Kick eingeben …", true)
			end)
			addAction("Warn", "Moderation.Warn", "secondary", function()
				runAction("warn", "Moderation.Warn", "Spieler verwarnen", "Grund für die Verwarnung eingeben …", true)
			end)
			addAction("Mute", "Moderation.Mute", "secondary", function()
				if not selectedUserId then return end
				local targetId = selectedUserId
				Components.Dialog(root, "Spieler stummschalten", "Dauer und Grund eingeben, z. B. '10m Beleidigung' oder nur 'Beleidigung' …", function(reason)
					local trimmed = string.gsub(tostring(reason or ""), "^%s+", "")
					trimmed = string.gsub(trimmed, "%s+$", "")
					local duration, rest = string.match(trimmed, "^(%S+)%s*(.*)$")
					local dur = duration or "10m"
					local why = (rest and rest ~= "") and rest or "Kein Grund angegeben"
					local cmd = string.format("mute %d %s %s", targetId, dur, escapeArg(ctx, why))
					task.spawn(function()
						local result = callCommand(ctx, cmd)
						if destroyed then return end
						if type(result) == "table" and result.success then
							notify(ctx, "success", "Mute", tostring(result.message or "Spieler stummgeschaltet."))
						else
							notify(ctx, "error", "Mute", type(result) == "table" and tostring(result.message or "Mute fehlgeschlagen.") or "Mute fehlgeschlagen.")
						end
					end)
				end, { reasonRequired = true, danger = false, confirmText = "Stummschalten" })
			end)
			addAction("Freeze", "Player.Manage", "secondary", function()
				if not selectedUserId then return end
				local targetId = selectedUserId
				local text = string.format("freeze %d", targetId)
				task.spawn(function()
					local result = callCommand(ctx, text)
					if destroyed then return end
					if type(result) == "table" and result.success then
						notify(ctx, "success", "Freeze", tostring(result.message or "Spieler eingefroren."))
					else
						notify(ctx, "error", "Freeze", type(result) == "table" and tostring(result.message or "Freeze fehlgeschlagen.") or "Freeze fehlgeschlagen.")
					end
				end)
			end)
			addAction("Bring", "Player.Teleport", "ghost", function()
				runTeleportAction("bring")
			end)
			addAction("To", "Player.Teleport", "ghost", function()
				runTeleportAction("to")
			end)
			addAction("Tempban", "Player.Ban", "danger", function()
				if not selectedUserId then return end
				local targetId = selectedUserId
				Components.Dialog(root, "Temporärer Ban", "Dauer und Grund eingeben, z. B. '1d Exploiting' …", function(reason)
					local trimmed = string.gsub(tostring(reason or ""), "^%s+", "")
					trimmed = string.gsub(trimmed, "%s+$", "")
					local duration, rest = string.match(trimmed, "^(%S+)%s*(.*)$")
					local dur = duration or "1d"
					local why = (rest and rest ~= "") and rest or "Kein Grund angegeben"
					local cmd = string.format("tempban %d %s %s", targetId, dur, escapeArg(ctx, why))
					task.spawn(function()
						local result = callCommand(ctx, cmd)
						if destroyed then return end
						if type(result) == "table" and result.success then
							notify(ctx, "success", "Tempban", tostring(result.message or "Spieler temporär gebannt."))
						else
							notify(ctx, "error", "Tempban", type(result) == "table" and tostring(result.message or "Tempban fehlgeschlagen.") or "Tempban fehlgeschlagen.")
						end
					end)
				end, { reasonRequired = true, danger = true, confirmText = "Temporär bannen" })
			end)
			addAction("Ban", "Player.Ban", "danger", function()
				runAction("ban", "Player.Ban", "Spieler bannen", "Grund für den permanenten Ban eingeben …", true)
			end)

			local historyTitle = Components.Label("Letzte History-Einträge", Theme.TextSize.Subheading, Theme.Colors.Text, true)
			historyTitle.Size = UDim2.new(1, 0, 0, 24)
			historyTitle.Parent = scroll

			if #history == 0 then
				local empty = Components.Label("Keine History-Einträge vorhanden.", Theme.TextSize.Small, Theme.Colors.TextSecondary)
				empty.Size = UDim2.new(1, 0, 0, 18)
				empty.Parent = scroll
			else
				local max = math.min(#history, 8)
				for i = 1, max do
					local entry = history[i]
					if type(entry) == "table" then
						local line = Components.Label(string.format("%s · %s · %s", formatTime(entry.Timestamp), asString(entry.Type, "Aktion"), asString(entry.Reason, "")), Theme.TextSize.Small, Theme.Colors.Text)
						line.Size = UDim2.new(1, 0, 0, 18)
						line.TextWrapped = true
						line.TextTruncate = Enum.TextTruncate.AtEnd
						line.Parent = scroll
					end
				end
			end
		end)
	end

	local function applySelectedAfterRefresh()
		if not selectedUserId then
			renderDetailEmpty("Wähle einen Spieler aus, um Details zu sehen.")
			return
		end
		for _, item in ipairs(playersList) do
			if tonumber(item.userId) == selectedUserId then
				selectedPlayer = item
				loadProfile(selectedUserId)
				return
			end
		end
		selectedPlayer = nil
		renderDetailEmpty("Der ausgewählte Spieler ist nicht mehr online.")
	end

	-- Hook table selection to load profile
	local originalOnSelect = nil
	-- Recreate table with proper onSelect
	tableRoot:Destroy()
	tableRoot, renderTable, tableController = Components.Table(columns, {}, function(item)
		if type(item) ~= "table" then
			return
		end
		selectedPlayer = item
		selectedUserId = tonumber(item.userId)
		if selectedUserId then
			loadProfile(selectedUserId)
		end
	end, { filter = true, pageSize = 100, emptyText = "Keine Spieler gefunden." })
	tableRoot.Parent = leftBody

	renderPlayers = function()
		renderTable(playersList)
	end

	local function loadPlayers()
		if destroyed or loading then
			return
		end
		loading = true
		setStatus(ctx, "Spielerliste wird geladen …")
		leftBody.Visible = true
		task.spawn(function()
			local ok, data = callRequest(ctx, "GetPlayers")
			if destroyed then
				return
			end
			loading = false
			if not ok or type(data) ~= "table" then
				local message = tostring(data or "Spielerliste konnte nicht geladen werden.")
				notify(ctx, "error", "Spieler", message)
				setStatus(ctx, "Spielerliste konnte nicht geladen werden.")
				leftBody:ClearAllChildren()
				local err = Components.ErrorState(message, function()
					loadPlayers()
				end)
				err.Parent = leftBody
				return
			end

			local list = data
			if type(data.players) == "table" then
				list = data.players
			elseif type(data.list) == "table" then
				list = data.list
			end
			table.clear(playersList)
			if type(list) == "table" then
				for _, entry in ipairs(list) do
					if type(entry) == "table" then
						local session = type(entry.session) == "table" and entry.session or entry
						local userId = tonumber(entry.userId or session.userId or session.UserId)
						local name = asString(entry.name or session.name or session.Name or entry.displayName, "Unbekannt")
						local rank = asString(entry.rank or session.rank or session.Rank, "Player")
						local risk = safeNumber(entry.riskScore or entry.risk or session.riskScore, 0)
						local ping = tonumber(entry.ping or session.ping)
						if userId then
							table.insert(playersList, {
								userId = userId,
								name = name,
								rank = rank,
								risk = math.floor(risk),
								ping = ping,
								raw = entry,
							})
						end
					end
				end
			end
			table.sort(playersList, function(a, b)
				return string.lower(tostring(a.name)) < string.lower(tostring(b.name))
			end)
			renderTable(playersList)
			setStatus(ctx, string.format("%d Spieler geladen.", #playersList))
			applySelectedAfterRefresh()
		end)
	end

	refreshButton.Activated:Connect(loadPlayers)

	renderDetailEmpty("Wähle einen Spieler aus, um Details zu sehen.")

	local refreshRunning = true
	maid:Give(function()
		refreshRunning = false
	end)
	task.spawn(function()
		while refreshRunning and not destroyed do
			task.wait(REFRESH_SECONDS)
			if refreshRunning and not destroyed and visible then
				loadPlayers()
			end
		end
	end)

	local api = {}
	function api:OnShow()
		visible = true
		if #playersList == 0 then
			loadPlayers()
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
