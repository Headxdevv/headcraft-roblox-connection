--!nonstrict
-- Protokolle: Admin-, Security- und System-Logs.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)

local Page = {}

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
	if type(data.logs) == "table" then
		return data.logs
	end
	if type(data.entries) == "table" then
		return data.entries
	end
	if type(data.items) == "table" then
		return data.items
	end
	if #data > 0 then
		return data
	end
	return {}
end

function Page.new(parentFrame: Frame, ctx: any)
	local maid = Maid.new()
	local Components = ctx.Components
	local Theme = ctx.Theme
	local destroyed = false
	local visible = false
	local currentTab = "Admin"
	local loading = false
	local loadToken = 0

	local root = Instance.new("Frame")
	root.Name = "LogsPage"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = parentFrame

	local title = Components.Label("Protokolle", Theme.TextSize.Title, Theme.Colors.Text, true)
	title.Size = UDim2.new(1, -140, 0, 32)
	title.Parent = root

	local subtitle = Components.Label("Admin-, Sicherheits- und Systemprotokolle.", Theme.TextSize.Body, Theme.Colors.TextSecondary)
	subtitle.Position = UDim2.fromOffset(0, 30)
	subtitle.Size = UDim2.new(1, -140, 0, 20)
	subtitle.Parent = root

	local refreshButton = Components.Button("Aktualisieren", "secondary")
	refreshButton.AnchorPoint = Vector2.new(1, 0)
	refreshButton.Position = UDim2.new(1, 0, 0, 0)
	refreshButton.Size = UDim2.fromOffset(128, 34)
	refreshButton.Parent = root

	local body = Components.Frame("Body", UDim2.new(1, 0, 1, -114), Color3.new())
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromOffset(0, 114)
	body.Parent = root

	local function mountTable(rows: { any })
		body:ClearAllChildren()
		local columns = {
			{ key = "Timestamp", title = "Zeit", width = 1.5, format = function(v) return formatTime(v) end },
			{ key = "Level", title = "Level", width = 0.8 },
			{ key = "Tag", title = "Tag", width = 1.2 },
			{ key = "Message", title = "Nachricht", width = 3.2 },
		}
		local normalized = {}
		for _, item in ipairs(rows) do
			if type(item) == "table" then
				table.insert(normalized, {
					Timestamp = item.Timestamp or item.timestamp or item.Time or item.time,
					Level = tostring(item.Level or item.level or "-"),
					Tag = tostring(item.Tag or item.tag or item.Category or item.category or "-"),
					Message = tostring(item.Message or item.message or "-"),
					raw = item,
				})
			end
		end
		table.sort(normalized, function(a, b)
			return (tonumber(a.Timestamp) or 0) > (tonumber(b.Timestamp) or 0)
		end)
		local tableRoot, _ = Components.Table(columns, normalized, nil, { filter = true, pageSize = 100, emptyText = "Keine Protokolleinträge vorhanden." })
		tableRoot.Parent = body
	end

	local function loadTab(tab: string)
		if destroyed or loading then
			return
		end
		loading = true
		loadToken += 1
		local token = loadToken
		setStatus(ctx, string.format("%s-Protokolle werden geladen …", tab))
		body:ClearAllChildren()
		Components.Spinner("Protokolle werden geladen …").Parent = body
		task.spawn(function()
			local ok, data = callRequest(ctx, "GetLogs", { kind = tab, limit = 200 })
			if destroyed or token ~= loadToken then
				return
			end
			loading = false
			if not ok then
				local message = tostring(data or "Protokolle konnten nicht geladen werden.")
				body:ClearAllChildren()
				Components.ErrorState(message, function()
					loadTab(tab)
				end).Parent = body
				notify(ctx, "error", "Protokolle", message)
				return
			end
			local rows = toArray(data)
			mountTable(rows)
			setStatus(ctx, string.format("%s-Protokolle geladen: %d Einträge.", tab, #rows))
		end)
	end

	local tabsBar, selectTab = Components.Tabs({ "Admin", "Security", "System" }, function(name)
		currentTab = name
		loadTab(name)
	end)
	tabsBar.Position = UDim2.fromOffset(0, 64)
	tabsBar.Size = UDim2.new(1, 0, 0, 38)
	tabsBar.Parent = root

	refreshButton.Activated:Connect(function()
		loadTab(currentTab)
	end)

	local api = {}
	function api:OnShow()
		visible = true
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
