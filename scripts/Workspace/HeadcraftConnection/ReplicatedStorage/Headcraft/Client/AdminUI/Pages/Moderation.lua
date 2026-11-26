--!nonstrict
-- Moderation: Bans, Warnungen, Mutes und History.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)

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

local function formatExpiry(expiresAt: any): string
	if expiresAt == nil then
		return "Permanent"
	end
	if type(expiresAt) ~= "number" then
		return "-"
	end
	return formatTime(expiresAt)
end

local function toRows(data: any): { any }
	if type(data) == "table" then
		if type(data.records) == "table" then
			return data.records
		end
		if type(data.items) == "table" then
			return data.items
		end
		if type(data.list) == "table" then
			return data.list
		end
		if #data > 0 then
			return data
		end
	end
	return {}
end

local function normalizeRows(rows: { any }): { any }
	local normalized = {}
	for _, item in ipairs(rows) do
		if type(item) == "table" then
			table.insert(normalized, item)
		end
	end
	table.sort(normalized, function(a, b)
		local ta = tonumber(a.Timestamp) or 0
		local tb = tonumber(b.Timestamp) or 0
		return ta > tb
	end)
	return normalized
end

function Page.new(parentFrame: Frame, ctx: any)
	local maid = Maid.new()
	local Components = ctx.Components
	local Theme = ctx.Theme
	local destroyed = false
	local visible = false
	local currentTab = "Bans"
	local loading = false
	local loadToken = 0
	local selectedRecord: any? = nil

	local root = Instance.new("Frame")
	root.Name = "ModerationPage"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = parentFrame

	local title = Components.Label("Moderation", Theme.TextSize.Title, Theme.Colors.Text, true)
	title.Size = UDim2.new(1, -240, 0, 32)
	title.Parent = root

	local subtitle = Components.Label("Bans, Verwarnungen, Mutes und History.", Theme.TextSize.Body, Theme.Colors.TextSecondary)
	subtitle.Position = UDim2.fromOffset(0, 30)
	subtitle.Size = UDim2.new(1, -240, 0, 20)
	subtitle.Parent = root

	local refreshButton = Components.Button("Aktualisieren", "secondary")
	refreshButton.AnchorPoint = Vector2.new(1, 0)
	refreshButton.Position = UDim2.new(1, 0, 0, 0)
	refreshButton.Size = UDim2.fromOffset(128, 34)
	refreshButton.Parent = root

	local unbanButton = Components.Button("Unban", "danger")
	unbanButton.AnchorPoint = Vector2.new(1, 0)
	unbanButton.Position = UDim2.new(1, -136, 0, 0)
	unbanButton.Size = UDim2.fromOffset(96, 34)
	unbanButton.Visible = false
	unbanButton.Parent = root

	local body = Components.Frame("Body", UDim2.new(1, 0, 1, -114), Color3.new())
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromOffset(0, 114)
	body.Parent = root

	local loadTab: (string) -> ()

	local function updateUnbanVisibility()
		unbanButton.Visible = currentTab == "Bans" and has(ctx, "Player.Ban")
	end

	local tabsBar, _selectTab = Components.Tabs({ "Bans", "Warnings", "Mutes", "History" }, function(name)
		currentTab = name
		updateUnbanVisibility()
		loadTab(name)
	end)
	tabsBar.Position = UDim2.fromOffset(0, 64)
	tabsBar.Size = UDim2.new(1, 0, 0, 38)
	tabsBar.Parent = root

	local function columnsForTab(tab: string)
		if tab == "Bans" then
			return {
				{ key = "UserId", title = "UserId", width = 1 },
				{ key = "Reason", title = "Grund", width = 2.4 },
				{ key = "ModeratorId", title = "Moderator", width = 1 },
				{ key = "Timestamp", title = "Zeit", width = 1.4, format = function(v)
					return formatTime(v)
				end },
				{ key = "ExpiresAt", title = "Läuft ab", width = 1.4, format = function(v)
					return formatExpiry(v)
				end },
				{ key = "Source", title = "Quelle", width = 0.8 },
			}
		elseif tab == "Warnings" then
			return {
				{ key = "UserId", title = "UserId", width = 1 },
				{ key = "Reason", title = "Grund", width = 3 },
				{ key = "ModeratorId", title = "Moderator", width = 1 },
				{ key = "Timestamp", title = "Zeit", width = 1.6, format = function(v)
					return formatTime(v)
				end },
				{ key = "Source", title = "Quelle", width = 0.8 },
			}
		elseif tab == "Mutes" then
			return {
				{ key = "UserId", title = "UserId", width = 1 },
				{ key = "Reason", title = "Grund", width = 2.4 },
				{ key = "ModeratorId", title = "Moderator", width = 1 },
				{ key = "Timestamp", title = "Zeit", width = 1.4, format = function(v)
					return formatTime(v)
				end },
				{ key = "ExpiresAt", title = "Läuft ab", width = 1.4, format = function(v)
					return formatExpiry(v)
				end },
				{ key = "Source", title = "Quelle", width = 0.8 },
			}
		end
		return {
			{ key = "UserId", title = "UserId", width = 0.9 },
			{ key = "Type", title = "Typ", width = 0.9 },
			{ key = "Reason", title = "Grund", width = 2.6 },
			{ key = "ModeratorId", title = "Moderator", width = 0.9 },
			{ key = "Timestamp", title = "Zeit", width = 1.4, format = function(v)
				return formatTime(v)
			end },
			{ key = "Source", title = "Quelle", width = 0.8 },
		}
	end

	local function mountTable(tab: string, rows: { any })
		body:ClearAllChildren()
		selectedRecord = nil
		local cols = columnsForTab(tab)
		local tableRoot = Components.Table(cols, rows, function(item)
			selectedRecord = item
		end, { filter = true, pageSize = 100, emptyText = "Keine Einträge vorhanden." })
		tableRoot.Parent = body
	end

	loadTab = function(tab: string)
		if destroyed then
			return
		end
		loading = true
		loadToken += 1
		local token = loadToken
		setStatus(ctx, string.format("%s werden geladen …", tab))
		body:ClearAllChildren()
		Components.Spinner(string.format("%s werden geladen …", tab)).Parent = body

		task.spawn(function()
			local ok, data = callRequest(ctx, "GetModeration", { kind = tab })
			if destroyed or token ~= loadToken then
				return
			end
			loading = false
			if not ok then
				local message = tostring(data or "Moderationsdaten konnten nicht geladen werden.")
				body:ClearAllChildren()
				local err = Components.ErrorState(message, function()
					loadTab(tab)
				end)
				err.Parent = body
				notify(ctx, "error", "Moderation", message)
				setStatus(ctx, "Moderationsdaten konnten nicht geladen werden.")
				return
			end
			local rows = normalizeRows(toRows(data))
			mountTable(tab, rows)
			setStatus(ctx, string.format("%s geladen: %d Einträge.", tab, #rows))
		end)
	end

	refreshButton.Activated:Connect(function()
		loadTab(currentTab)
	end)

	unbanButton.Activated:Connect(function()
		if currentTab ~= "Bans" then
			return
		end
		if not has(ctx, "Player.Ban") then
			notify(ctx, "warning", "Berechtigung", "Dir fehlt die Berechtigung für Unban.")
			return
		end
		if type(selectedRecord) ~= "table" then
			notify(ctx, "warning", "Unban", "Bitte zuerst einen Ban-Eintrag auswählen.")
			return
		end
		local userId = tonumber(selectedRecord.UserId or selectedRecord.userId)
		if not userId or userId < 1 or userId % 1 ~= 0 then
			notify(ctx, "error", "Unban", "Der ausgewählte Eintrag enthält keine gültige UserId.")
			return
		end
		Components.Dialog(root, "Ban aufheben", string.format("Grund für das Aufheben des Bans von %d eingeben …", userId), function(reason)
			local cmd = string.format("unban %d %s", userId, escapeArg(ctx, reason))
			setStatus(ctx, "Unban wird ausgeführt …")
			task.spawn(function()
				local result = callCommand(ctx, cmd)
				if destroyed then
					return
				end
				if type(result) == "table" and result.success == true then
					notify(ctx, "success", "Unban", tostring(result.message or "Ban wurde aufgehoben."))
					loadTab("Bans")
				else
					local message = type(result) == "table" and tostring(result.message or "Unban fehlgeschlagen.") or "Unban fehlgeschlagen."
					notify(ctx, "error", "Unban", message)
					setStatus(ctx, "Unban fehlgeschlagen.")
				end
			end)
		end, { reasonRequired = true, danger = true, confirmText = "Ban aufheben" })
	end)

	local api = {}

	function api:OnShow()
		visible = true
		updateUnbanVisibility()
		loadTab(currentTab)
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
