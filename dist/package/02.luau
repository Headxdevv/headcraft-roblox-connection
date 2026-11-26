--!nonstrict
local ServerStorage = game:GetService("ServerStorage")
local staging = ServerStorage:FindFirstChild("_HeadcraftPackageStaging")
assert(staging, "Paket-Staging fehlt – zuerst 01.luau ausführen")
local function add(path, className, source)
	local segments = string.split(path, "/")
	local cur = staging
	for i = 1, #segments - 1 do
		local nxt = cur:FindFirstChild(segments[i])
		if not nxt then
			nxt = Instance.new("Folder"); nxt.Name = segments[i]; nxt.Parent = cur
		end
		cur = nxt
	end
	local name = segments[#segments]
	local existing = cur:FindFirstChild(name)
	if existing and existing.ClassName ~= className then
		local inst = Instance.new(className); inst.Name = name
		for _, c in ipairs(existing:GetChildren()) do c.Parent = inst end
		existing:Destroy(); inst.Parent = cur; existing = inst
	end
	local inst = existing or Instance.new(className)
	inst.Name = name
	inst.Source = source
	inst.Parent = cur
end
add("ReplicatedStorage/Headcraft/Client/AdminUI", "ModuleScript", [=[
--!nonstrict
-- Admin-Oberfläche. Sie wird ausschließlich für berechtigte Spieler zur Laufzeit
-- in PlayerGui erzeugt; Nicht-Admins erhalten dieses Modul gar nicht erst.
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Theme = require(ReplicatedStorage.Headcraft.Client.Interface.Theme)
local Components = require(ReplicatedStorage.Headcraft.Client.Interface.Components)
local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)
local Util = require(ReplicatedStorage.Headcraft.Shared.Utilities.Util)
local Signal = require(ReplicatedStorage.Headcraft.Shared.Utilities.Signal)
local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)
local SharedConfig = require(ReplicatedStorage.Headcraft.Shared.Configuration)

local AdminUI = {}
AdminUI.__index = AdminUI

local WINDOW_WIDTH = 1100
local WINDOW_HEIGHT = 680
local HEADER_HEIGHT = 56
local FOOTER_HEIGHT = 28
local SIDEBAR_WIDTH = 220
local TWEEN = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local PAGE_ORDER = { "Overview", "Players", "Moderation", "AntiCheat", "Commands", "Permissions", "Logs", "Settings" }
local PAGE_LABELS = {
	Overview = "Übersicht",
	Players = "Spieler",
	Moderation = "Moderation",
	AntiCheat = "Anti-Cheat",
	Commands = "Commands",
	Permissions = "Berechtigungen",
	Logs = "Protokolle",
	Settings = "Einstellungen",
}
local PAGE_PERMISSIONS = {
	Overview = { "Admin.Panel" },
	Players = { "Admin.Panel" },
	Moderation = { "Moderation.ViewHistory" },
	AntiCheat = { "AntiCheat.ViewDetections" },
	Commands = { "Admin.Panel" },
	Permissions = { "Admin.ManageRanks", "Admin.ManagePermissions" },
	Logs = { "Logs.View" },
	Settings = { "Admin.Panel" },
}

local function toPermissionSet(value: any): { [string]: boolean }
	local set = {}
	if type(value) ~= "table" then
		return set
	end
	for key, entry in pairs(value) do
		if type(key) == "string" and entry == true then
			set[key] = true
		elseif type(entry) == "string" then
			set[entry] = true
		end
	end
	return set
end

local function toPermissionList(value: any): { string }
	local list = {}
	for permission in pairs(toPermissionSet(value)) do
		table.insert(list, permission)
	end
	table.sort(list)
	return list
end

local function escapeArgument(text: any): string
	local value = string.gsub(tostring(text or ""), "[\r\n]", " ")
	value = string.gsub(value, "\\", "\\\\")
	value = string.gsub(value, '"', '\\"')
	return '"' .. value .. '"'
end

local function buildCommand(name: any, userId: any, reason: any): string
	if type(name) ~= "string" or not string.match(name, "^[%w_]+$") then
		return ""
	end
	if type(userId) ~= "number" or userId < 1 or userId % 1 ~= 0 then
		return ""
	end
	local text = ("%s %d"):format(name, userId)
	if type(reason) == "string" and reason ~= "" then
		return text .. " " .. escapeArgument(reason)
	end
	return text
end

local function addWindowDecoration(window: Frame)
	Theme.corner(Theme.Radius.Medium).Parent = window
	Theme.stroke(Theme.Colors.Border, 0.35, 1).Parent = window
end

function AdminUI.new(client: any, bootstrap: any?): any
	local data = type(bootstrap) == "table" and bootstrap or {}
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local permissions = toPermissionSet(data.permissions)
	local self = setmetatable({
		_client = client,
		_maid = Maid.new(),
		_permissions = permissions,
		_permissionList = toPermissionList(data.permissions),
		_rank = type(data.rank) == "string" and data.rank or "Player",
		_prefix = type(data.prefix) == "string" and data.prefix or ";",
		_version = type(data.version) == "string" and data.version or Constants.Version,
		_visible = false,
		_sidebarOpen = true,
		_sidebarUserSet = false,
		_navButtons = {},
		_loadedModules = {},
		_pageInstance = nil,
		_activePage = nil,
		_notify = function() end,
		_tweenToken = 0,
	}, AdminUI)

	self._isAdmin = self:Has("Admin.Panel")

	local gui = Instance.new("ScreenGui")
	gui.Name = "HeadcraftAdminUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 10
	gui.Parent = playerGui
	self._gui = gui
	self._maid:Give(gui)

	local mini = Components.Button("Admin", "primary")
	mini.Name = "ToggleButton"
	mini.Size = UDim2.fromOffset(76, 28)
	mini.Position = UDim2.fromOffset(12, 12)
	mini.ZIndex = 40
	mini.Parent = gui
	mini.Activated:Connect(function()
		self:Toggle()
	end)
	self._miniButton = mini

	local root = Components.Frame("Window", UDim2.fromOffset(WINDOW_WIDTH, WINDOW_HEIGHT), Color3.new())
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.new(0.5, 0, 0.54, 0)
	root.BackgroundTransparency = 1
	root.Visible = false
	root.Parent = gui
	self._root = root

	local scale = Instance.new("UIScale")
	scale.Scale = 1
	scale.Parent = root
	self._scale = scale

	local shadow = Components.Frame("Shadow", UDim2.new(1, 0, 1, 0), Color3.new())
	shadow.BackgroundTransparency = 0.45
	shadow.Position = UDim2.fromOffset(0, 8)
	shadow.ZIndex = 1
	Theme.corner(Theme.Radius.Medium).Parent = shadow
	shadow.Parent = root

	local window = Components.Frame("Panel", UDim2.new(1, 0, 1, 0), Theme.Colors.Background)
	window.ZIndex = 2
	addWindowDecoration(window)
	window.Parent = root
	self._window = window

	local header = Components.Frame("Header", UDim2.new(1, 0, 0, HEADER_HEIGHT), Theme.Colors.Surface)
	header.ZIndex = 3
	header.Parent = window

	local title = Components.Label("Headcraft · Verwaltung", Theme.TextSize.Heading, Theme.Colors.Text, true)
	-- Rechts neben dem 112 px breiten Menü-Button (x = 16) beginnen, sonst überlappen sich beide.
	title.Position = UDim2.fromOffset(144, 8)
	title.Size = UDim2.new(1, -260, 0, 24)
	title.ZIndex = 4
	title.Parent = header

	local subtitle = Components.Label(("Rang %s · Version %s · Präfix %s"):format(self._rank, self._version, self._prefix), Theme.TextSize.Small, Theme.Colors.TextSecondary)
	subtitle.Position = UDim2.fromOffset(144, 32)
	subtitle.Size = UDim2.new(1, -260, 0, 18)
	subtitle.ZIndex = 4
	subtitle.Parent = header
	self._subtitle = subtitle

	local menuButton = Components.Button("Menü", "ghost")
	menuButton.Size = UDim2.fromOffset(112, 30)
	menuButton.Position = UDim2.fromOffset(16, 13)
	menuButton.ZIndex = 4
	menuButton.Parent = header
	menuButton.Activated:Connect(function()
		self._sidebarUserSet = true
		self:SetSidebar(not self._sidebarOpen)
	end)
	self._menuButton = menuButton

	local closeButton = Components.Button("Schließen", "ghost")
	closeButton.Size = UDim2.fromOffset(92, 30)
	closeButton.Position = UDim2.new(1, -104, 0.5, -15)
	closeButton.ZIndex = 4
	closeButton.Parent = header
	closeButton.Activated:Connect(function()
		self:SetVisible(false)
	end)

	local sidebar = Components.Frame("Sidebar", UDim2.fromOffset(SIDEBAR_WIDTH, WINDOW_HEIGHT - HEADER_HEIGHT - FOOTER_HEIGHT), Theme.Colors.Surface)
	sidebar.Position = UDim2.fromOffset(0, HEADER_HEIGHT)
	sidebar.ZIndex = 3
	sidebar.Parent = window
	local sidebarLayout = Instance.new("UIListLayout")
	sidebarLayout.Padding = UDim.new(0, 4)
	sidebarLayout.Parent = sidebar
	local sidebarPadding = Instance.new("UIPadding")
	sidebarPadding.PaddingTop = UDim.new(0, 12)
	sidebarPadding.PaddingLeft = UDim.new(0, 12)
	sidebarPadding.PaddingRight = UDim.new(0, 12)
	sidebarPadding.Parent = sidebar
	self._sidebar = sidebar

	local content = Components.Frame("Content", UDim2.new(1, -SIDEBAR_WIDTH, 1, -HEADER_HEIGHT - FOOTER_HEIGHT), Theme.Colors.Background)
	content.Position = UDim2.fromOffset(SIDEBAR_WIDTH, HEADER_HEIGHT)
	content.ZIndex = 3
	content.Parent = window
	local contentPadding = Instance.new("UIPadding")
	contentPadding.PaddingTop = UDim.new(0, 16)
	contentPadding.PaddingBottom = UDim.new(0, 16)
	contentPadding.PaddingLeft = UDim.new(0, 16)
	contentPadding.PaddingRight = UDim.new(0, 16)
	contentPadding.Parent = content
	self._content = content

	local pageFrame = Components.Frame("Page", UDim2.fromScale(1, 1), Color3.new())
	pageFrame.BackgroundTransparency = 1
	pageFrame.ZIndex = 4
	pageFrame.Parent = content
	self._pageFrame = pageFrame

	local footer = Components.Frame("Footer", UDim2.new(1, 0, 0, FOOTER_HEIGHT), Theme.Colors.Surface)
	footer.Position = UDim2.new(0, 0, 1, -FOOTER_HEIGHT)
	footer.ZIndex = 3
	footer.Parent = window
	local status = Components.Label("Bereit.", Theme.TextSize.Small, Theme.Colors.TextSecondary)
	status.Position = UDim2.fromOffset(16, 5)
	status.Size = UDim2.new(1, -32, 0, 18)
	status.ZIndex = 4
	status.Parent = footer
	self._status = status

	self._ctx = self:MakeContext()

	local keyName = SharedConfig.Interface and SharedConfig.Interface.ToggleKey or "F2"
	local keyCode = Enum.KeyCode[keyName] or Enum.KeyCode.F2
	self._maid:Give(UserInputService.InputBegan:Connect(function(keyObject, processed)
		if processed or keyObject.KeyCode ~= keyCode then
			return
		end
		self:Toggle()
	end))

	local camera = workspace.CurrentCamera
	if camera then
		self._maid:Give(camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			self:UpdateLayout()
		end))
		self:UpdateLayout()
	end

	self:BuildNav()
	if self._isAdmin then
		self:OpenPage("Overview")
	end
	return self
end

function AdminUI:Has(permission: string): boolean
	if type(permission) ~= "string" then
		return false
	end
	if self._permissions["*"] or self._permissions[permission] then
		return true
	end
	local family = string.match(permission, "^([%w]+)%.")
	return family ~= nil and self._permissions[family .. ".*"] == true or false
end

function AdminUI:HasAny(permissions: { string }?): boolean
	if type(permissions) ~= "table" or #permissions == 0 then
		return true
	end
	for _, permission in ipairs(permissions) do
		if self:Has(permission) then
			return true
		end
	end
	return false
end

function AdminUI:MakeContext()
	local ui = self
	local client = self._client

	-- Seiten rufen die Kontextfunktionen mal mit Punkt, mal mit Doppelpunkt auf (ctx.Request(...) bzw.
	-- ctx:Request(...)). Ist das erste Argument der Kontext selbst (oder die UI), wird es übersprungen.
	local context
	local function isSelf(value)
		return value == ui or (context ~= nil and value == context)
	end
	local function action(first, second, third)
		if isSelf(first) then
			return second, third
		end
		return first, second
	end

	context = {
		Client = client,
		Theme = Theme,
		Components = Components,
		Constants = Constants,
		Maid = Maid,
		Util = Util,
		Signal = Signal,
		Prefix = self._prefix,
		Rank = self._rank,
		Version = self._version,
	}

	context.Permissions = self._permissionList
	context.Request = function(a, b, c)
		local name, args = action(a, b, c)
		return client:Request(name, args)
	end
	context.Command = function(a, b)
		local text = action(a, b)
		return client:Command(text)
	end
	context.Autocomplete = function(a, b)
		local text = action(a, b)
		return client:Autocomplete(text)
	end
	context.OnPush = function(a, b)
		local channel, fn = action(a, b)
		return client:OnPush(channel, fn)
	end
	context.Report = function(a, b, c)
		local kind, data = action(a, b, c)
		return client:Report(kind, data)
	end
	context.HasPermission = function(a, b)
		local permission = action(a, b)
		return ui:Has(permission)
	end
	context.OpenPage = function(a, b)
		local name = action(a, b)
		return ui:OpenPage(name)
	end
	context.Notify = function(a, b, c, d)
		if isSelf(a) then
			ui._notify(b, c, d)
		else
			ui._notify(a, b, c)
		end
	end
	context.SetStatus = function(a, b)
		local text = action(a, b)
		ui:SetStatus(text)
	end
	context.Escape = function(a, b)
		local text = action(a, b)
		return escapeArgument(text)
	end
	context.BuildCommand = function(a, b, c, d)
		if isSelf(a) then
			return buildCommand(b, c, d)
		end
		return buildCommand(a, b, c)
	end
	return context
end

function AdminUI:SetNotify(fn: (kind: string, title: string, message: string) -> ())
	if type(fn) == "function" then
		self._notify = fn
	end
end

function AdminUI:SetStatus(text: string)
	self._status.Text = tostring(text or "Bereit.")
end

function AdminUI:BuildNav()
	for _, child in ipairs(self._sidebar:GetChildren()) do
		if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
			child:Destroy()
		end
	end
	table.clear(self._navButtons)
	for _, name in ipairs(PAGE_ORDER) do
		if self:HasAny(PAGE_PERMISSIONS[name]) then
			local button = Components.Button(PAGE_LABELS[name], "ghost")
			button.Name = "Nav" .. name
			button.Size = UDim2.new(1, 0, 0, 38)
			button.Parent = self._sidebar
			self._navButtons[name] = button
			button.Activated:Connect(function()
				self:OpenPage(name)
			end)
		end
	end
	if next(self._navButtons) == nil then
		local hint = Components.Label("Keine zugänglichen Bereiche.", Theme.TextSize.Small, Theme.Colors.TextSecondary)
		hint.Position = UDim2.fromOffset(12, 12)
		hint.Parent = self._sidebar
	end
	self:UpdateNavState()
end

function AdminUI:UpdateNavState()
	for name, button in pairs(self._navButtons) do
		local active = name == self._activePage
		button.BackgroundColor3 = active and Theme.Colors.Accent or Theme.Colors.Surface
		button.TextColor3 = active and Theme.Colors.Text or Theme.Colors.TextSecondary
	end
end

function AdminUI:ShowErrorPage(message: string)
	self._pageFrame:ClearAllChildren()
	local errorState = Components.ErrorState(message, function()
		if self._activePage then
			self:OpenPage(self._activePage)
		end
	end)
	errorState.ZIndex = 5
	errorState.Parent = self._pageFrame
end

function AdminUI:OpenPage(name: string): boolean
	if type(name) ~= "string" or not self:HasAny(PAGE_PERMISSIONS[name]) then
		return false
	end
	if self._activePage == name and self._pageInstance then
		if type(self._pageInstance.OnShow) == "function" then
			pcall(function()
				self._pageInstance:OnShow()
			end)
		end
		return true
	end
	if self._pageInstance then
		local current = self._pageInstance
		pcall(function()
			current:Destroy()
		end)
		self._pageInstance = nil
	end
	self._activePage = name
	self._pageFrame:ClearAllChildren()
	self:UpdateNavState()
	self:SetStatus(("Bereich: %s"):format(PAGE_LABELS[name] or name))

	local moduleScript = self._loadedModules[name]
	if moduleScript == nil then
		moduleScript = script.Pages:FindFirstChild(name)
		self._loadedModules[name] = moduleScript
	end
	if not moduleScript then
		self:ShowErrorPage(("Seite %s ist nicht vorhanden."):format(name))
		return false
	end
	local ok, pageModule = pcall(require, moduleScript)
	if not ok or type(pageModule) ~= "table" or type(pageModule.new) ~= "function" then
		self:ShowErrorPage(("Seite %s konnte nicht geladen werden."):format(name))
		return false
	end
	local built, page = pcall(pageModule.new, self._pageFrame, self._ctx)
	if not built or type(page) ~= "table" or type(page.Destroy) ~= "function" then
		self:ShowErrorPage(("Seite %s konnte nicht aufgebaut werden."):format(name))
		return false
	end
	self._pageInstance = page
	if type(page.OnShow) == "function" then
		pcall(function()
			page:OnShow()
		end)
	end
	return true
end

function AdminUI:DestroyPages()
	if self._pageInstance then
		local current = self._pageInstance
		pcall(function()
			current:Destroy()
		end)
		self._pageInstance = nil
	end
	self._activePage = nil
	self._pageFrame:ClearAllChildren()
end

function AdminUI:RefreshPermissions(permissions: any, rank: string?)
	local wasAdmin = self._isAdmin
	self._permissions = toPermissionSet(permissions)
	self._permissionList = toPermissionList(permissions)
	if type(rank) == "string" then
		self._rank = rank
	end
	self._isAdmin = self:Has("Admin.Panel")
	self._subtitle.Text = ("Rang %s · Version %s · Präfix %s"):format(self._rank, self._version, self._prefix)

	if not self._isAdmin then
		self:DestroyPages()
		self:BuildNav()
		self:SetVisible(false)
		self._miniButton.Visible = false
		return
	end

	self._miniButton.Visible = true
	self:BuildNav()
	if not wasAdmin then
		self:OpenPage("Overview")
		self:SetVisible(true)
		return
	end
	if self._activePage and not self:HasAny(PAGE_PERMISSIONS[self._activePage]) then
		self:DestroyPages()
		local first = nil
		for _, name in ipairs(PAGE_ORDER) do
			if self:HasAny(PAGE_PERMISSIONS[name]) then
				first = name
				break
			end
		end
		if first then
			self:OpenPage(first)
		else
			self:SetVisible(false)
		end
	end
end

function AdminUI:SetVisible(open: boolean, instant: boolean?)
	self._visible = open == true
	self._tweenToken += 1
	local token = self._tweenToken
	if self._visible then
		self._miniButton.Text = "Schließen"
		self._root.Visible = true
		if instant then
			self._root.Position = UDim2.new(0.5, 0, 0.5, 0)
			return
		end
		self._root.Position = UDim2.new(0.5, 0, 0.54, 0)
		local tween = TweenService:Create(self._root, TWEEN, { Position = UDim2.new(0.5, 0, 0.5, 0) })
		tween:Play()
		tween.Completed:Once(function()
			if token ~= self._tweenToken then
				tween:Cancel()
			end
		end)
		return
	end
	self._miniButton.Text = "Admin"
	if instant then
		self._root.Visible = false
		return
	end
	local tween = TweenService:Create(self._root, TWEEN, { Position = UDim2.new(0.5, 0, 0.56, 0) })
	tween:Play()
	tween.Completed:Once(function()
		if token == self._tweenToken and not self._visible then
			self._root.Visible = false
		end
	end)
end

function AdminUI:Toggle()
	self:SetVisible(not self._visible)
end

function AdminUI:IsVisible()
	return self._visible
end

function AdminUI:SetSidebar(open: boolean)
	self._sidebarOpen = open == true
	self:UpdateLayout()
end

function AdminUI:UpdateLayout()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local viewport = camera.ViewportSize
	local scale = math.clamp(math.min(1, viewport.X / 1180, viewport.Y / 740), 0.5, 1)
	self._scale.Scale = scale
	local compact = viewport.X < 760
	if not self._sidebarUserSet then
		self._sidebarOpen = not compact
	end
	self._sidebar.Visible = self._sidebarOpen
	local contentX = self._sidebarOpen and SIDEBAR_WIDTH or 0
	self._content.Position = UDim2.fromOffset(contentX, HEADER_HEIGHT)
	self._content.Size = UDim2.new(1, -contentX, 1, -HEADER_HEIGHT - FOOTER_HEIGHT)
	self._menuButton.Text = self._sidebarOpen and "Menü zu" or "Menü"
	self._miniButton.Size = UDim2.fromOffset(compact and 44 or 76, 28)
	self._miniButton.Text = compact and "HC" or (self._visible and "Schließen" or "Admin")
end

function AdminUI:Destroy()
	self._maid:Clean()
	self:DestroyPages()
	table.clear(self._navButtons)
	table.clear(self._loadedModules)
end

return AdminUI
]=])
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/AntiCheat", "ModuleScript", [=[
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
]=])
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Commands", "ModuleScript", [=[
--!nonstrict
-- Commands: Browser, Konsole mit Autocomplete und History.
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)

local Page = {}

local HISTORY_LIMIT = 50
local COMMAND_HISTORY_LIMIT = 100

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

local function callAutocomplete(ctx: any, text: string): { suggestions: { any } }
	if type(ctx.Autocomplete) == "function" then
		local ok, result = pcall(function()
			return ctx:Autocomplete(text)
		end)
		if ok and type(result) == "table" then
			return result
		end
	end
	if ctx.Client and type(ctx.Client.Autocomplete) == "function" then
		local ok, result = pcall(function()
			return ctx.Client:Autocomplete(text)
		end)
		if ok and type(result) == "table" then
			return result
		end
	end
	return { suggestions = {} }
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

local function toArray(data: any): { any }
	if type(data) ~= "table" then
		return {}
	end
	if type(data.commands) == "table" then
		return data.commands
	end
	if type(data.history) == "table" then
		return data.history
	end
	if type(data.items) == "table" then
		return data.items
	end
	if #data > 0 then
		return data
	end
	return {}
end

local function formatArgs(args: any): string
	if type(args) ~= "table" then
		return "-"
	end
	local parts = {}
	for _, arg in ipairs(args) do
		if type(arg) == "table" then
			local name = tostring(arg.Name or arg.name or "?")
			local typ = tostring(arg.Type or arg.type or "string")
			local required = arg.Required == true or arg.required == true
			local piece = string.format("%s:%s", name, typ)
			if required then
				piece = piece .. "!"
			end
			table.insert(parts, piece)
		elseif type(arg) == "string" then
			table.insert(parts, arg)
		end
	end
	if #parts == 0 then
		return "-"
	end
	return table.concat(parts, ", ")
end

local function formatAliases(aliases: any): string
	if type(aliases) ~= "table" then
		return "-"
	end
	local parts = {}
	for _, a in ipairs(aliases) do
		if type(a) == "string" and a ~= "" then
			table.insert(parts, a)
		end
	end
	if #parts == 0 then
		return "-"
	end
	return table.concat(parts, ", ")
end

function Page.new(parentFrame: Frame, ctx: any)
	local maid = Maid.new()
	local Components = ctx.Components
	local Theme = ctx.Theme
	local destroyed = false
	local visible = false

	local commands: { any } = {}
	local serverHistory: { any } = {}
	local localHistory: { string } = {}
	local localHistoryIndex = 0
	local suggestions: { any } = {}
	local suggestionIndex = 0
	local autocompleteToken = 0

	local root = Instance.new("Frame")
	root.Name = "CommandsPage"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = parentFrame

	local title = Components.Label("Commands", Theme.TextSize.Title, Theme.Colors.Text, true)
	title.Size = UDim2.new(1, -140, 0, 32)
	title.Parent = root

	local subtitle = Components.Label("Command-Browser, Konsole und History.", Theme.TextSize.Body, Theme.Colors.TextSecondary)
	subtitle.Position = UDim2.fromOffset(0, 30)
	subtitle.Size = UDim2.new(1, -140, 0, 20)
	subtitle.Parent = root

	local refreshButton = Components.Button("Aktualisieren", "secondary")
	refreshButton.AnchorPoint = Vector2.new(1, 0)
	refreshButton.Position = UDim2.new(1, 0, 0, 0)
	refreshButton.Size = UDim2.fromOffset(128, 34)
	refreshButton.Parent = root

	local left = Components.Card("Verfügbare Commands")
	left.Position = UDim2.fromOffset(0, 64)
	left.Size = UDim2.new(0.58, -8, 1, -64)
	left.Parent = root

	local right = Components.Card("Konsole & History")
	right.Position = UDim2.new(0.58, 8, 0, 64)
	right.Size = UDim2.new(0.42, -8, 1, -64)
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
		{ key = "Name", title = "Name", width = 1.2 },
		{ key = "Category", title = "Kategorie", width = 1 },
		{ key = "Description", title = "Beschreibung", width = 2.2 },
		{ key = "Aliases", title = "Aliase", width = 1.1 },
		{ key = "Args", title = "Argumente", width = 1.8 },
	}
	local tableRoot, renderTable = Components.Table(columns, {}, nil, { filter = true, pageSize = 100, emptyText = "Keine Commands verfügbar." })
	tableRoot.Parent = leftBody

	local consoleOutput = Instance.new("ScrollingFrame")
	consoleOutput.Name = "ConsoleOutput"
	consoleOutput.BackgroundColor3 = Theme.Colors.Background
	consoleOutput.BackgroundTransparency = 0
	consoleOutput.BorderSizePixel = 0
	consoleOutput.Position = UDim2.fromOffset(0, 0)
	consoleOutput.Size = UDim2.new(1, 0, 1, -164)
	consoleOutput.CanvasSize = UDim2.fromOffset(0, 0)
	consoleOutput.AutomaticCanvasSize = Enum.AutomaticSize.Y
	consoleOutput.ScrollBarThickness = 5
	consoleOutput.Parent = rightBody
	Theme.corner(Theme.Radius.Small).Parent = consoleOutput
	Theme.stroke().Parent = consoleOutput
	local outputPadding = Instance.new("UIPadding")
	outputPadding.PaddingTop = UDim.new(0, 8)
	outputPadding.PaddingBottom = UDim.new(0, 8)
	outputPadding.PaddingLeft = UDim.new(0, 8)
	outputPadding.PaddingRight = UDim.new(0, 8)
	outputPadding.Parent = consoleOutput
	local outputLayout = Instance.new("UIListLayout")
	outputLayout.Padding = UDim.new(0, 4)
	outputLayout.Parent = consoleOutput

	local function appendOutput(text: string, color: Color3?)
		local line = Components.Label(text, Theme.TextSize.Small, color or Theme.Colors.Text)
		line.Size = UDim2.new(1, -4, 0, 0)
		line.AutomaticSize = Enum.AutomaticSize.Y
		line.TextWrapped = true
		line.TextXAlignment = Enum.TextXAlignment.Left
		line.TextYAlignment = Enum.TextYAlignment.Top
		line.RichText = false
		line.Parent = consoleOutput

		local children = {}
		for _, child in ipairs(consoleOutput:GetChildren()) do
			if child:IsA("TextLabel") then
				table.insert(children, child)
			end
		end
		while #children > COMMAND_HISTORY_LIMIT do
			children[1]:Destroy()
			table.remove(children, 1)
		end
		task.defer(function()
			if consoleOutput.Parent then
				consoleOutput.CanvasPosition = Vector2.new(0, math.max(0, consoleOutput.AbsoluteCanvasSize.Y))
			end
		end)
	end

	local inputRow = Components.Frame("InputRow", UDim2.new(1, 0, 0, 36), Color3.new())
	inputRow.BackgroundTransparency = 1
	inputRow.Position = UDim2.new(0, 0, 1, -156)
	inputRow.Parent = rightBody

	local commandInput = Components.TextInput("Command eingeben … (; optional)")
	commandInput.Size = UDim2.new(1, -92, 1, 0)
	commandInput.Parent = inputRow

	local runButton = Components.Button("Ausführen", "primary")
	runButton.AnchorPoint = Vector2.new(1, 0)
	runButton.Position = UDim2.new(1, 0, 0, 0)
	runButton.Size = UDim2.fromOffset(84, 36)
	runButton.Parent = inputRow

	local suggestionsFrame = Components.Frame("Suggestions", UDim2.new(1, 0, 0, 0), Theme.Colors.SurfaceRaised)
	suggestionsFrame.AutomaticSize = Enum.AutomaticSize.Y
	suggestionsFrame.Position = UDim2.new(0, 0, 1, -116)
	suggestionsFrame.Visible = false
	suggestionsFrame.ZIndex = 20
	Theme.corner(Theme.Radius.Small).Parent = suggestionsFrame
	Theme.stroke().Parent = suggestionsFrame
	suggestionsFrame.Parent = rightBody
	local suggestionsLayout = Instance.new("UIListLayout")
	suggestionsLayout.Padding = UDim.new(0, 2)
	suggestionsLayout.Parent = suggestionsFrame
	local suggestionsPadding = Instance.new("UIPadding")
	suggestionsPadding.PaddingTop = UDim.new(0, 4)
	suggestionsPadding.PaddingBottom = UDim.new(0, 4)
	suggestionsPadding.PaddingLeft = UDim.new(0, 4)
	suggestionsPadding.PaddingRight = UDim.new(0, 4)
	suggestionsPadding.Parent = suggestionsFrame

	local function clearSuggestions()
		for _, child in ipairs(suggestionsFrame:GetChildren()) do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
	end

	local function renderSuggestions()
		clearSuggestions()
		if #suggestions == 0 then
			suggestionsFrame.Visible = false
			return
		end
		suggestionsFrame.Visible = true
		local max = math.min(#suggestions, 8)
		for i = 1, max do
			local entry = suggestions[i]
			local text = type(entry) == "table" and tostring(entry.display or entry.text or "") or tostring(entry)
			local desc = type(entry) == "table" and tostring(entry.description or "") or ""
			local button = Components.Button(desc ~= "" and (text .. "  ·  " .. desc) or text, "ghost")
			button.Size = UDim2.new(1, 0, 0, 28)
			button.TextXAlignment = Enum.TextXAlignment.Left
			button.ZIndex = 21
			if i == suggestionIndex then
				button.BackgroundColor3 = Theme.Colors.Accent
				button.TextColor3 = Theme.Colors.Text
			end
			button.Parent = suggestionsFrame
			local btnPadding = Instance.new("UIPadding")
			btnPadding.PaddingLeft = UDim.new(0, 8)
			btnPadding.Parent = button
			button.Activated:Connect(function()
				local value = type(entry) == "table" and tostring(entry.text or entry.display or "") or tostring(entry)
				commandInput.Text = value
				commandInput.CursorPosition = #commandInput.Text + 1
				suggestions = {}
				suggestionIndex = 0
				renderSuggestions()
				commandInput:CaptureFocus()
			end)
		end
	end

	local function acceptSuggestion(): boolean
		if suggestionIndex < 1 or suggestionIndex > #suggestions then
			return false
		end
		local entry = suggestions[suggestionIndex]
		local value = type(entry) == "table" and tostring(entry.text or entry.display or "") or tostring(entry)
		commandInput.Text = value
		commandInput.CursorPosition = #commandInput.Text + 1
		suggestions = {}
		suggestionIndex = 0
		renderSuggestions()
		return true
	end

	local function requestAutocomplete(text: string)
		autocompleteToken += 1
		local token = autocompleteToken
		task.spawn(function()
			local result = callAutocomplete(ctx, text)
			if destroyed or token ~= autocompleteToken then
				return
			end
			local list = {}
			if type(result) == "table" and type(result.suggestions) == "table" then
				for _, s in ipairs(result.suggestions) do
					if type(s) == "table" or type(s) == "string" then
						table.insert(list, s)
					end
					if #list >= 8 then
						break
					end
				end
			end
			suggestions = list
			suggestionIndex = #suggestions > 0 and 1 or 0
			renderSuggestions()
		end)
	end

	commandInput:GetPropertyChangedSignal("Text"):Connect(function()
		local text = commandInput.Text
		if string.gsub(text, "%s", "") == "" then
			suggestions = {}
			suggestionIndex = 0
			renderSuggestions()
			return
		end
		requestAutocomplete(text)
	end)

	commandInput.Focused:Connect(function()
		if commandInput.Text ~= "" then
			requestAutocomplete(commandInput.Text)
		end
	end)

	commandInput.FocusLost:Connect(function()
		task.delay(0.15, function()
			if not destroyed then
				suggestionsFrame.Visible = false
			end
		end)
	end)

	maid:Give(UserInputService.InputBegan:Connect(function(input, _processed)
		if not visible or destroyed then
			return
		end
		if not commandInput:IsFocused() then
			return
		end
		if input.KeyCode == Enum.KeyCode.Tab then
			if #suggestions > 0 then
				acceptSuggestion()
				task.defer(function()
					if not destroyed and commandInput.Parent then
						commandInput:CaptureFocus()
						commandInput.CursorPosition = #commandInput.Text + 1
					end
				end)
			end
			return
		end
		if input.KeyCode == Enum.KeyCode.Down then
			if #suggestions > 0 then
				suggestionIndex = math.clamp(suggestionIndex + 1, 1, #suggestions)
				renderSuggestions()
			elseif #localHistory > 0 and localHistoryIndex > 0 then
				localHistoryIndex -= 1
				if localHistoryIndex == 0 then
					commandInput.Text = ""
				else
					commandInput.Text = localHistory[#localHistory - localHistoryIndex + 1] or ""
				end
				commandInput.CursorPosition = #commandInput.Text + 1
			end
			return
		end
		if input.KeyCode == Enum.KeyCode.Up then
			if #suggestions > 0 then
				suggestionIndex = math.clamp(suggestionIndex - 1, 1, #suggestions)
				renderSuggestions()
			elseif #localHistory > 0 then
				localHistoryIndex = math.clamp(localHistoryIndex + 1, 1, #localHistory)
				local idx = #localHistory - localHistoryIndex + 1
				commandInput.Text = localHistory[idx] or ""
				commandInput.CursorPosition = #commandInput.Text + 1
			end
			return
		end
	end))

	local function executeConsole()
		local text = commandInput.Text
		if string.gsub(text, "%s", "") == "" then
			return
		end
		table.insert(localHistory, text)
		while #localHistory > HISTORY_LIMIT do
			table.remove(localHistory, 1)
		end
		localHistoryIndex = 0
		appendOutput("> " .. text, Theme.Colors.TextSecondary)
		commandInput.Text = ""
		suggestions = {}
		suggestionIndex = 0
		renderSuggestions()
		setStatus(ctx, "Command wird ausgeführt …")
		task.spawn(function()
			local result = callCommand(ctx, text)
			if destroyed then
				return
			end
			if type(result) == "table" and result.success == true then
				appendOutput(tostring(result.message or "Erfolgreich ausgeführt."), Theme.Colors.Success)
				setStatus(ctx, "Command erfolgreich ausgeführt.")
			else
				local message = type(result) == "table" and tostring(result.message or "Command fehlgeschlagen.") or "Command fehlgeschlagen."
				appendOutput(message, Theme.Colors.Error)
				setStatus(ctx, "Command fehlgeschlagen.")
			end
		end)
	end

	runButton.Activated:Connect(executeConsole)
	commandInput.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			executeConsole()
		end
	end)

	local historyLabel = Components.Label("Server-History", Theme.TextSize.Small, Theme.Colors.TextSecondary, true)
	historyLabel.Position = UDim2.new(0, 0, 1, -72)
	historyLabel.Size = UDim2.new(1, 0, 0, 18)
	historyLabel.Parent = rightBody

	local historyList = Instance.new("ScrollingFrame")
	historyList.BackgroundTransparency = 1
	historyList.BorderSizePixel = 0
	historyList.Position = UDim2.new(0, 0, 1, -52)
	historyList.Size = UDim2.new(1, 0, 0, 52)
	historyList.CanvasSize = UDim2.fromOffset(0, 0)
	historyList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	historyList.ScrollBarThickness = 4
	historyList.Parent = rightBody
	local historyLayout = Instance.new("UIListLayout")
	historyLayout.Padding = UDim.new(0, 2)
	historyLayout.Parent = historyList

	local function renderServerHistory()
		for _, child in ipairs(historyList:GetChildren()) do
			if child:IsA("TextLabel") then
				child:Destroy()
			end
		end
		local max = math.min(#serverHistory, 10)
		for i = 1, max do
			local entry = serverHistory[i]
			local text
			if type(entry) == "table" then
				text = tostring(entry.rawText or entry.command or entry.Command or entry.message or "")
				if text == "" then
					local uid = tostring(entry.userId or entry.UserId or "?")
					local cmd = tostring(entry.commandName or entry.CommandName or "Command")
					text = string.format("%s: %s", uid, cmd)
				end
			else
				text = tostring(entry)
			end
			local line = Components.Label(text, Theme.TextSize.Small, Theme.Colors.TextSecondary)
			line.Size = UDim2.new(1, 0, 0, 16)
			line.TextTruncate = Enum.TextTruncate.AtEnd
			line.Parent = historyList
		end
		if max == 0 then
			local empty = Components.Label("Keine Command-History verfügbar.", Theme.TextSize.Small, Theme.Colors.TextSecondary)
			empty.Size = UDim2.new(1, 0, 0, 16)
			empty.Parent = historyList
		end
	end

	local function loadData()
		if destroyed then
			return
		end
		setStatus(ctx, "Commands werden geladen …")
		task.spawn(function()
			local okCmd, cmdData = callRequest(ctx, "GetCommands")
			local okHist, histData = callRequest(ctx, "GetCommandHistory")
			if destroyed then
				return
			end
			if okCmd then
				table.clear(commands)
				for _, item in ipairs(toArray(cmdData)) do
					if type(item) == "table" then
						table.insert(commands, {
							Name = tostring(item.Name or item.name or "-"),
							Category = tostring(item.Category or item.category or "-"),
							Description = tostring(item.Description or item.description or "-"),
							Aliases = formatAliases(item.Aliases or item.aliases),
							Args = formatArgs(item.Args or item.args),
							raw = item,
						})
					end
				end
				table.sort(commands, function(a, b)
					if a.Category == b.Category then
						return string.lower(a.Name) < string.lower(b.Name)
					end
					return string.lower(a.Category) < string.lower(b.Category)
				end)
				renderTable(commands)
			else
				notify(ctx, "error", "Commands", tostring(cmdData or "Commands konnten nicht geladen werden."))
			end
			if okHist then
				table.clear(serverHistory)
				for _, item in ipairs(toArray(histData)) do
					table.insert(serverHistory, item)
				end
				renderServerHistory()
			end
			setStatus(ctx, string.format("%d Commands geladen.", #commands))
		end)
	end

	refreshButton.Activated:Connect(loadData)

	local api = {}

	function api:OnShow()
		visible = true
		loadData()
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
]=])
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Logs", "ModuleScript", [=[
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
]=])
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Moderation", "ModuleScript", [=[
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
]=])
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Overview", "ModuleScript", [=[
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
]=])
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Permissions", "ModuleScript", [=[
--!nonstrict
-- Berechtigungen: Rollen, Matrix, Zuweisungen und Command-basierte Änderungen.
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

local KNOWN_PERMISSIONS = {
	"Player.Kick", "Player.Ban", "Player.Teleport", "Player.Manage",
	"Moderation.Warn", "Moderation.Mute", "Moderation.ViewHistory",
	"AntiCheat.ViewDetections", "AntiCheat.Manage",
	"Admin.ManageRanks", "Admin.ManagePermissions", "Admin.Panel",
	"Server.Manage", "Server.Announce", "Server.Shutdown",
	"Logs.View", "Logs.Manage",
}

local function toArray(data: any): { any }
	if type(data) ~= "table" then
		return {}
	end
	if type(data.roles) == "table" then
		return data.roles
	end
	if #data > 0 then
		return data
	end
	return {}
end

local function roleHasPermission(role: any, permission: string): boolean
	if type(role) ~= "table" then
		return false
	end
	local perms = role.Permissions or role.permissions
	if type(perms) ~= "table" then
		return false
	end
	for _, p in ipairs(perms) do
		if p == "*" or p == permission then
			return true
		end
		local family = string.match(permission, "^([%w]+)%.")
		if family and p == family .. ".*" then
			return true
		end
	end
	local inherits = role.Inherits or role.inherits
	-- Inheritance resolution is server-side; we display what's in data.
	-- If server provides resolved, use it.
	local resolved = role.ResolvedPermissions or role.resolvedPermissions
	if type(resolved) == "table" then
		for _, p in ipairs(resolved) do
			if p == "*" or p == permission then
				return true
			end
			local family = string.match(permission, "^([%w]+)%.")
			if family and p == family .. ".*" then
				return true
			end
		end
	end
	return false
end

function Page.new(parentFrame: Frame, ctx: any)
	local maid = Maid.new()
	local Components = ctx.Components
	local Theme = ctx.Theme
	local destroyed = false
	local visible = false

	local roles: { any } = {}
	local assignments: { any } = {}

	local root = Instance.new("Frame")
	root.Name = "PermissionsPage"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = parentFrame

	local title = Components.Label("Berechtigungen", Theme.TextSize.Title, Theme.Colors.Text, true)
	title.Size = UDim2.new(1, -140, 0, 32)
	title.Parent = root

	local subtitle = Components.Label("Rollen, Berechtigungsmatrix und Zuweisungen.", Theme.TextSize.Body, Theme.Colors.TextSecondary)
	subtitle.Position = UDim2.fromOffset(0, 30)
	subtitle.Size = UDim2.new(1, -140, 0, 20)
	subtitle.Parent = root

	local refreshButton = Components.Button("Aktualisieren", "secondary")
	refreshButton.AnchorPoint = Vector2.new(1, 0)
	refreshButton.Position = UDim2.new(1, 0, 0, 0)
	refreshButton.Size = UDim2.fromOffset(128, 34)
	refreshButton.Parent = root

	local left = Components.Card("Rollen & Matrix")
	left.Position = UDim2.fromOffset(0, 64)
	left.Size = UDim2.new(0.62, -8, 1, -64)
	left.Parent = root

	local right = Components.Card("Zuweisungen & Änderungen")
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

	local canManageRanks = has(ctx, "Admin.ManageRanks")
	local canManagePerms = has(ctx, "Admin.ManagePermissions")

	local function renderMatrix()
		leftBody:ClearAllChildren()
		local scroll = Instance.new("ScrollingFrame")
		scroll.BackgroundTransparency = 1
		scroll.BorderSizePixel = 0
		scroll.Size = UDim2.fromScale(1, 1)
		scroll.CanvasSize = UDim2.fromOffset(0, 0)
		scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		scroll.ScrollBarThickness = 5
		scroll.Parent = leftBody
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 6)
		layout.Parent = scroll

		if #roles == 0 then
			Components.EmptyState("Keine Rollen verfügbar.").Parent = scroll
			return
		end

		local sortedRoles = table.clone(roles)
		table.sort(sortedRoles, function(a, b)
			return (tonumber(a.Priority or a.priority) or 0) > (tonumber(b.Priority or b.priority) or 0)
		end)

		for _, role in ipairs(sortedRoles) do
			local roleName = tostring(role.Name or role.name or "Rolle")
			local priority = tonumber(role.Priority or role.priority) or 0
			local card = Components.Frame("Role", UDim2.new(1, -4, 0, 0), Theme.Colors.SurfaceRaised)
			card.AutomaticSize = Enum.AutomaticSize.Y
			Theme.corner(Theme.Radius.Small).Parent = card
			card.Parent = scroll
			local pad = Instance.new("UIPadding")
			pad.PaddingTop = UDim.new(0, 8)
			pad.PaddingBottom = UDim.new(0, 8)
			pad.PaddingLeft = UDim.new(0, 10)
			pad.PaddingRight = UDim.new(0, 10)
			pad.Parent = card
			local vlayout = Instance.new("UIListLayout")
			vlayout.Padding = UDim.new(0, 4)
			vlayout.Parent = card

			local header = Components.Label(string.format("%s (Priorität %d)", roleName, priority), Theme.TextSize.Body, Theme.Colors.Text, true)
			header.Size = UDim2.new(1, 0, 0, 20)
			header.Parent = card

			local inherits = role.Inherits or role.inherits
			if type(inherits) == "table" and #inherits > 0 then
				local inh = Components.Label("Erbt von: " .. table.concat(inherits, ", "), Theme.TextSize.Small, Theme.Colors.TextSecondary)
				inh.Size = UDim2.new(1, 0, 0, 16)
				inh.TextWrapped = true
				inh.Parent = card
			end

			local permText = {}
			for _, perm in ipairs(KNOWN_PERMISSIONS) do
				if roleHasPermission(role, perm) then
					table.insert(permText, perm)
				end
			end
			local permsLabel = Components.Label(#permText > 0 and ("Berechtigungen: " .. table.concat(permText, ", ")) or "Berechtigungen: keine direkten", Theme.TextSize.Small, Theme.Colors.TextSecondary)
			permsLabel.Size = UDim2.new(1, 0, 0, 0)
			permsLabel.AutomaticSize = Enum.AutomaticSize.Y
			permsLabel.TextWrapped = true
			permsLabel.Parent = card
		end
	end

	local loadData

	local function renderAssignmentsAndActions()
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

		local assignTitle = Components.Label("Spielerzuweisungen", Theme.TextSize.Subheading, Theme.Colors.Text, true)
		assignTitle.Size = UDim2.new(1, 0, 0, 24)
		assignTitle.Parent = scroll

		if #assignments == 0 then
			local empty = Components.Label("Keine Zuweisungen verfügbar.", Theme.TextSize.Small, Theme.Colors.TextSecondary)
			empty.Size = UDim2.new(1, 0, 0, 18)
			empty.Parent = scroll
		else
			local max = math.min(#assignments, 30)
			for i = 1, max do
				local entry = assignments[i]
				if type(entry) == "table" then
					local uid = tostring(entry.userId or entry.UserId or "?")
					local rank = tostring(entry.rank or entry.Rank or "-")
					local line = Components.Label(string.format("UserId %s → %s", uid, rank), Theme.TextSize.Small, Theme.Colors.Text)
					line.Size = UDim2.new(1, 0, 0, 18)
					line.TextTruncate = Enum.TextTruncate.AtEnd
					line.Parent = scroll
				end
			end
		end

		local actionTitle = Components.Label("Änderungen", Theme.TextSize.Subheading, Theme.Colors.Text, true)
		actionTitle.Size = UDim2.new(1, 0, 0, 24)
		actionTitle.Parent = scroll

		local userIdInput = Components.TextInput("UserId …")
		userIdInput.Size = UDim2.new(1, 0, 0, 36)
		userIdInput.Parent = scroll

		local rankInput = Components.TextInput("Rangname (z. B. Moderator) …")
		rankInput.Size = UDim2.new(1, 0, 0, 36)
		rankInput.Parent = scroll

		local permInput = Components.TextInput("Permission (z. B. Player.Kick) …")
		permInput.Size = UDim2.new(1, 0, 0, 36)
		permInput.Parent = scroll

		local function runCommandText(text: string)
			setStatus(ctx, "Command wird ausgeführt …")
			task.spawn(function()
				local result = callCommand(ctx, text)
				if destroyed then return end
				if type(result) == "table" and result.success then
					notify(ctx, "success", "Berechtigungen", tostring(result.message or "Aktion erfolgreich ausgeführt."))
					loadData()
				else
					notify(ctx, "error", "Berechtigungen", type(result) == "table" and tostring(result.message or "Aktion fehlgeschlagen.") or "Aktion fehlgeschlagen.")
				end
			end)
		end

		local function makeActionButton(text: string, permission: string, variant: string, builder: () -> string?)
			local button = Components.Button(text, variant)
			button.Size = UDim2.new(1, 0, 0, 34)
			button.Parent = scroll
			local allowed = has(ctx, permission)
			button.Active = allowed
			button.AutoButtonColor = allowed
			button.TextTransparency = allowed and 0 or 0.45
			button.BackgroundTransparency = allowed and 0 or 0.35
			if allowed then
				button.Activated:Connect(function()
					local cmd = builder()
					if not cmd or cmd == "" then
						notify(ctx, "warning", "Berechtigungen", "Bitte gültige Eingaben machen.")
						return
					end
					runCommandText(cmd)
				end)
			end
		end

		local function numericUserId(): number?
			local n = tonumber(userIdInput.Text)
			if not n or n < 1 or n % 1 ~= 0 then
				return nil
			end
			return n
		end

		makeActionButton("Rang setzen (setrank)", "Admin.ManageRanks", "primary", function()
			local uid = numericUserId()
			local rankName = string.gsub(rankInput.Text, "^%s+", "")
			rankName = string.gsub(rankName, "%s+$", "")
			if not uid or rankName == "" then
				return nil
			end
			return string.format("setrank %d %s", uid, escapeArg(ctx, rankName))
		end)

		makeActionButton("Rang entfernen (removerank)", "Admin.ManageRanks", "secondary", function()
			local uid = numericUserId()
			if not uid then return nil end
			return string.format("removerank %d", uid)
		end)

		makeActionButton("Permission gewähren (grantpermission)", "Admin.ManagePermissions", "secondary", function()
			local uid = numericUserId()
			local perm = string.gsub(permInput.Text, "^%s+", "")
			perm = string.gsub(perm, "%s+$", "")
			if not uid or perm == "" then return nil end
			return string.format("grantpermission %d %s", uid, escapeArg(ctx, perm))
		end)

		makeActionButton("Permission entziehen (revokepermission)", "Admin.ManagePermissions", "danger", function()
			local uid = numericUserId()
			local perm = string.gsub(permInput.Text, "^%s+", "")
			perm = string.gsub(perm, "%s+$", "")
			if not uid or perm == "" then return nil end
			return string.format("revokepermission %d %s", uid, escapeArg(ctx, perm))
		end)

		local hint = Components.Label("Änderungen werden serverseitig über Commands ausgeführt und geprüft.", Theme.TextSize.Small, Theme.Colors.TextSecondary)
		hint.Size = UDim2.new(1, 0, 0, 32)
		hint.TextWrapped = true
		hint.Parent = scroll
	end

	loadData = function()
		if destroyed then
			return
		end
		setStatus(ctx, "Berechtigungen werden geladen …")
		task.spawn(function()
			local ok, data = callRequest(ctx, "GetRoles")
			if destroyed then
				return
			end
			if not ok or type(data) ~= "table" then
				local message = tostring(data or "Berechtigungen konnten nicht geladen werden.")
				notify(ctx, "error", "Berechtigungen", message)
				leftBody:ClearAllChildren()
				Components.ErrorState(message, loadData).Parent = leftBody
				rightBody:ClearAllChildren()
				Components.EmptyState("Keine Daten.").Parent = rightBody
				return
			end
			table.clear(roles)
			for _, role in ipairs(toArray(data)) do
				if type(role) == "table" then
					table.insert(roles, role)
				end
			end
			table.clear(assignments)
			local as = data.assignments or data.Assignments
			if type(as) == "table" then
				for _, entry in ipairs(as) do
					if type(entry) == "table" then
						table.insert(assignments, entry)
					end
				end
			end
			renderMatrix()
			renderAssignmentsAndActions()
			setStatus(ctx, string.format("%d Rollen geladen.", #roles))
		end)
	end

	refreshButton.Activated:Connect(loadData)

	local api = {}
	function api:OnShow()
		visible = true
		loadData()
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
]=])
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Players", "ModuleScript", [=[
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
]=])
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Settings", "ModuleScript", [=[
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

	local function renderSettings(data: any)
		clearSection(statusBody)
		clearSection(configBody)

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
]=])
add("ReplicatedStorage/Headcraft/Client/ChatControl", "ModuleScript", [=[
--!nonstrict
-- Schaltet die Chat-Oberfläche des lokalen Spielers ab, solange er gemutet ist, und stellt danach
-- exakt den vorherigen Zustand wieder her. Hatte das Spiel den Chat selbst deaktiviert, bleibt er aus.
-- Rein kosmetisch: Die Zustellung von Nachrichten blockiert der Server (MuteService), ein
-- manipulierter Client gewinnt durch erneutes Einschalten nichts.
local StarterGui = game:GetService("StarterGui")
local TextChatService = game:GetService("TextChatService")

local ChatControl = {}
ChatControl.__index = ChatControl

local CORE_GUI_RETRIES = 10 -- SetCoreGuiEnabled schlägt fehl, solange die CoreScripts noch laden
local CORE_GUI_RETRY_DELAY = 0.5

local function isLegacyChat(): boolean
	local ok, version = pcall(function()
		return TextChatService.ChatVersion
	end)
	return ok and version == Enum.ChatVersion.LegacyChatService
end

local function setCoreChat(enabled: boolean)
	for _ = 1, CORE_GUI_RETRIES do
		if pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Chat, enabled) then
			return
		end
		task.wait(CORE_GUI_RETRY_DELAY)
	end
end

function ChatControl.new()
	return setmetatable({ _muted = false, _saved = nil }, ChatControl)
end

function ChatControl:SetMuted(muted: boolean)
	if muted == self._muted then
		return
	end
	self._muted = muted

	if muted then
		if isLegacyChat() then
			self._saved = { core = StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Chat) }
			task.spawn(setCoreChat, false)
		else
			self._saved = {
				window = TextChatService.ChatWindowConfiguration.Enabled,
				input = TextChatService.ChatInputBarConfiguration.Enabled,
			}
			TextChatService.ChatWindowConfiguration.Enabled = false
			TextChatService.ChatInputBarConfiguration.Enabled = false
		end
		return
	end

	local saved = self._saved
	self._saved = nil
	if not saved then
		return
	end
	if saved.core ~= nil then
		task.spawn(setCoreChat, saved.core)
	else
		TextChatService.ChatWindowConfiguration.Enabled = saved.window
		TextChatService.ChatInputBarConfiguration.Enabled = saved.input
	end
end

function ChatControl:IsMuted(): boolean
	return self._muted
end

function ChatControl:Destroy()
	self:SetMuted(false)
end

return ChatControl
]=])
add("ReplicatedStorage/Headcraft/Client/CommandClient", "ModuleScript", [=[
--!nonstrict
-- Clientseitiger Wrapper um die Headcraft-Remotes. Alle Eingaben werden begrenzt,
-- bevor sie den Server erreichen; der Server bleibt trotzdem autoritativ.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Headcraft.Shared.Utilities.Signal)
local Util = require(ReplicatedStorage.Headcraft.Shared.Utilities.Util)
local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)

local CommandClient = {}
CommandClient.__index = CommandClient

local MAX_STRING = 500
local MAX_ENTRIES = 50
local MAX_DEPTH = 3
local DEFAULT_TIMEOUT = 8
local MAX_PUSH_LISTENERS = 32
local REPORT_KINDS = {
	UiError = true,
	InputAnomaly = true,
	DetectionSeen = true,
}

local function finiteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Kopiert nur wertebasierte, flache genug Strukturen. Zyklen werden abgewiesen.
local function sanitize(value: any, depth: number, seen: { [any]: boolean }): (boolean, any?, string?)
	if depth > MAX_DEPTH then
		return false, nil, "Daten sind zu tief verschachtelt."
	end
	if type(value) == "string" then
		if #value > MAX_STRING then
			return false, nil, "String ist zu lang."
		end
		return true, value
	elseif type(value) == "number" then
		if not finiteNumber(value) then
			return false, nil, "Ungültige Zahl."
		end
		return true, value
	elseif type(value) == "boolean" then
		return true, value
	elseif type(value) == "table" then
		if seen[value] then
			return false, nil, "Zyklische Daten sind nicht erlaubt."
		end
		seen[value] = true
		local count = 0
		local out = {}
		for key, child in pairs(value) do
			if type(key) ~= "string" and type(key) ~= "number" then
				seen[value] = nil
				return false, nil, "Ungültiger Tabellenschlüssel."
			end
			if finiteNumber(key) and (key < -1e12 or key > 1e12) then
				seen[value] = nil
				return false, nil, "Ungültiger Tabellenschlüssel."
			end
			count += 1
			if count > MAX_ENTRIES then
				seen[value] = nil
				return false, nil, "Tabelle ist zu groß."
			end
			local ok, cleaned, err = sanitize(child, depth + 1, seen)
			if not ok then
				seen[value] = nil
				return false, nil, err
			end
			out[key] = cleaned
		end
		seen[value] = nil
		return true, out
	end
	return false, nil, "Ungültiger Datentyp."
end

local function copyBounded(value: any, maxEntries: number, maxString: number, maxDepth: number): any?
	if type(value) ~= "table" or maxDepth <= 0 then
		return nil
	end
	local out = {}
	local count = 0
	for key, child in pairs(value) do
		if type(key) ~= "string" and type(key) ~= "number" then
			return nil
		end
		count += 1
		if count > maxEntries then
			return nil
		end
		if type(child) == "string" then
			if #child > maxString then
				return nil
			end
			out[key] = child
		elseif type(child) == "number" or type(child) == "boolean" then
			if not finiteNumber(child) and type(child) == "number" then
				return nil
			end
			out[key] = child
		elseif type(child) == "table" then
			local nested = copyBounded(child, maxEntries, maxString, maxDepth - 1)
			if nested == nil then
				return nil
			end
			out[key] = nested
		else
			return nil
		end
	end
	return out
end

-- RemoteFunctions können ohne Antwort hängen bleiben; der Aufruf wird daher
-- mit einem festen Zeitfenster abgesichert und nie mehrfach zurückgegeben.
local function invoke(remote: RemoteFunction, timeout: number, ...): (boolean, any?)
	local arguments = table.pack(...)
	local done = Signal.new()
	task.spawn(function()
		local ok, result = pcall(function()
			return remote:InvokeServer(table.unpack(arguments, 1, arguments.n))
		end)
		done:Fire(ok, result)
	end)
	local timer = task.delay(timeout, function()
		done:Fire(false, "Zeitüberschreitung beim Serveraufruf.")
	end)
	local ok, result = done:Wait()
	task.cancel(timer)
	done:DisconnectAll()
	return ok, result
end

function CommandClient.WaitForRemotes(timeout: number?, attempts: number?): Folder?
	local waitTime = timeout or 4
	local tries = math.clamp(attempts or 3, 1, 8)
	for _ = 1, tries do
		local headcraft = ReplicatedStorage:FindFirstChild("Headcraft")
		if headcraft then
			local existingRemotes = headcraft:FindFirstChild("Remotes")
			if existingRemotes and existingRemotes:IsA("Folder")
				and existingRemotes:FindFirstChild(Constants.RemoteNames.Request)
				and existingRemotes:FindFirstChild(Constants.RemoteNames.Push) then
				return existingRemotes
			end
		end
		local ok, folder = pcall(function()
			local headcraftFolder = ReplicatedStorage:WaitForChild("Headcraft", waitTime)
			return headcraftFolder:WaitForChild("Remotes", waitTime)
		end)
		if ok and folder and folder:IsA("Folder") then
			return folder
		end
	end
	return nil
end

function CommandClient.new(remotes: Folder): CommandClient?
	if not remotes or not remotes:IsA("Folder") then
		return nil
	end

	local names = Constants.RemoteNames
	local found = {}
	for _, name in pairs(names) do
		local remote = remotes:FindFirstChild(name)
		if not remote then
			local ok, waited = pcall(function()
				return remotes:WaitForChild(name, 3)
			end)
			remote = ok and waited or nil
		end
		if not remote then
			return nil
		end
		found[name] = remote
	end

	local self = setmetatable({
		_remotes = remotes,
		_request = found[names.Request],
		_command = found[names.Command],
		_autocomplete = found[names.Autocomplete],
		_push = found[names.Push],
		_clientReport = found[names.ClientReport],
		_channels = {},
		_listenerCounts = {},
		_lastReport = -1e9,
	}, CommandClient)

	self._pushConnection = self._push.OnClientEvent:Connect(function(channel: any, payload: any)
		if type(channel) ~= "string" or #channel == 0 or #channel > 64 then
			return
		end
		if type(payload) ~= "table" then
			return
		end
		local signal = self._channels[channel]
		if signal then
			signal:Fire(payload)
		end
	end)

	return self
end

function CommandClient:Request(action: string, args: table?, timeout: number?): (boolean, any?)
	if type(action) ~= "string" or #action == 0 or #action > 64 then
		return false, "Ungültige Request-Aktion."
	end
	local payload = {}
	if args ~= nil then
		local ok, cleaned, err = sanitize(args, 1, {})
		if not ok then
			return false, err or "Ungültige Request-Argumente."
		end
		payload = cleaned :: table
	end

	local ok, response = invoke(self._request, timeout or DEFAULT_TIMEOUT, action, payload)
	if not ok then
		return false, tostring(response)
	end
	if type(response) ~= "table" or type(response.ok) ~= "boolean" then
		return false, "Ungültige Antwort vom Server."
	end
	if response.ok then
		return true, response.data
	end
	return false, tostring(response.error or "Der Server hat die Anfrage abgelehnt.")
end

function CommandClient:Command(text: string): any
	if type(text) ~= "string" or #text == 0 or #text > MAX_STRING then
		return { success = false, message = "Ungültiger Command-Text." }
	end
	local ok, response = invoke(self._command, DEFAULT_TIMEOUT, text)
	if not ok then
		return { success = false, message = tostring(response) }
	end
	if type(response) ~= "table" or type(response.success) ~= "boolean" then
		return { success = false, message = "Ungültige Command-Antwort vom Server." }
	end
	return {
		success = response.success,
		message = tostring(response.message or ""),
		data = response.data,
	}
end

function CommandClient:Autocomplete(text: string): { suggestions: { any } }
	if type(text) ~= "string" or #text > MAX_STRING then
		return { suggestions = {} }
	end
	local ok, response = invoke(self._autocomplete, 4, text)
	if not ok or type(response) ~= "table" or type(response.suggestions) ~= "table" then
		return { suggestions = {} }
	end
	local suggestions = {}
	for _, entry in pairs(response.suggestions) do
		if #suggestions >= MAX_ENTRIES then
			break
		end
		if type(entry) == "table" and type(entry.text) == "string" and #entry.text <= MAX_STRING then
			table.insert(suggestions, {
				text = entry.text,
				display = type(entry.display) == "string" and Util.truncate(entry.display, MAX_STRING) or entry.text,
				description = type(entry.description) == "string" and Util.truncate(entry.description, MAX_STRING) or nil,
			})
		end
	end
	return { suggestions = suggestions }
end

function CommandClient:OnPush(channel: string, fn: (payload: table) -> ()): any
	if type(channel) ~= "string" or #channel == 0 or #channel > 64 or type(fn) ~= "function" then
		return { Disconnect = function() end }
	end
	if (self._listenerCounts[channel] or 0) >= MAX_PUSH_LISTENERS then
		return { Disconnect = function() end }
	end
	local signal = self._channels[channel]
	if not signal then
		signal = Signal.new()
		self._channels[channel] = signal
	end
	self._listenerCounts[channel] = (self._listenerCounts[channel] or 0) + 1
	local connection = signal:Connect(function(payload: table)
		local ok, err = pcall(fn, payload)
		if not ok then
			warn("[Headcraft] Push-Listener fehlgeschlagen:", tostring(err))
		end
	end)
	local count = self._listenerCounts[channel]
	return {
		Disconnect = function()
			if count ~= self._listenerCounts[channel] then
				return
			end
			connection:Disconnect()
			self._listenerCounts[channel] = math.max(0, (self._listenerCounts[channel] or 1) - 1)
		end,
	}
end

-- Nur Indizien, nie automatische Sanktionen. Maximal ein Report pro 30 Sekunden.
function CommandClient:Report(kind: string, data: table?): boolean
	if type(kind) ~= "string" or not REPORT_KINDS[kind] then
		return false
	end
	local now = os.clock()
	if now - self._lastReport < 30 then
		return false
	end
	local payload = data and copyBounded(data, 8, 120, 2) or {}
	if payload == nil then
		return false
	end
	self._lastReport = now
	pcall(function()
		self._clientReport:FireServer(kind, payload)
	end)
	return true
end

function CommandClient:Destroy()
	if self._pushConnection then
		self._pushConnection:Disconnect()
		self._pushConnection = nil
	end
	for _, signal in pairs(self._channels) do
		signal:DisconnectAll()
	end
	table.clear(self._channels)
	table.clear(self._listenerCounts)
end

return CommandClient
]=])
add("ReplicatedStorage/Headcraft/Client/Console", "ModuleScript", [=[
--!nonstrict
-- Headcraft-Konsole: Befehlszeile am oberen Bildschirmrand (Standard: F3).
-- • Vorschläge vom Server (Commands, Spieler, Ränge, Permissions, …) während der Eingabe
-- • Pfeil hoch/runter wählt einen Vorschlag, ohne Vorschläge blättert es durch die eigene History
-- • Tab übernimmt den markierten Vorschlag, Enter führt aus, Escape oder erneut F3 schließt
-- • Darunter: Signatur des aktuellen Commands mit hervorgehobenem Argument
-- Die Konsole ist reine Bedienoberfläche: Rechte, Parsing und Ausführung prüft ausschließlich der Server.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Theme = require(ReplicatedStorage.Headcraft.Client.Interface.Theme)
local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)

local Console = {}
Console.__index = Console

local MAX_WIDTH = 760
local ROW_HEIGHT = 26
local MAX_VISIBLE_SUGGESTIONS = 8
local MAX_OUTPUT_LINES = 60
local OUTPUT_HEIGHT = 168
local MAX_HISTORY = 50
local AUTOCOMPLETE_DEBOUNCE = 0.12 -- hält die Anfragen unter dem Server-Limit (20 pro 5 s)
local MONO = Font.fromEnum(Enum.Font.RobotoMono)

local function richEscape(text: string): string
	return (string.gsub(text, "[<>&\"']", {
		["<"] = "&lt;", [">"] = "&gt;", ["&"] = "&amp;", ['"'] = "&quot;", ["'"] = "&apos;",
	}))
end

local function colorHex(color: Color3): string
	return string.format("#%02X%02X%02X", math.floor(color.R * 255), math.floor(color.G * 255), math.floor(color.B * 255))
end

-- Zerlegt die Eingabe wie der Server-Parser grob in Tokens (Anführungszeichen halten Leerzeichen zusammen).
local function tokenize(text: string): ({ string }, boolean)
	local tokens = {}
	local current, inQuote = "", false
	for _, char in utf8.codes(text) do
		local c = utf8.char(char)
		if c == '"' then
			inQuote = not inQuote
		elseif string.match(c, "%s") and not inQuote then
			if current ~= "" then
				table.insert(tokens, current)
				current = ""
			end
		else
			current ..= c
		end
	end
	if current ~= "" then
		table.insert(tokens, current)
	end
	local endsWithSpace = string.match(text, "%s$") ~= nil and not inQuote
	return tokens, endsWithSpace
end

local function label(props)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = props.Font or Theme.Font
	l.TextSize = props.TextSize or Theme.TextSize.Body
	l.TextColor3 = props.Color or Theme.Colors.Text
	l.TextXAlignment = props.AlignX or Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Center
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.RichText = props.Rich == true
	l.Text = props.Text or ""
	l.Size = props.Size or UDim2.fromScale(1, 1)
	l.Position = props.Position or UDim2.new()
	l.Name = props.Name or "Label"
	return l
end

function Console.new(client, options)
	options = options or {}
	local self = setmetatable({}, Console)
	self._client = client
	self._prefix = options.prefix or ";"
	self._toggleKey = Enum.KeyCode[options.toggleKey or "F3"] or Enum.KeyCode.F3
	self._maid = Maid.new()
	self._open = false
	self._suggestions = {}
	self._selected = 1
	self._history = {}
	self._historyIndex = 0
	self._requestId = 0
	self._commands = nil -- Name/Alias → Summary aus GetCommands (für die Signatur-Zeile)
	self._ignoreTextChange = false
	self:_build()
	self:_connect()
	return self
end

function Console:_build()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "HeadcraftConsole"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 1000
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Enabled = false
	self._gui = gui
	self._maid:Give(gui)

	local root = Instance.new("Frame")
	root.Name = "Console"
	root.AnchorPoint = Vector2.new(0.5, 0)
	root.Position = UDim2.new(0.5, 0, 0, 12)
	root.Size = UDim2.new(1, -32, 0, 0)
	root.AutomaticSize = Enum.AutomaticSize.Y
	root.BackgroundColor3 = Theme.Colors.Surface
	root.BackgroundTransparency = 0.04
	root.Parent = gui
	Theme.corner(Theme.Radius.Medium).Parent = root
	Theme.stroke().Parent = root
	local constraint = Instance.new("UISizeConstraint")
	constraint.MaxSize = Vector2.new(MAX_WIDTH, math.huge)
	constraint.Parent = root
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, Theme.Spacing.XS)
	layout.Parent = root
	Theme.padding(Theme.Spacing.S).Parent = root

	-- Ausgabe (letzte Ergebnisse)
	local output = Instance.new("ScrollingFrame")
	output.Name = "Output"
	output.LayoutOrder = 1
	output.BackgroundTransparency = 1
	output.BorderSizePixel = 0
	output.Size = UDim2.new(1, 0, 0, OUTPUT_HEIGHT)
	output.CanvasSize = UDim2.new()
	output.AutomaticCanvasSize = Enum.AutomaticSize.Y
	output.ScrollBarThickness = 4
	output.ScrollBarImageColor3 = Theme.Colors.Border
	output.Visible = false
	output.Parent = root
	local outputLayout = Instance.new("UIListLayout")
	outputLayout.SortOrder = Enum.SortOrder.LayoutOrder
	outputLayout.Parent = output
	self._output = output
	self._outputCount = 0

	-- Eingabezeile
	local inputRow = Instance.new("Frame")
	inputRow.Name = "InputRow"
	inputRow.LayoutOrder = 2
	inputRow.Size = UDim2.new(1, 0, 0, 34)
	inputRow.BackgroundColor3 = Theme.Colors.Background
	inputRow.Parent = root
	Theme.corner(Theme.Radius.Small).Parent = inputRow
	self._inputStroke = Theme.stroke(Theme.Colors.Accent, 0.4)
	self._inputStroke.Parent = inputRow

	local promptLabel = label({ Text = "›", Font = MONO, TextSize = 18, Color = Theme.Colors.Accent,
		Size = UDim2.new(0, 22, 1, 0), Position = UDim2.fromOffset(8, 0), Name = "Prompt" })
	promptLabel.Parent = inputRow

	local input = Instance.new("TextBox")
	input.Name = "Input"
	input.BackgroundTransparency = 1
	input.ClearTextOnFocus = false
	input.FontFace = MONO
	input.TextSize = 15
	input.TextColor3 = Theme.Colors.Text
	input.PlaceholderText = "Command eingeben … (Tab ergänzt, ↑/↓ wählt, Enter führt aus)"
	input.PlaceholderColor3 = Theme.Colors.TextSecondary
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.Text = ""
	input.Size = UDim2.new(1, -40, 1, 0)
	input.Position = UDim2.fromOffset(30, 0)
	input.Parent = inputRow
	self._input = input

	-- Signatur des aktuellen Commands
	local hint = label({ Name = "Hint", Rich = true, Font = MONO, TextSize = Theme.TextSize.Small,
		Color = Theme.Colors.TextSecondary, Size = UDim2.new(1, 0, 0, 18) })
	hint.LayoutOrder = 3
	hint.Visible = false
	hint.Parent = root
	self._hint = hint

	-- Vorschlagsliste
	local list = Instance.new("Frame")
	list.Name = "Suggestions"
	list.LayoutOrder = 4
	list.BackgroundTransparency = 1
	list.Size = UDim2.new(1, 0, 0, 0)
	list.AutomaticSize = Enum.AutomaticSize.Y
	list.Visible = false
	list.Parent = root
	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 2)
	listLayout.Parent = list
	self._list = list
	self._rows = {}
	for index = 1, MAX_VISIBLE_SUGGESTIONS do
		local row = Instance.new("TextButton")
		row.Name = "Suggestion" .. index
		row.LayoutOrder = index
		row.AutoButtonColor = false
		row.Text = ""
		row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
		row.BackgroundColor3 = Theme.Colors.SurfaceRaised
		row.BackgroundTransparency = 1
		row.Visible = false
		row.Parent = list
		Theme.corner(Theme.Radius.Small).Parent = row
		local name = label({ Name = "Display", Font = MONO, TextSize = 14, Size = UDim2.new(0.45, -12, 1, 0),
			Position = UDim2.fromOffset(10, 0) })
		name.Parent = row
		local description = label({ Name = "Description", TextSize = Theme.TextSize.Small,
			Color = Theme.Colors.TextSecondary, Size = UDim2.new(0.55, -10, 1, 0), Position = UDim2.new(0.45, 0, 0, 0) })
		description.Parent = row
		self._maid:Give(row.MouseEnter:Connect(function()
			self:_select(index)
		end))
		self._maid:Give(row.Activated:Connect(function()
			self:_select(index)
			self:_accept()
			input:CaptureFocus()
		end))
		self._rows[index] = { button = row, display = name, description = description }
	end

	gui.Parent = playerGui
end

function Console:_connect()
	local input = self._input

	self._maid:Give(UserInputService.InputBegan:Connect(function(object: InputObject, processed: boolean)
		if object.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		local key = object.KeyCode
		if key == self._toggleKey then
			-- F-Tasten tippen nichts in TextBoxen, daher auch bei fokussierter Eingabe erlaubt;
			-- in fremden Textfeldern (Chat etc.) aber nicht öffnen.
			if not self._open and processed and UserInputService:GetFocusedTextBox() ~= nil then
				return
			end
			self:Toggle()
			return
		end
		if not self._open or not input:IsFocused() then
			return
		end
		if key == Enum.KeyCode.Tab then
			self:_accept()
		elseif key == Enum.KeyCode.Up then
			self:_move(-1)
		elseif key == Enum.KeyCode.Down then
			self:_move(1)
		elseif key == Enum.KeyCode.Escape then
			self:SetOpen(false)
		end
	end))

	self._maid:Give(input:GetPropertyChangedSignal("Text"):Connect(function()
		-- Tab fügt in TextBoxen ein Tabulatorzeichen ein: entfernen und als "Vorschlag übernehmen" werten.
		if string.find(input.Text, "\t", 1, true) then
			self._ignoreTextChange = true
			input.Text = string.gsub(input.Text, "\t", "")
			self._ignoreTextChange = false
			self:_accept()
			return
		end
		if self._ignoreTextChange then
			return
		end
		self._historyIndex = 0
		self:_updateHint()
		self:_requestSuggestions()
	end))

	self._maid:Give(input.FocusLost:Connect(function(enterPressed: boolean)
		if not self._open then
			return
		end
		if enterPressed then
			self:_execute()
			task.defer(function()
				if self._open then
					input:CaptureFocus()
				end
			end)
		elseif UserInputService:IsKeyDown(Enum.KeyCode.Escape) then
			-- Escape nimmt Roblox den Fokus, bevor InputBegan feuert – daher hier schließen.
			self:SetOpen(false)
		end
	end))
end

function Console:SetPrefix(prefix: string?)
	if type(prefix) == "string" and prefix ~= "" then
		self._prefix = prefix
	end
end

function Console:IsOpen(): boolean
	return self._open
end

function Console:Toggle()
	self:SetOpen(not self._open)
end

function Console:SetOpen(open: boolean)
	if open == self._open then
		return
	end
	self._open = open
	self._gui.Enabled = open
	if open then
		if self._commands == nil then
			task.spawn(function()
				self:_loadCommands()
			end)
		end
		-- Erst im nächsten Frame fokussieren, sonst landet das F3-Ereignis selbst noch im Textfeld.
		task.defer(function()
			if self._open then
				self._input:CaptureFocus()
				self._input.CursorPosition = #self._input.Text + 1
			end
		end)
	else
		self._input:ReleaseFocus()
		self:_setSuggestions({})
		GuiService.SelectedObject = nil
	end
end

function Console:_loadCommands()
	local ok, data = self._client:Request("GetCommands")
	if not ok or type(data) ~= "table" then
		return
	end
	local list = type(data.commands) == "table" and data.commands or data
	local map = {}
	for _, command in ipairs(list) do
		if type(command) == "table" and type(command.Name) == "string" then
			map[string.lower(command.Name)] = command
			for _, alias in ipairs(type(command.Aliases) == "table" and command.Aliases or {}) do
				if type(alias) == "string" then
					map[string.lower(alias)] = command
				end
			end
		end
	end
	self._commands = map
	self:_updateHint()
end

-- Text ohne optionalen Präfix, damit Vorschläge sowohl mit als auch ohne ";" funktionieren.
function Console:_stripPrefix(text: string): (string, string)
	local leading = string.match(text, "^%s*") or ""
	local rest = string.sub(text, #leading + 1)
	if string.sub(rest, 1, #self._prefix) == self._prefix then
		return self._prefix, string.sub(rest, #self._prefix + 1)
	end
	return "", rest
end

function Console:_updateHint()
	local _, body = self:_stripPrefix(self._input.Text)
	local tokens, endsWithSpace = tokenize(body)
	local command = tokens[1] and self._commands and self._commands[string.lower(tokens[1])]
	if not command then
		self._hint.Visible = false
		return
	end
	local current = #tokens - 1 + (endsWithSpace and 1 or 0) -- 0 = noch im Command-Namen
	local parts = { "<b>" .. richEscape(command.Name) .. "</b>" }
	local activeDescription = command.Description
	for index, arg in ipairs(type(command.Args) == "table" and command.Args or {}) do
		local text = string.format(arg.Required and "&lt;%s: %s&gt;" or "[%s: %s]", richEscape(tostring(arg.Name)), richEscape(tostring(arg.Type)))
		if index == current or (arg.Rest and current > index) then
			text = string.format('<font color="%s">%s</font>', colorHex(Theme.Colors.Accent), text)
			if type(arg.Description) == "string" and arg.Description ~= "" then
				activeDescription = arg.Description
			end
		end
		table.insert(parts, text)
	end
	local description = type(activeDescription) == "string" and activeDescription ~= ""
		and ("  —  " .. richEscape(activeDescription)) or ""
	self._hint.Text = table.concat(parts, " ") .. description
	self._hint.Visible = true
end

function Console:_requestSuggestions()
	self._requestId += 1
	local requestId = self._requestId
	local text = self._input.Text
	local _, body = self:_stripPrefix(text)
	if string.gsub(body, "%s", "") == "" then
		self:_setSuggestions({})
		return
	end
	task.delay(AUTOCOMPLETE_DEBOUNCE, function()
		if requestId ~= self._requestId or not self._open then
			return
		end
		local response = self._client:Autocomplete(text)
		-- Nur die Antwort auf die neueste Eingabe anzeigen
		if requestId ~= self._requestId or not self._open then
			return
		end
		self:_setSuggestions(type(response) == "table" and type(response.suggestions) == "table" and response.suggestions or {})
	end)
end

function Console:_setSuggestions(suggestions)
	local valid = {}
	for _, entry in ipairs(suggestions) do
		if type(entry) == "table" and type(entry.text) == "string" and #valid < MAX_VISIBLE_SUGGESTIONS then
			table.insert(valid, entry)
		end
	end
	self._suggestions = valid
	self._selected = 1
	for index, row in ipairs(self._rows) do
		local entry = valid[index]
		row.button.Visible = entry ~= nil
		if entry then
			row.display.Text = tostring(entry.display or entry.text)
			row.description.Text = type(entry.description) == "string" and entry.description or ""
		end
	end
	self._list.Visible = #valid > 0
	self:_paintSelection()
end

function Console:_paintSelection()
	for index, row in ipairs(self._rows) do
		local active = index == self._selected and row.button.Visible
		row.button.BackgroundTransparency = active and 0 or 1
		row.button.BackgroundColor3 = active and Theme.Colors.SurfaceRaised or Theme.Colors.Surface
		row.display.TextColor3 = active and Theme.Colors.Accent or Theme.Colors.Text
	end
end

function Console:_select(index: number)
	if self._suggestions[index] then
		self._selected = index
		self:_paintSelection()
	end
end

-- Pfeiltasten: mit Vorschlägen durch die Liste, sonst durch die eigene Command-History.
function Console:_move(direction: number)
	local count = #self._suggestions
	if count > 0 then
		self._selected = ((self._selected - 1 + direction) % count) + 1
		self:_paintSelection()
		return
	end
	if #self._history == 0 then
		return
	end
	-- History: Index 0 = aktuelle Eingabe, 1 = letzter Command, …
	self._historyIndex = math.clamp(self._historyIndex - direction, 0, #self._history)
	local text = self._historyIndex == 0 and "" or self._history[#self._history - self._historyIndex + 1]
	self._ignoreTextChange = true
	self._input.Text = text
	self._input.CursorPosition = #text + 1
	self._ignoreTextChange = false
	self:_updateHint()
end

-- Übernimmt den markierten Vorschlag. Der Server liefert den kompletten Command bis einschließlich
-- des vorgeschlagenen Arguments; ein Leerzeichen dahinter, damit direkt das nächste Argument folgt.
function Console:_accept()
	-- Tab kommt je nach Plattform als InputBegan und/oder als "\t" im Text an – nur einmal übernehmen.
	local now = os.clock()
	if self._lastAccept and now - self._lastAccept < 0.15 then
		return
	end
	local entry = self._suggestions[self._selected]
	if not entry then
		return
	end
	self._lastAccept = now
	local prefix = self:_stripPrefix(self._input.Text)
	local text = prefix .. entry.text .. " "
	self._input.Text = text -- löst die nächste Vorschlagsrunde aus (nächstes Argument)
	self._input.CursorPosition = #text + 1
end

function Console:_appendOutput(text: string, color: Color3)
	self._outputCount += 1
	local line = label({ Name = "Line", Font = MONO, TextSize = 13, Color = color, Text = text,
		Size = UDim2.new(1, -8, 0, 18) })
	line.TextTruncate = Enum.TextTruncate.None
	line.TextWrapped = true
	line.AutomaticSize = Enum.AutomaticSize.Y
	line.LayoutOrder = self._outputCount
	line.Parent = self._output
	local lines = {}
	for _, child in ipairs(self._output:GetChildren()) do
		if child:IsA("TextLabel") then
			table.insert(lines, child)
		end
	end
	if #lines > MAX_OUTPUT_LINES then
		table.sort(lines, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
		for index = 1, #lines - MAX_OUTPUT_LINES do
			lines[index]:Destroy()
		end
	end
	self._output.Visible = true
	task.defer(function()
		self._output.CanvasPosition = Vector2.new(0, math.max(0, self._output.AbsoluteCanvasSize.Y - self._output.AbsoluteSize.Y))
	end)
end

function Console:_execute()
	local text = string.gsub(self._input.Text, "^%s+", "")
	text = string.gsub(text, "%s+$", "")
	local _, body = self:_stripPrefix(text)
	if body == "" then
		return
	end
	if self._history[#self._history] ~= text then
		table.insert(self._history, text)
		if #self._history > MAX_HISTORY then
			table.remove(self._history, 1)
		end
	end
	self._historyIndex = 0
	self._ignoreTextChange = true
	self._input.Text = ""
	self._ignoreTextChange = false
	self:_setSuggestions({})
	self._hint.Visible = false

	self:_appendOutput("› " .. text, Theme.Colors.TextSecondary)
	local result = self._client:Command(body)
	local message = type(result) == "table" and tostring(result.message or "") or "Keine Antwort vom Server."
	local success = type(result) == "table" and result.success == true
	self:_appendOutput(message ~= "" and message or (success and "Ausgeführt." or "Fehlgeschlagen."),
		success and Theme.Colors.Success or Theme.Colors.Error)
end

function Console:Destroy()
	self._open = false
	self._maid:Clean()
end

return Console
]=])
add("ReplicatedStorage/Headcraft/Client/Interface/Components", "ModuleScript", [=[
--!nonstrict
-- UI-Bausteine der Headcraft-Oberfläche. Die bestehenden Signaturen bleiben
-- erhalten; neue Parameter sind optional und ergänzen nur Verhalten.
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Theme = require(script.Parent.Theme)

local Components = {}
local TWEEN = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function addCornerStroke(instance, radius)
	Theme.corner(radius).Parent = instance
	Theme.stroke().Parent = instance
	return instance
end

function Components.Frame(name, size, color)
	local frame = Instance.new("Frame")
	frame.Name = name or "Frame"
	frame.Size = size or UDim2.fromOffset(100, 100)
	frame.BackgroundColor3 = color or Theme.Colors.Surface
	frame.BorderSizePixel = 0
	return frame
end

function Components.Label(text, size, color, bold)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.FontFace = if bold then Theme.FontBold else Theme.Font
	label.TextSize = size or Theme.TextSize.Body
	label.TextColor3 = color or Theme.Colors.Text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Text = text or ""
	label.RichText = false
	return label
end

function Components.Button(text, variant)
	local colors = Theme.Colors
	local palette = {
		primary = { colors.Accent, colors.Text }, secondary = { colors.SurfaceRaised, colors.Text },
		danger = { colors.Error, colors.Text }, ghost = { colors.Surface, colors.TextSecondary },
	}
	local selected = palette[variant or "secondary"] or palette.secondary
	local button = Instance.new("TextButton")
	button.Name = "Button"
	button.AutoButtonColor = false
	button.BackgroundColor3 = selected[1]
	button.BorderSizePixel = 0
	button.FontFace = Theme.Font
	button.Text = text or "Aktion"
	button.TextColor3 = selected[2]
	button.TextSize = Theme.TextSize.Body
	button.Size = UDim2.fromOffset(108, 34)
	addCornerStroke(button, Theme.Radius.Small)
	button.MouseEnter:Connect(function()
		if button.Active then TweenService:Create(button, TWEEN, { BackgroundTransparency = 0.12 }):Play() end
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(button, TWEEN, { BackgroundTransparency = 0 }):Play()
	end)
	return button
end

function Components.TextInput(placeholder, multiline)
	local input = Instance.new("TextBox")
	input.Name = "TextInput"
	input.BackgroundColor3 = Theme.Colors.Background
	input.BorderSizePixel = 0
	input.ClearTextOnFocus = false
	input.FontFace = Theme.Font
	input.PlaceholderColor3 = Theme.Colors.TextSecondary
	input.PlaceholderText = placeholder or "Eingabe"
	input.Text = ""
	input.TextColor3 = Theme.Colors.Text
	input.TextSize = Theme.TextSize.Body
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.MultiLine = multiline == true
	input.Size = UDim2.new(1, 0, 0, if multiline then 72 else 36)
	Theme.corner(Theme.Radius.Small).Parent = input
	Theme.stroke().Parent = input
	Theme.padding(10).Parent = input
	return input
end

function Components.SearchField(placeholder)
	local input = Components.TextInput(placeholder or "Suchen …")
	input.Name = "SearchField"
	return input
end

local SEVERITY_COLORS = {
	information = Theme.Colors.Accent,
	low = Theme.Colors.Success,
	medium = Theme.Colors.Warning,
	high = Theme.Colors.Error,
	critical = Theme.Colors.Error,
	info = Theme.Colors.Accent,
	success = Theme.Colors.Success,
	warning = Theme.Colors.Warning,
	error = Theme.Colors.Error,
}

function Components.Badge(text, severity)
	local key = string.lower(tostring(severity or "info"))
	local color = SEVERITY_COLORS[key] or Theme.Colors.TextSecondary
	local badge = Components.Label(text, Theme.TextSize.Small, color, true)
	badge.Name = "Badge"
	badge.BackgroundColor3 = color
	badge.BackgroundTransparency = 0.86
	badge.Size = UDim2.fromOffset(80, 24)
	badge.TextXAlignment = Enum.TextXAlignment.Center
	Theme.corner(12).Parent = badge
	return badge
end

function Components.Card(title)
	local card = Components.Frame("Card", UDim2.new(1, 0, 0, 120), Theme.Colors.Surface)
	addCornerStroke(card, Theme.Radius.Medium)
	if title then
		local heading = Components.Label(title, Theme.TextSize.Subheading, Theme.Colors.Text, true)
		heading.Position = UDim2.fromOffset(16, 12)
		heading.Size = UDim2.new(1, -32, 0, 24)
		heading.Parent = card
	end
	return card
end

function Components.StatTile(title, value, color)
	local card = Components.Card()
	card.Name = "StatTile"
	local titleLabel = Components.Label(title, Theme.TextSize.Small, Theme.Colors.TextSecondary)
	titleLabel.Position = UDim2.fromOffset(14, 12); titleLabel.Size = UDim2.new(1, -28, 0, 18); titleLabel.Parent = card
	local valueLabel = Components.Label(tostring(value), Theme.TextSize.Title, color or Theme.Colors.Text, true)
	valueLabel.Name = "Value"; valueLabel.Position = UDim2.fromOffset(14, 40); valueLabel.Size = UDim2.new(1, -28, 0, 36); valueLabel.Parent = card
	return card, valueLabel
end

function Components.EmptyState(message)
	local label = Components.Label(message or "Keine Daten vorhanden.", Theme.TextSize.Body, Theme.Colors.TextSecondary)
	label.Name = "EmptyState"; label.TextXAlignment = Enum.TextXAlignment.Center; label.Size = UDim2.new(1, 0, 1, 0)
	return label
end

function Components.ErrorState(message, retry)
	local frame = Components.Frame("ErrorState", UDim2.new(1, 0, 1, 0), Theme.Colors.Surface)
	local label = Components.Label(message or "Daten konnten nicht geladen werden.", Theme.TextSize.Body, Theme.Colors.Error)
	label.TextXAlignment = Enum.TextXAlignment.Center; label.Size = UDim2.new(1, -32, 0, 32); label.Position = UDim2.new(0, 16, 0.4, 0); label.Parent = frame
	if retry then local button = Components.Button("Erneut versuchen", "secondary"); button.Position = UDim2.new(0.5, -54, 0.5, 8); button.Parent = frame; button.Activated:Connect(retry) end
	return frame
end

function Components.Spinner(text)
	local label = Components.Label(text or "Wird geladen …", Theme.TextSize.Body, Theme.Colors.TextSecondary)
	label.Name = "Loading"; label.TextXAlignment = Enum.TextXAlignment.Center; label.Size = UDim2.new(1, 0, 1, 0)
	return label
end

function Components.Skeleton(lines)
	local count = math.clamp(math.floor(lines or 4), 1, 12)
	local frame = Components.Frame("Skeleton", UDim2.new(1, 0, 1, 0), Theme.Colors.Surface)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 16)
	padding.PaddingLeft = UDim.new(0, 16)
	padding.PaddingRight = UDim.new(0, 16)
	padding.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 12)
	layout.Parent = frame
	for index = 1, count do
		local width = 0.92 - (index % 3) * 0.14
		local bar = Components.Frame("Bar", UDim2.new(width, 0, 0, 16), Theme.Colors.SurfaceRaised)
		Theme.corner(Theme.Radius.Small).Parent = bar
		bar.Parent = frame
		TweenService:Create(bar, TweenInfo.new(0.35 + index * 0.05, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 0.35 }):Play()
	end
	return frame
end

function Components.Toggle(text, initial, changed)
	local row = Components.Frame("Toggle", UDim2.new(1, 0, 0, 36), Theme.Colors.Surface)
	local label = Components.Label(text, Theme.TextSize.Body); label.Position = UDim2.fromOffset(0, 0); label.Size = UDim2.new(1, -54, 1, 0); label.Parent = row
	local button = Components.Button(initial and "AN" or "AUS", "secondary"); button.Size = UDim2.fromOffset(48, 28); button.Position = UDim2.new(1, -48, 0.5, -14); button.Parent = row
	local value = initial == true
	row:SetAttribute("Value", value)
	local function setValue(nextValue: boolean, silent: boolean?)
		value = nextValue == true
		row:SetAttribute("Value", value)
		button.Text = value and "AN" or "AUS"
		button.BackgroundColor3 = value and Theme.Colors.Accent or Theme.Colors.SurfaceRaised
		if not silent and changed then
			changed(value)
		end
	end
	setValue(value, true)
	button.Activated:Connect(function()
		setValue(not value)
	end)
	return row, setValue
end

-- Options: {"A","B"} oder {{label="A", value=1}, ...}. changed erhält den Wert.
function Components.Select(options, selected, changed)
	local button = Components.Button(selected or "Auswählen", "secondary")
	button.Name = "Select"
	local menu: Frame? = nil

	local function labelOf(option)
		return type(option) == "table" and tostring(option.label or option.value or "") or tostring(option)
	end
	local function valueOf(option)
		return type(option) == "table" and option.value or option
	end

	local function close()
		if menu then
			menu:Destroy()
			menu = nil
		end
	end

	local function open()
		close()
		local list = type(options) == "table" and options or {}
		if #list == 0 then
			return
		end
		menu = Components.Frame("SelectMenu", UDim2.fromOffset(button.Size.X.Offset, math.min(#list, 8) * 32 + 8), Theme.Colors.SurfaceRaised)
		menu.Position = UDim2.new(button.Position.X.Scale, button.Position.X.Offset, button.Position.Y.Scale, button.Position.Y.Offset + button.Size.Y.Offset + 4)
		menu.ZIndex = 30
		addCornerStroke(menu, Theme.Radius.Small)
		menu.Parent = button.Parent
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 2)
		layout.Parent = menu
		local padding = Instance.new("UIPadding")
		padding.PaddingTop = UDim.new(0, 4)
		padding.PaddingBottom = UDim.new(0, 4)
		padding.PaddingLeft = UDim.new(0, 4)
		padding.PaddingRight = UDim.new(0, 4)
		padding.Parent = menu
		for _, option in ipairs(list) do
			local entry = Components.Button(labelOf(option), "ghost")
			entry.Size = UDim2.new(1, 0, 0, 28)
			entry.ZIndex = 31
			entry.Parent = menu
			entry.Activated:Connect(function()
				button.Text = labelOf(option)
				close()
				if changed then
					changed(valueOf(option))
				end
			end)
		end
	end

	button.Activated:Connect(function()
		if menu then
			close()
		else
			open()
		end
	end)
	button.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			close()
		end
	end)

	local function setOptions(nextOptions, nextSelected)
		options = nextOptions
		button.Text = nextSelected or (type(nextOptions) == "table" and nextOptions[1] and labelOf(nextOptions[1]) or "Auswählen")
		close()
	end
	return button, setOptions
end

function Components.Tabs(names, changed)
	local bar = Components.Frame("Tabs", UDim2.new(1, 0, 0, 38), Theme.Colors.Surface)
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 6)
	layout.Parent = bar
	local buttons = {}

	local function select(name, silent: boolean?)
		for key, entry in pairs(buttons) do
			local active = key == name
			entry.BackgroundColor3 = active and Theme.Colors.Accent or Theme.Colors.Surface
			entry.TextColor3 = active and Theme.Colors.Text or Theme.Colors.TextSecondary
		end
		if not silent and changed then
			changed(name)
		end
	end

	for index, name in names do
		local button = Components.Button(name, if index == 1 then "primary" else "ghost")
		button.Size = UDim2.fromOffset(math.max(72, #tostring(name) * 9 + 24), 32)
		button.Parent = bar
		buttons[name] = button
		button.Activated:Connect(function()
			select(name)
		end)
	end
	if names[1] then
		select(names[1], true)
	end
	return bar, select
end

local function cellText(column, item)
	local value = item[column.key]
	if type(column.format) == "function" then
		return tostring(column.format(value, item))
	end
	if value == nil then
		return "—"
	end
	if type(value) == "boolean" then
		return value and "Ja" or "Nein"
	end
	if type(value) == "table" then
		return "—"
	end
	return tostring(value)
end

-- columns: {{key="Name", title="Name", width=2, format=fn}, ...}
-- options: {filter=true, pageSize=100, rowHeight=34, emptyText="…"}
-- Rückgabe: root, render(source), controller
function Components.Table(columns, rows, onSelect, options)
	local opts = type(options) == "table" and options or {}
	local columnList = type(columns) == "table" and columns or {}
	local pageSize = math.clamp(math.floor(opts.pageSize or 100), 10, 500)
	local rowHeight = math.clamp(math.floor(opts.rowHeight or 34), 24, 80)
	local state = {
		source = type(rows) == "table" and rows or {},
		filtered = {},
		visible = {},
		page = 1,
		sortKey = nil,
		descending = false,
		query = "",
	}

	local root = Components.Frame("Table", UDim2.new(1, 0, 1, 0), Theme.Colors.Surface)
	addCornerStroke(root, Theme.Radius.Small)

	local topOffset = 0
	local filterInput: TextBox? = nil
	if opts.filter then
		filterInput = Components.SearchField("In dieser Tabelle suchen …")
		filterInput.Position = UDim2.fromOffset(0, 0)
		filterInput.Size = UDim2.new(1, 0, 0, 36)
		filterInput.Parent = root
		topOffset = 44
	end

	local header = Components.Frame("Header", UDim2.new(1, 0, 0, 32), Theme.Colors.SurfaceRaised)
	header.Position = UDim2.fromOffset(0, topOffset)
	header.Parent = root

	local body = Components.Frame("Body", UDim2.new(1, 0, 1, -(topOffset + 32)), Color3.new())
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromOffset(0, topOffset + 32)
	body.Parent = root

	local list = Instance.new("ScrollingFrame")
	list.Name = "Rows"
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Size = UDim2.new(1, 0, 1, -30)
	list.CanvasSize = UDim2.fromOffset(0, 0)
	list.ScrollBarThickness = 5
	list.Parent = body

	local pager = Components.Frame("Pager", UDim2.new(1, 0, 0, 28), Color3.new())
	pager.BackgroundTransparency = 1
	pager.Position = UDim2.new(0, 0, 1, -28)
	pager.Parent = body
	local previous = Components.Button("Zurück", "ghost")
	previous.Size = UDim2.fromOffset(80, 26)
	previous.Position = UDim2.fromOffset(0, 0)
	previous.Parent = pager
	local pageLabel = Components.Label("Seite 1/1", Theme.TextSize.Small, Theme.Colors.TextSecondary)
	pageLabel.AnchorPoint = Vector2.new(0.5, 0)
	pageLabel.Position = UDim2.new(0.5, 0, 0, 0)
	pageLabel.Size = UDim2.new(0.4, 0, 1, 0)
	pageLabel.TextXAlignment = Enum.TextXAlignment.Center
	pageLabel.Parent = pager
	local nextButton = Components.Button("Weiter", "ghost")
	nextButton.Size = UDim2.fromOffset(80, 26)
	nextButton.Position = UDim2.new(1, -80, 0, 0)
	nextButton.Parent = pager

	local render: (table?) -> ()

	local totalWeight = 0
	for _, column in ipairs(columnList) do
		totalWeight += math.max(0.1, tonumber(column.width) or 1)
	end
	if totalWeight <= 0 then
		totalWeight = 1
	end
	local weightOffset = 0
	for _, column in ipairs(columnList) do
		local weight = math.max(0.1, tonumber(column.width) or 1)
		local widthScale = weight / totalWeight
		local button = Components.Button(tostring(column.title or column.key or "—"), "ghost")
		button.TextSize = Theme.TextSize.Small
		button.Size = UDim2.new(widthScale, -4, 1, -4)
		button.Position = UDim2.new(weightOffset, 2, 0, 2)
		button.Parent = header
		weightOffset += widthScale
		button.Activated:Connect(function()
			if state.sortKey == column.key then
				state.descending = not state.descending
			else
				state.sortKey = column.key
				state.descending = false
			end
			render(state.source)
		end)
	end

	local rowPool = {}
	local emptyLabel = Components.EmptyState(opts.emptyText or "Keine Einträge vorhanden.")
	emptyLabel.Visible = false
	emptyLabel.Parent = list

	local function draw()
		local visible = state.visible
		for index, item in ipairs(visible) do
			local row = rowPool[index]
			if not row then
				local myIndex = index
				row = {
					button = Instance.new("TextButton"),
					cells = {},
				}
				row.button.AutoButtonColor = false
				row.button.BackgroundColor3 = Theme.Colors.Surface
				row.button.BorderSizePixel = 0
				row.button.Text = ""
				row.button.ZIndex = 2
				row.button.Size = UDim2.new(1, 0, 0, rowHeight)
				row.button.Parent = list
				if onSelect then
					row.button.Activated:Connect(function()
						local target = state.visible[myIndex]
						if target then
							onSelect(target)
						end
					end)
				end
				local innerOffset = 0
				for columnIndex, column in ipairs(columnList) do
					local weight = math.max(0.1, tonumber(column.width) or 1)
					local widthScale = weight / totalWeight
					local cell = Components.Label("", Theme.TextSize.Small, Theme.Colors.Text)
					cell.Position = UDim2.new(innerOffset, 8, 0, 0)
					cell.Size = UDim2.new(widthScale, -16, 1, 0)
					cell.TextTruncate = Enum.TextTruncate.AtEnd
					cell.ZIndex = 3
					cell.Parent = row.button
					row.cells[columnIndex] = cell
					innerOffset += widthScale
				end
				rowPool[index] = row
			end
			row.button.Visible = true
			row.button.Position = UDim2.fromOffset(0, (index - 1) * rowHeight)
			for columnIndex, column in ipairs(columnList) do
				row.cells[columnIndex].Text = cellText(column, item)
			end
		end
		for index = #visible + 1, #rowPool do
			rowPool[index].button.Visible = false
		end
		emptyLabel.Visible = #visible == 0
		list.CanvasSize = UDim2.fromOffset(0, math.max(1, #visible * rowHeight))
		local maxPage = math.max(1, math.ceil(#state.filtered / pageSize))
		pageLabel.Text = ("Seite %d/%d"):format(state.page, maxPage)
		previous.Active = state.page > 1
		nextButton.Active = state.page < maxPage
		pager.Visible = maxPage > 1
	end

	render = function(source: table?)
		state.source = type(source) == "table" and source or {}
		state.filtered = {}
		local query = string.lower(state.query)
		for _, item in ipairs(state.source) do
			if type(item) == "table" then
				local matches = query == ""
				if not matches then
					for _, column in ipairs(columnList) do
						if string.find(string.lower(cellText(column, item)), query, 1, true) then
							matches = true
							break
						end
					end
				end
				if matches then
					table.insert(state.filtered, item)
				end
			end
		end
		if state.sortKey then
			local key = state.sortKey
			local descending = state.descending
			table.sort(state.filtered, function(left, right)
				local leftValue, rightValue = left[key], right[key]
				local less: boolean
				if type(leftValue) == "number" and type(rightValue) == "number" then
					less = leftValue < rightValue
				else
					less = string.lower(tostring(leftValue or "")) < string.lower(tostring(rightValue or ""))
				end
				if descending then
					return leftValue ~= rightValue and not less
				end
				return less
			end)
		end
		local maxPage = math.max(1, math.ceil(#state.filtered / pageSize))
		state.page = math.clamp(state.page, 1, maxPage)
		state.visible = {}
		local first = (state.page - 1) * pageSize + 1
		local last = math.min(#state.filtered, first + pageSize - 1)
		for index = first, last do
			table.insert(state.visible, state.filtered[index])
		end
		draw()
	end

	previous.Activated:Connect(function()
		if state.page > 1 then
			state.page -= 1
			render(state.source)
		end
	end)
	nextButton.Activated:Connect(function()
		if state.page < math.max(1, math.ceil(#state.filtered / pageSize)) then
			state.page += 1
			render(state.source)
		end
	end)
	if filterInput then
		filterInput:GetPropertyChangedSignal("Text"):Connect(function()
			state.query = filterInput.Text
			state.page = 1
			render(state.source)
		end)
	end

	render(rows)

	local controller = {
		SetFilter = function(query: string)
			state.query = tostring(query or "")
			state.page = 1
			render(state.source)
		end,
		SetRows = render,
		GetState = function()
			return {
				filtered = #state.filtered,
				total = #state.source,
				page = state.page,
				sortKey = state.sortKey,
				descending = state.descending,
			}
		end,
	}
	return root, render, controller
end

-- onConfirm(text) erhält den eingegebenen Grund. options:
-- {reasonRequired=false, confirmText="Bestätigen", danger=true, onCancel=fn}
function Components.Dialog(parent, title, prompt, onConfirm, options)
	local opts = type(options) == "table" and options or {}
	local overlay = Components.Frame("Dialog", UDim2.new(1, 0, 1, 0), Color3.new())
	overlay.BackgroundTransparency = 0.35
	overlay.ZIndex = 20
	overlay.Parent = parent

	local box = Components.Card(title)
	box.AnchorPoint = Vector2.new(0.5, 0.5)
	box.Position = UDim2.fromScale(0.5, 0.5)
	box.Size = UDim2.fromOffset(420, 220)
	box.ZIndex = 21
	box.Parent = overlay

	local input = Components.TextInput(prompt or "Grund eingeben …", true)
	input.Position = UDim2.fromOffset(16, 52)
	input.Size = UDim2.new(1, -32, 0, 82)
	input.ZIndex = 22
	input.Parent = box

	local hint = Components.Label("", Theme.TextSize.Small, Theme.Colors.Error)
	hint.Position = UDim2.fromOffset(16, 140)
	hint.Size = UDim2.new(1, -32, 0, 18)
	hint.ZIndex = 22
	hint.Parent = box

	local keyboardConnection: RBXScriptConnection? = nil
	local function close()
		if keyboardConnection then
			keyboardConnection:Disconnect()
			keyboardConnection = nil
		end
		if overlay.Parent then
			overlay:Destroy()
		end
	end

	local cancel = Components.Button("Abbrechen", "ghost")
	cancel.Position = UDim2.new(1, -228, 1, -48)
	cancel.ZIndex = 22
	cancel.Parent = box
	cancel.Activated:Connect(function()
		if type(opts.onCancel) == "function" then
			opts.onCancel()
		end
		close()
	end)

	local confirm = Components.Button(opts.confirmText or "Bestätigen", opts.danger == false and "primary" or "danger")
	confirm.Position = UDim2.new(1, -112, 1, -48)
	confirm.ZIndex = 22
	confirm.Parent = box
	confirm.Activated:Connect(function()
		if opts.reasonRequired ~= false and string.gsub(input.Text, "%s", "") == "" then
			hint.Text = "Bitte einen Grund eingeben."
			return
		end
		local text = input.Text
		close()
		if type(onConfirm) == "function" then
			onConfirm(text)
		end
	end)

	keyboardConnection = UserInputService.InputBegan:Connect(function(keyObject, processed)
		if processed or keyObject.KeyCode ~= Enum.KeyCode.Escape then
			return
		end
		if type(opts.onCancel) == "function" then
			opts.onCancel()
		end
		close()
	end)

	return overlay, close
end

return Components
]=])
add("ReplicatedStorage/Headcraft/Client/Interface/Theme", "ModuleScript", [=[
--!nonstrict
-- Zentrale, bewusst kleine Design-Sprache für die Headcraft-Oberfläche.
local Theme = {}

Theme.Colors = {
	Background = Color3.fromRGB(14, 16, 20),
	Surface = Color3.fromRGB(22, 25, 32),
	SurfaceRaised = Color3.fromRGB(29, 33, 41),
	Border = Color3.fromRGB(42, 47, 58),
	Text = Color3.fromRGB(230, 232, 236),
	TextSecondary = Color3.fromRGB(154, 161, 173),
	Accent = Color3.fromRGB(91, 140, 255),
	Success = Color3.fromRGB(63, 185, 80),
	Warning = Color3.fromRGB(210, 153, 34),
	Error = Color3.fromRGB(248, 81, 73),
}
Theme.Spacing = { XS = 4, S = 8, M = 12, L = 16, XL = 24 }
Theme.Radius = { Small = 6, Medium = 10 }
Theme.TextSize = { Small = 12, Body = 14, Subheading = 16, Heading = 20, Title = 24 }
Theme.Font = Font.fromEnum(Enum.Font.GothamMedium)
Theme.FontBold = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold, Enum.FontStyle.Normal)

function Theme.corner(radius)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius or Theme.Radius.Small)
	return corner
end

function Theme.stroke(color, transparency, thickness)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or Theme.Colors.Border
	stroke.Transparency = transparency == nil and 0 or transparency
	stroke.Thickness = thickness or 1
	return stroke
end

function Theme.padding(amount)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, amount)
	padding.PaddingBottom = UDim.new(0, amount)
	padding.PaddingLeft = UDim.new(0, amount)
	padding.PaddingRight = UDim.new(0, amount)
	return padding
end

return Theme
]=])
add("ReplicatedStorage/Headcraft/Client/Notifications", "ModuleScript", [=[
--!nonstrict
-- Benachrichtigungen liegen außerhalb der Admin-Oberfläche: Auch Nicht-Admins
-- sehen Toasts, Ankündigungen und den Freeze-Hinweis.
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Theme = require(ReplicatedStorage.Headcraft.Client.Interface.Theme)
local Components = require(ReplicatedStorage.Headcraft.Client.Interface.Components)
local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)
local Util = require(ReplicatedStorage.Headcraft.Shared.Utilities.Util)
local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)

local Notifications = {}
Notifications.__index = Notifications

local TWEEN = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local MAX_TOASTS = 5

local KIND_COLORS = {
	info = Theme.Colors.Accent,
	success = Theme.Colors.Success,
	warning = Theme.Colors.Warning,
	error = Theme.Colors.Error,
}

local function normalizeKind(kind: any): string
	if type(kind) ~= "string" then
		return "info"
	end
	local lowered = string.lower(kind)
	return KIND_COLORS[lowered] and lowered or "info"
end

function Notifications.new(client: any, parentGui: Instance?): any
	local playerGui = parentGui or (Players.LocalPlayer and Players.LocalPlayer:WaitForChild("PlayerGui"))
	local gui = Instance.new("ScreenGui")
	gui.Name = "HeadcraftNotifications"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 30
	gui.Parent = playerGui

	local self = setmetatable({
		_gui = gui,
		_client = client,
		_maid = Maid.new(),
		_toasts = {},
		_announcement = nil,
	}, Notifications)

	local stack = Components.Frame("ToastStack", UDim2.fromOffset(340, 1), Color3.new())
	stack.BackgroundTransparency = 1
	stack.AnchorPoint = Vector2.new(1, 1)
	stack.Position = UDim2.new(1, -24, 1, -24)
	stack.Size = UDim2.fromOffset(340, 380)
	stack.ZIndex = 1
	stack.Parent = gui
	self._stack = stack

	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Vertical
	list.HorizontalAlignment = Enum.HorizontalAlignment.Right
	list.VerticalAlignment = Enum.VerticalAlignment.Bottom
	list.Padding = UDim.new(0, 8)
	list.Parent = stack

	self._maid:Give(client:OnPush(Constants.Channels.Toast, function(payload)
		self:Toast(payload.kind, payload.title, payload.message)
	end))
	self._maid:Give(client:OnPush(Constants.Channels.Announcement, function(payload)
		self:Announcement(payload.message, payload.from)
	end))
	self._maid:Give(client:OnPush(Constants.Channels.Freeze, function(payload)
		self:Freeze(payload.frozen == true)
	end))
	self._maid:Give(gui)

	return self
end

function Notifications:Toast(kind: any, title: any, message: any)
	local category = normalizeKind(kind)
	local color = KIND_COLORS[category]
	local frame = Components.Frame("Toast", UDim2.fromOffset(340, 68), Theme.Colors.Surface)
	frame.BackgroundTransparency = 1
	frame.ZIndex = 2
	frame.Parent = self._stack

	local accent = Components.Frame("Accent", UDim2.new(0, 3, 1, 0), color)
	accent.ZIndex = 3
	accent.Parent = frame

	local heading = Components.Label(Util.truncate(tostring(title or "Hinweis"), 60), Theme.TextSize.Body, color, true)
	heading.Position = UDim2.fromOffset(14, 9)
	heading.Size = UDim2.new(1, -28, 0, 20)
	heading.ZIndex = 3
	heading.Parent = frame

	local body = Components.Label(Util.truncate(tostring(message or ""), 180), Theme.TextSize.Small, Theme.Colors.Text)
	body.Position = UDim2.fromOffset(14, 32)
	body.Size = UDim2.new(1, -28, 0, 28)
	body.TextWrapped = true
	body.ZIndex = 3
	body.Parent = frame

	table.insert(self._toasts, frame)
	while #self._toasts > MAX_TOASTS do
		local oldest = table.remove(self._toasts, 1)
		if oldest.Parent then
			oldest:Destroy()
		end
	end

	TweenService:Create(frame, TWEEN, { BackgroundTransparency = 0.04 }):Play()

	local dismissThread: thread? = task.delay(5, function()
		self:Dismiss(frame)
	end)
	local removal: RBXScriptConnection
	removal = frame.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			for index, entry in ipairs(self._toasts) do
				if entry == frame then
					table.remove(self._toasts, index)
					break
				end
			end
			if dismissThread then
				task.cancel(dismissThread)
			end
			removal:Disconnect()
		end
	end)
end

function Notifications:Dismiss(frame: Instance?)
	if not frame or not frame.Parent then
		return
	end
	local tween = TweenService:Create(frame, TWEEN, { BackgroundTransparency = 1 })
	tween:Play()
	tween.Completed:Once(function()
		if frame.Parent then
			frame:Destroy()
		end
	end)
end

function Notifications:Announcement(message: any, from: any)
	if self._announcement and self._announcement.Parent then
		self._announcement:Destroy()
	end
	local banner = Components.Frame("Announcement", UDim2.fromOffset(620, 66), Theme.Colors.SurfaceRaised)
	banner.AnchorPoint = Vector2.new(0.5, 0)
	banner.Position = UDim2.new(0.5, 0, 0, 20)
	banner.ZIndex = 2
	banner.Parent = self._gui
	self._announcement = banner

	local accent = Components.Frame("Accent", UDim2.new(1, 0, 0, 3), Theme.Colors.Accent)
	accent.ZIndex = 3
	accent.Parent = banner

	local sender = Components.Label("Ankündigung" .. (type(from) == "string" and from ~= "" and (" · " .. Util.truncate(from, 40)) or ""), Theme.TextSize.Small, Theme.Colors.Accent, true)
	sender.Position = UDim2.fromOffset(16, 9)
	sender.Size = UDim2.new(1, -112, 0, 18)
	sender.ZIndex = 3
	sender.Parent = banner

	local body = Components.Label(Util.truncate(tostring(message or ""), 220), Theme.TextSize.Body, Theme.Colors.Text)
	body.Position = UDim2.fromOffset(16, 30)
	body.Size = UDim2.new(1, -112, 0, 26)
	body.TextWrapped = true
	body.ZIndex = 3
	body.Parent = banner

	local closeButton = Components.Button("Schließen", "ghost")
	closeButton.Size = UDim2.fromOffset(84, 28)
	closeButton.Position = UDim2.new(1, -96, 0.5, -14)
	closeButton.ZIndex = 3
	closeButton.Parent = banner
	closeButton.Activated:Connect(function()
		banner:Destroy()
	end)

	task.delay(9, function()
		if banner.Parent then
			banner:Destroy()
		end
	end)
end

function Notifications:Freeze(frozen: boolean)
	if self._freezeNotice and self._freezeNotice.Parent then
		if not frozen then
			self._freezeNotice:Destroy()
			self._freezeNotice = nil
		end
		return
	end
	if not frozen then
		return
	end
	local notice = Components.Frame("FreezeNotice", UDim2.fromOffset(360, 42), Theme.Colors.Warning)
	notice.BackgroundTransparency = 0.12
	notice.AnchorPoint = Vector2.new(0.5, 0)
	notice.Position = UDim2.new(0.5, 0, 0, 96)
	notice.ZIndex = 2
	notice.Parent = self._gui
	self._freezeNotice = notice

	local label = Components.Label("Bewegung gesperrt — ein Admin-Team-Mitglied hat dich eingefroren.", Theme.TextSize.Small, Theme.Colors.Text, true)
	label.Position = UDim2.fromOffset(12, 6)
	label.Size = UDim2.new(1, -24, 1, -12)
	label.TextWrapped = true
	label.ZIndex = 3
	label.Parent = notice
end

function Notifications:Destroy()
	self._maid:Clean()
	table.clear(self._toasts)
	self._announcement = nil
	self._freezeNotice = nil
end

return Notifications
]=])
add("ReplicatedStorage/Headcraft/Shared/Configuration", "ModuleScript", [=[
--!strict
return {
	Admin = { Prefix = ";" },
	-- ToggleKey öffnet das Admin-Panel, ConsoleKey die Befehlskonsole (Enum.KeyCode-Namen).
	Interface = { Enabled = true, Theme = "Dark", ToggleKey = "F2", ConsoleKey = "F3" },
}
]=])
add("ReplicatedStorage/Headcraft/Shared/Constants", "ModuleScript", [=[
--!strict
local Constants = {}
Constants.Version = "1.0.0"
Constants.Events = {
	PlayerJoined = "PlayerJoined", PlayerLeft = "PlayerLeft", Detection = "Detection", ModerationAction = "ModerationAction",
	CommandExecuted = "CommandExecuted", RankChanged = "RankChanged", SecurityAlert = "SecurityAlert", ServerEvent = "ServerEvent", ConfigChanged = "ConfigChanged",
}
Constants.Permissions = {
	PlayerKick = "Player.Kick", PlayerBan = "Player.Ban", PlayerTeleport = "Player.Teleport", PlayerManage = "Player.Manage",
	ModerationWarn = "Moderation.Warn", ModerationMute = "Moderation.Mute", ModerationViewHistory = "Moderation.ViewHistory",
	AntiCheatViewDetections = "AntiCheat.ViewDetections", AntiCheatManage = "AntiCheat.Manage", AdminManageRanks = "Admin.ManageRanks",
	AdminManagePermissions = "Admin.ManagePermissions", AdminPanel = "Admin.Panel", ServerManage = "Server.Manage", ServerAnnounce = "Server.Announce",
	ServerShutdown = "Server.Shutdown", LogsView = "Logs.View", LogsManage = "Logs.Manage", PlayerWildcard = "Player.*", All = "*",
}
Constants.Severity = { Information = 0, Low = 1, Medium = 2, High = 3, Critical = 4 }
Constants.Channels = { Toast = "Toast", Detection = "Detection", Activity = "Activity", PermissionsChanged = "PermissionsChanged", Announcement = "Announcement", Spectate = "Spectate", Freeze = "Freeze", Mute = "Mute" }
Constants.RemoteNames = { Command = "Command", Request = "Request", Push = "Push", ClientReport = "ClientReport", Autocomplete = "Autocomplete" }
Constants.DefaultRoles = {
	Player = { Name = "Player", Priority = 0, Permissions = {}, Color = "#9CA3AF" },
	TrialModerator = { Name = "TrialModerator", Priority = 40, Inherits = { "Player" }, Permissions = { "Moderation.Warn", "Moderation.Mute", "Moderation.ViewHistory" }, Color = "#60A5FA" },
	Moderator = { Name = "Moderator", Priority = 50, Inherits = { "TrialModerator" }, Permissions = { "Player.Kick", "Player.Teleport", "AntiCheat.ViewDetections", "Admin.Panel" }, Color = "#34D399" },
	Developer = { Name = "Developer", Priority = 60, Inherits = { "Player" }, Permissions = { "Admin.Panel", "Logs.View", "AntiCheat.ViewDetections", "Server.Announce" }, Color = "#A78BFA" },
	Admin = { Name = "Admin", Priority = 70, Inherits = { "Moderator" }, Permissions = { "Player.Ban", "Player.Manage", "AntiCheat.Manage", "Server.Manage", "Server.Announce", "Logs.View" }, Color = "#FBBF24" },
	HeadAdmin = { Name = "HeadAdmin", Priority = 80, Inherits = { "Admin" }, Permissions = { "Admin.ManageRanks", "Admin.ManagePermissions", "Logs.Manage" }, Color = "#FB923C" },
	CoOwner = { Name = "CoOwner", Priority = 90, Inherits = { "HeadAdmin" }, Permissions = { "Server.Shutdown" }, Color = "#F87171" },
	Owner = { Name = "Owner", Priority = 100, Inherits = { "CoOwner" }, Permissions = { "*" }, Color = "#FDE047" },
}
return Constants
]=])
add("ReplicatedStorage/Headcraft/Shared/Types", "ModuleScript", [=[
--!strict
export type Severity = "Information" | "Low" | "Medium" | "High" | "Critical"
export type Detection = { Id: string, UserId: number, Category: string, Severity: Severity, Confidence: number, RiskScore: number, Timestamp: number, Metadata: {[string]: any} }
export type ModerationRecord = { Id: string, Type: "Ban" | "TempBan" | "Unban" | "Warn" | "Kick" | "Mute" | "Unmute", UserId: number, ModeratorId: number, Reason: string, Timestamp: number, ExpiresAt: number?, Source: "Command" | "AntiCheat" | "Backend" | "UI" }
export type CommandResult = { success: boolean, message: string, data: any? }
export type Suggestion = { text: string, display: string, description: string? }
export type ActivityItem = { Id: string, Kind: string, Message: string, Timestamp: number, UserId: number? }
return {}
]=])
return "ok"
