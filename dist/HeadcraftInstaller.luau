--!nonstrict
-- Headcraft Roblox Connection – Studio Installer (generiert von tools/build_installer.py, nicht von Hand ändern)
local VERSION = "1.0.0"
local FILE_COUNT = 73
local PRESERVE = { "ReplicatedStorage/Headcraft/Shared/Configuration", "ServerScriptService/Headcraft/Configuration", "ServerScriptService/Headcraft/Configuration/Ranks" }
local ServerStorage = game:GetService("ServerStorage")

-- Staging: Quellen werden zuerst in ServerStorage.HeadcraftStaging gesammelt (StringValues), damit die
-- Installation auch in mehreren Teilen übertragen werden kann.
local staging = ServerStorage:FindFirstChild("HeadcraftStaging")
if not staging then
	staging = Instance.new("Folder")
	staging.Name = "HeadcraftStaging"
	staging:SetAttribute("Version", VERSION)
	staging.Parent = ServerStorage
elseif staging:GetAttribute("Version") ~= VERSION then
	staging:ClearAllChildren()
	staging:SetAttribute("Version", VERSION)
end
local function add(path, className, hash, source)
	local existing = staging:FindFirstChild(path)
	if existing then existing:Destroy() end
	local v = Instance.new("StringValue")
	v.Name = path
	v.Value = source
	v:SetAttribute("ClassName", className)
	v:SetAttribute("Hash", hash)
	v.Parent = staging
end
add("ReplicatedStorage/Headcraft/Client/AdminUI", "ModuleScript", 1691118424, [=[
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
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/AntiCheat", "ModuleScript", 3927114730, [=[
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
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Commands", "ModuleScript", 3478593694, [=[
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
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Logs", "ModuleScript", 385941716, [=[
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
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Moderation", "ModuleScript", 365561299, [=[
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
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Overview", "ModuleScript", 1207421506, [=[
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
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Permissions", "ModuleScript", 1916757192, [=[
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
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Players", "ModuleScript", 2792414687, [=[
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
add("ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Settings", "ModuleScript", 1731302323, [=[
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
add("ReplicatedStorage/Headcraft/Client/ChatControl", "ModuleScript", 2436490508, [=[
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
add("ReplicatedStorage/Headcraft/Client/CommandClient", "ModuleScript", 2737936919, [=[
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
add("ReplicatedStorage/Headcraft/Client/Console", "ModuleScript", 2901868238, [=[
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
add("ReplicatedStorage/Headcraft/Client/Interface/Components", "ModuleScript", 1281559526, [=[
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
add("ReplicatedStorage/Headcraft/Client/Interface/Theme", "ModuleScript", 632950349, [=[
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
add("ReplicatedStorage/Headcraft/Client/Notifications", "ModuleScript", 4181163695, [=[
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
add("ReplicatedStorage/Headcraft/Shared/Configuration", "ModuleScript", 3696274987, [=[
--!strict
return {
	Admin = { Prefix = ";" },
	-- ToggleKey öffnet das Admin-Panel, ConsoleKey die Befehlskonsole (Enum.KeyCode-Namen).
	Interface = { Enabled = true, Theme = "Dark", ToggleKey = "F2", ConsoleKey = "F3" },
}
]=])
add("ReplicatedStorage/Headcraft/Shared/Constants", "ModuleScript", 4121857443, [=[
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
add("ReplicatedStorage/Headcraft/Shared/Types", "ModuleScript", 534799788, [=[
--!strict
export type Severity = "Information" | "Low" | "Medium" | "High" | "Critical"
export type Detection = { Id: string, UserId: number, Category: string, Severity: Severity, Confidence: number, RiskScore: number, Timestamp: number, Metadata: {[string]: any} }
export type ModerationRecord = { Id: string, Type: "Ban" | "TempBan" | "Unban" | "Warn" | "Kick" | "Mute" | "Unmute", UserId: number, ModeratorId: number, Reason: string, Timestamp: number, ExpiresAt: number?, Source: "Command" | "AntiCheat" | "Backend" | "UI" }
export type CommandResult = { success: boolean, message: string, data: any? }
export type Suggestion = { text: string, display: string, description: string? }
export type ActivityItem = { Id: string, Kind: string, Message: string, Timestamp: number, UserId: number? }
return {}
]=])
add("ReplicatedStorage/Headcraft/Shared/Utilities/Log", "ModuleScript", 3915724322, [=[
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Headcraft.Shared.Utilities.Signal)
local Ring = require(ReplicatedStorage.Headcraft.Shared.Utilities.Ring)
local Log = {}; Log.__index = Log
function Log.new(maxEntries: number)
	return setmetatable({ _max = maxEntries, _all = Ring.new(maxEntries), _categories = {} :: {[string]: any}, Written = Signal.new() }, Log)
end
function Log:Write(category: string, level: string, tag: string, message: string, data: any?)
	category = ({Admin=true,Security=true,System=true} :: {[string]: boolean})[category] and category or "System"
	local entry = { timestamp = os.time(), category = category, level = level, tag = tag, message = message, data = data }
	self._all:Push(entry); if not self._categories[category] then self._categories[category] = Ring.new(self._max) end; self._categories[category]:Push(entry); self.Written:Fire(entry)
end
function Log:Info(tag: string, message: string, data: any?) self:Write("System", "Info", tag, message, data) end
function Log:Warn(tag: string, message: string, data: any?) self:Write("System", "Warn", tag, message, data) end
function Log:Error(tag: string, message: string, data: any?) self:Write("System", "Error", tag, message, data) end
function Log:Debug(tag: string, message: string, data: any?) self:Write("System", "Debug", tag, message, data) end
function Log:Get(category: string?, limit: number?) local source = category and self._categories[category] or self._all; if not source then return {} end; local values = source:ToArray(true); while limit and #values > limit do table.remove(values) end; return values end
function Log:Clear(category: string?) if category then self._categories[category] = Ring.new(self._max) else self._all:Clear(); table.clear(self._categories) end end
return Log
]=])
add("ReplicatedStorage/Headcraft/Shared/Utilities/Maid", "ModuleScript", 2877810062, [=[
--!strict
local Maid = {}; Maid.__index = Maid
function Maid.new() return setmetatable({ _tasks = {} :: {any} }, Maid) end
function Maid:Give(task: any)
	table.insert(self._tasks, task); return task
end
function Maid:Clean()
	for _, item in ipairs(self._tasks) do
		if typeof(item) == "RBXScriptConnection" then item:Disconnect()
		elseif typeof(item) == "Instance" then item:Destroy()
		elseif type(item) == "function" then item()
		elseif type(item) == "table" and type(item.Destroy) == "function" then item:Destroy()
		elseif type(item) == "table" and type(item.Disconnect) == "function" then item:Disconnect() end
	end
	table.clear(self._tasks)
end
return Maid
]=])
add("ReplicatedStorage/Headcraft/Shared/Utilities/RateLimiter", "ModuleScript", 3095068898, [=[
--!strict
local RateLimiter = {}; RateLimiter.__index = RateLimiter
function RateLimiter.new(limit: number, windowSeconds: number)
	assert(limit > 0 and windowSeconds > 0, "Ungültiges Rate-Limit")
	return setmetatable({ _limit = limit, _window = windowSeconds, _entries = {} :: {[any]: {number}} }, RateLimiter)
end
function RateLimiter:Check(key: any): boolean
	local now = os.clock(); local entries = self._entries[key] or {}; self._entries[key] = entries
	local first = 1; while entries[first] and now - entries[first] >= self._window do first += 1 end
	if first > 1 then for i = 1, first - 1 do table.remove(entries, 1) end end
	if #entries >= self._limit then return false end
	table.insert(entries, now)
	if math.random() < 0.02 then for candidate, values in pairs(self._entries) do if #values == 0 or now - values[#values] > self._window then self._entries[candidate] = nil end end end
	return true
end
function RateLimiter:Reset(key: any) self._entries[key] = nil end
return RateLimiter
]=])
add("ReplicatedStorage/Headcraft/Shared/Utilities/Ring", "ModuleScript", 279331410, [=[
--!strict
local Ring = {}; Ring.__index = Ring
function Ring.new(capacity: number) assert(capacity > 0, "Kapazität muss positiv sein"); return setmetatable({ _capacity = capacity, _values = {} :: {any}, _next = 1, _count = 0 }, Ring) end
function Ring:Push(value: any) self._values[self._next] = value; self._next = self._next % self._capacity + 1; self._count = math.min(self._count + 1, self._capacity) end
function Ring:ToArray(newestFirst: boolean?)
	local out = {}; for i = 1, self._count do local index = (self._next - 1 - i) % self._capacity + 1; table.insert(out, self._values[index]) end
	if newestFirst == false then local n = #out; for i = 1, math.floor(n / 2) do out[i], out[n - i + 1] = out[n - i + 1], out[i] end end
	return out
end
function Ring:Clear() table.clear(self._values); self._next = 1; self._count = 0 end
function Ring:Size() return self._count end
return Ring
]=])
add("ReplicatedStorage/Headcraft/Shared/Utilities/Signal", "ModuleScript", 1415956094, [=[
--!strict
local Signal = {}; Signal.__index = Signal
function Signal.new()
	return setmetatable({ _listeners = {} :: {[any]: (...any) -> ()}, _destroyed = false }, Signal)
end
function Signal:Connect(fn: (...any) -> ())
	assert(type(fn) == "function", "Signal:Connect erwartet eine Funktion")
	local token = {}; self._listeners[token] = fn
	local connection = {}; function connection:Disconnect() self._signal._listeners[self._token] = nil end
	connection._signal = self; connection._token = token
	return connection
end
function Signal:Once(fn: (...any) -> ())
	local connection: any; connection = self:Connect(function(...) connection:Disconnect(); fn(...) end); return connection
end
function Signal:Fire(...: any)
	for _, fn in pairs(self._listeners) do task.spawn(fn, ...) end
end
function Signal:Wait()
	local thread = coroutine.running()
	self:Once(function(...) task.spawn(thread, ...) end)
	return coroutine.yield()
end
function Signal:DisconnectAll() table.clear(self._listeners); self._destroyed = true end
return Signal
]=])
add("ReplicatedStorage/Headcraft/Shared/Utilities/Util", "ModuleScript", 1823069098, [=[
--!strict
local Util = {}
function Util.deepCopy(value: any): any
	if type(value) ~= "table" then return value end
	local copy = {}; for k, v in pairs(value) do copy[Util.deepCopy(k)] = Util.deepCopy(v) end; return copy
end
function Util.deepMerge(base: table, override: table): table
	local result = Util.deepCopy(base); for key, value in pairs(override) do if type(value) == "table" and type(result[key]) == "table" then result[key] = Util.deepMerge(result[key], value) else result[key] = Util.deepCopy(value) end end; return result
end
function Util.truncate(value: string, n: number) if #value <= n then return value end; return string.sub(value, 1, math.max(0, n - 1)) .. "…" end
function Util.formatDuration(seconds: number): string
	seconds = math.max(0, math.floor(seconds)); local units = {{"w",604800},{"d",86400},{"h",3600},{"m",60},{"s",1}}; local chunks = {}
	for _, unit in ipairs(units) do local amount = math.floor(seconds / unit[2]); if amount > 0 then table.insert(chunks, tostring(amount)..unit[1]); seconds %= unit[2]; if #chunks == 2 then break end end end
	return #chunks > 0 and table.concat(chunks, " ") or "0s"
end
-- Liefert (Sekunden, gültig). "perm"/"permanent" → (nil, true); ungültige Eingabe → (nil, false).
-- Unterstützt Kombinationen wie "1d12h" und reine Sekundenangaben ("90").
function Util.parseDuration(text: string): (number?, boolean)
	if type(text) ~= "string" then return nil, false end
	text = string.lower(text)
	if text == "perm" or text == "permanent" then return nil, true end
	if string.match(text, "^%d+$") then return tonumber(text), true end
	local units = { s = 1, m = 60, h = 3600, d = 86400, w = 604800 } :: {[string]: number}
	local total, consumed = 0, 0
	for amount, unit in string.gmatch(text, "(%d+)([smhdw])") do
		total += (tonumber(amount) :: number) * units[unit]
		consumed += #amount + 1
	end
	if consumed ~= #text or total <= 0 then return nil, false end
	return total, true
end
function Util.validate(value: any, schema: any): (boolean, string?)
	if type(schema) ~= "table" or type(schema.type) ~= "string" then return false, "Ungültiges Schema" end
	if schema.type == "string" then if type(value) ~= "string" then return false, "String erwartet" end; if schema.max and #value > schema.max then return false, "String ist zu lang" end
	elseif schema.type == "number" then if type(value) ~= "number" then return false, "Zahl erwartet" end; if schema.integer and value % 1 ~= 0 then return false, "Ganze Zahl erwartet" end; if schema.min and value < schema.min then return false, "Zahl ist zu klein" end; if schema.max and value > schema.max then return false, "Zahl ist zu groß" end
	elseif schema.type == "boolean" then if type(value) ~= "boolean" then return false, "Boolean erwartet" end
	elseif schema.type == "table" then if type(value) ~= "table" then return false, "Tabelle erwartet" end; local count = 0; for _ in pairs(value) do count += 1 end; if schema.maxEntries and count > schema.maxEntries then return false, "Tabelle ist zu groß" end; for name, field in pairs(schema.fields or {}) do local ok, err = Util.validate(value[name], field); if not ok and value[name] ~= nil then return false, name .. ": " .. (err or "ungültig") end end
	else return false, "Nicht unterstützter Typ" end
	return true
end
return Util
]=])
add("ServerScriptService/Headcraft/AntiCheat/DetectionLogger", "ModuleScript", 3276193103, [=[
--!nonstrict
local DetectionLogger = {
	Name = "DetectionLogger",
	Dependencies = {},
}

function DetectionLogger:Init(framework)
	self._framework = framework
	self._entries = {}
	self._head = 1
	self._size = 0
	self._capacity = 1000
	self._throttle = {}
end

function DetectionLogger:_push(detection)
	self._entries[self._head] = detection
	self._head = self._head % self._capacity + 1
	self._size = math.min(self._size + 1, self._capacity)
end

function DetectionLogger:Write(detection)
	self:_push(detection)
	self._framework.Log:Write("Security", "Warn", "AntiCheat", `{detection.Category} bei {detection.UserId}`, detection)
	local key = `{detection.UserId}:{detection.Category}`
	local now = os.clock()
	local prior = self._throttle[key]
	if prior and now - prior.time < 2 then
		prior.count += 1
		return
	end
	local suppressed = prior and prior.count or 0
	self._throttle[key] = { time = now, count = 0 }
	if suppressed > 0 then detection.Metadata.SuppressedCount = suppressed end
	local eventService = self._framework:TryGetService("EventService")
	if eventService then eventService:Fire("Detection", { detection = detection }) end
	local remote = self._framework:TryGetService("RemoteService")
	if remote then remote:PushToPermission("AntiCheat.ViewDetections", "Detection", detection) end
	local sync = self._framework:TryGetService("SyncManager")
	if sync and sync.QueueDetection then sync:QueueDetection(detection) end
end

function DetectionLogger:Destroy()
	table.clear(self._entries)
	table.clear(self._throttle)
end

return DetectionLogger
]=])
add("ServerScriptService/Headcraft/AntiCheat/DetectionManager", "ModuleScript", 1351391916, [=[
--!strict
-- Headcraft AntiCheat — Paket C_anticheat (Teil C1)
-- DetectionManager: zentraler Heartbeat, ladet Detections/*, verwaltet Meldungen,
-- Whitelist, Modus (Monitor/Enforce), sanfte Korrektur und Admin-Anfragen.
-- RiskManager, MovementExceptions, DetectionLogger sowie RemoteService/DataService
-- werden ueber framework:TryGetService angebunden; das Paket laedt auch allein.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Workspace = workspace

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Headcraft"):WaitForChild("Shared")
local Util = require(Shared:WaitForChild("Utilities"):WaitForChild("Util"))
local Constants = require(Shared:WaitForChild("Constants"))
local Ring = require(Shared:WaitForChild("Utilities"):WaitForChild("Ring"))
local RateLimiter = require(Shared:WaitForChild("Utilities"):WaitForChild("RateLimiter"))

local DetectionManager = {
	Name = "DetectionManager",
	Dependencies = {},
}

-- Standardkonfiguration. Fehlende Werte aus framework.Config.AntiCheat werden hiermit ergaenzt.
local DEFAULTS = {
	Enabled = true,
	DetectionMode = "Monitor", -- "Monitor" | "Enforce"
	AutomaticActions = false,
	HeartbeatInterval = 0.25,
	BatchSize = 25,
	GraceSeconds = 3,
	DefaultWalkSpeed = 16,
	DefaultJumpPower = 50,
	DefaultJumpHeight = 7.2,
	DefaultHipHeight = 2,
	DefaultMaxHealth = 100,
	MaxRecentDetections = 1000,
	ConfidenceBase = 0.5,
	ConfidencePerRepeat = 0.1,
	ConfidenceMax = 0.95,
	ViolationTtlSeconds = 60,
	Severity = {
		Speed = "Medium", Fly = "High", Noclip = "High", Teleport = "High",
		Jump = "Medium", Humanoid = "Medium", Physics = "High", Remote = "Medium",
		Tool = "Medium", Character = "High", Pattern = "Low", Instance = "High",
		ClientReport = "Low",
	},
	Modules = {
		Speed = { Enabled = true, ToleranceStuds = 6, ToleranceFactor = 0.12, MaxSpeedStuds = 120, Correct = true },
		Fly = { Enabled = true, AirTime = 1.2, RaycastDistance = 7, MinFallVelocity = -8, Correct = true },
		Noclip = { Enabled = true, MaxCheckDistance = 14, Correct = true },
		Teleport = { Enabled = true, MaxStuds = 70, Correct = true },
		Jump = { Enabled = true, MaxExtraHeight = 1.5, JumpHeightTolerance = 0.3, Correct = true },
		Humanoid = { Enabled = true, SpeedTolerance = 1.0, HealthRegenPerSecond = 6, HipHeightTolerance = 2.2, Correct = false },
	},
	Thresholds = { Log = 0, NotifyAdmin = 20, Warn = 60, Kick = 140, TempBan = 300, Ban = 700 },
	Actions = {
		NotifyAdmin = { CooldownSeconds = 30 },
		Warn = { CooldownSeconds = 60 },
		Kick = { CooldownSeconds = 120 },
		TempBan = { CooldownSeconds = 300, DurationSeconds = 86400 },
		Ban = { CooldownSeconds = 600 },
	},
}

local VALID_MODES = { Monitor = true, Enforce = true }
local VALID_SEVERITY = { Information = true, Low = true, Medium = true, High = true, Critical = true }

function DetectionManager:Init(framework)
	self._framework = framework

	local userConfig = nil
	if framework.Config and type(framework.Config.AntiCheat) == "table" then
		userConfig = framework.Config.AntiCheat
	end
	self._config = Util.deepMerge(Util.deepCopy(DEFAULTS), userConfig)
	self._enabled = self._config.Enabled == true
	self._mode = self._config.DetectionMode
	if not VALID_MODES[self._mode] then
		self._mode = "Monitor"
	end

	self._detectionModules = {}
	self._playerStates = {}
	self._playerConnections = {}
	self._lifecycleConns = {}
	self._watchedRemotes = {}
	self._whitelist = {}
	self._recent = Ring.new(self._config.MaxRecentDetections)
	self._byId = {}
	self._idOrder = {}
	self._accumulator = 0
	self._batchIndex = 0
	self._heartbeatConn = nil
	self._running = false

	local ctx = {
		Framework = framework,
		Report = function(userId, category, severity, confidence, metadata)
			return self:Report(userId, category, severity, confidence, metadata)
		end,
		ReportRemote = function(playerOrUserId, kind, metadata)
			return self:ReportRemote(playerOrUserId, kind, metadata)
		end,
		Config = self._config,
		MovementExceptions = framework:TryGetService("MovementExceptions"),
		Players = Players,
	}
	self._ctx = ctx

	self:_loadDetectionModules(ctx)
end

function DetectionManager:_loadDetectionModules(ctx)
	local antiCheatFolder = script.Parent
	if not antiCheatFolder then
		return
	end
	local detections = antiCheatFolder:FindFirstChild("Detections")
	if not detections then
		return
	end
	local modules = {}
	for _, child in ipairs(detections:GetChildren()) do
		if child:IsA("ModuleScript") then
			local ok, module = pcall(require, child)
			if ok and type(module) == "table" and module.Name and type(module.Init) == "function" then
				local initOk, initErr = pcall(function()
					module:Init(ctx)
				end)
				if not initOk then
					self._framework.Log:Warn("AntiCheat", `Detektionsmodul „{tostring(module.Name)}“ konnte nicht initialisiert werden: {tostring(initErr)}`)
				else
					table.insert(modules, module)
				end
			end
		end
	end
	table.sort(modules, function(a, b)
		return tostring(a.Name) < tostring(b.Name)
	end)
	self._detectionModules = modules
	self._framework.Log:Info("AntiCheat", string.format("%d Detektionsmodule geladen", #modules))
end

function DetectionManager:Start()
	local remoteService = self._framework:TryGetService("RemoteService")
	if remoteService then
		remoteService:OnRequest("GetDetections", Constants.Permissions.AntiCheatViewDetections, function(player, args)
			return self:_handleGetDetections(player, args)
		end)
		remoteService:OnRequest("GetRiskScores", Constants.Permissions.AntiCheatViewDetections, function(player, args)
			return self:_handleGetRiskScores(player, args)
		end)
		remoteService:OnRequest("GetWhitelist", Constants.Permissions.AntiCheatViewDetections, function(player, args)
			return self:_handleGetWhitelist(player, args)
		end)
		remoteService:OnRequest("SetWhitelist", Constants.Permissions.AntiCheatManage, function(player, args)
			return self:_handleSetWhitelist(player, args)
		end)
		remoteService:OnClientReport(function(player, kind, data)
			self:_handleClientReport(player, kind, data)
		end)
	else
		self._framework.Log:Warn("AntiCheat", "RemoteService nicht verfuegbar – Admin-Anfragen und ClientReport sind deaktiviert")
	end

	self:_loadWhitelist()

	for _, player in ipairs(Players:GetPlayers()) do
		self:_setupPlayer(player)
	end
	self._lifecycleConns = {
		Players.PlayerAdded:Connect(function(player)
			self:_setupPlayer(player)
		end),
		Players.PlayerRemoving:Connect(function(player)
			self:_removePlayer(player)
		end),
	}

	if self._enabled then
		self:_startHeartbeat()
	end
	self._running = true
	self._framework.Log:Info("AntiCheat", string.format("AntiCheat gestartet (Modus: %s, Enabled: %s)", self._mode, tostring(self._enabled)))
end

function DetectionManager:_loadWhitelist()
	local dataService = self._framework:TryGetService("DataService")
	if not dataService then
		return
	end
	local ok, okFetched, value = pcall(function()
		return dataService:Get("Headcraft_Settings", "AntiCheatWhitelist")
	end)
	-- DataService:Get liefert (erfolgreich, wert)
	ok = ok and okFetched == true
	if ok and type(value) == "table" then
		for key, _ in pairs(value) do
			local id = tonumber(key)
			if id then
				self._whitelist[id] = true
			end
		end
	end
end

function DetectionManager:_saveWhitelist()
	local dataService = self._framework:TryGetService("DataService")
	if not dataService then
		return
	end
	local copy = {}
	for id in pairs(self._whitelist) do
		copy[tostring(id)] = true
	end
	pcall(function()
		dataService:Set("Headcraft_Settings", "AntiCheatWhitelist", copy)
	end)
end

function DetectionManager:_setupPlayer(player)
	local state = {
		Player = player,
		UserId = player.UserId,
		Character = nil,
		Root = nil,
		Humanoid = nil,
		LastPosition = nil,
		LastTime = nil,
		LastGoodPosition = nil,
		OnGround = false,
		GroundPart = nil,
		GroundY = nil,
		GroundVelocity = Vector3.new(0, 0, 0),
		Ping = 0,
		GraceUntil = 0,
		ExpectedHumanoid = self:_defaultExpected(),
		Violations = {},
	}
	self._playerStates[player] = state

	local connections = {}
	connections.CharacterAdded = player.CharacterAdded:Connect(function(character)
		self:_onCharacterAdded(player, character)
	end)
	connections.CharacterRemoving = player.CharacterRemoving:Connect(function(character)
		self:_onCharacterRemoving(player, character)
	end)
	self._playerConnections[player] = connections

	if player.Character then
		self:_onCharacterAdded(player, player.Character)
	end
end

function DetectionManager:_removePlayer(player)
	local connections = self._playerConnections[player]
	if connections then
		for _, connection in pairs(connections) do
			if type(connection) == "table" and type(connection.Disconnect) == "function" then
				connection:Disconnect()
			end
		end
		self._playerConnections[player] = nil
	end
	self._playerStates[player] = nil
end

function DetectionManager:_onCharacterAdded(player, character)
	local state = self._playerStates[player]
	if not state then
		return
	end
	state.Character = character
	state.GraceUntil = os.clock() + (self._config.GraceSeconds or 3)

	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	state.Root = root
	state.Humanoid = humanoid

	if root and root:IsA("BasePart") then
		state.LastGoodPosition = root.Position
		state.LastPosition = root.Position
		state.LastTime = os.clock()
	end

	for _, module in ipairs(self._detectionModules) do
		if type(module.OnCharacter) == "function" then
			pcall(function()
				module:OnCharacter(player, character)
			end)
		end
	end
end

function DetectionManager:_onCharacterRemoving(player, character)
	local state = self._playerStates[player]
	if not state then
		return
	end
	state.Character = nil
	state.Root = nil
	state.Humanoid = nil
	state.LastPosition = nil
	state.LastTime = nil
end

function DetectionManager:_defaultExpected()
	return {
		WalkSpeed = self._config.DefaultWalkSpeed,
		JumpPower = self._config.DefaultJumpPower,
		JumpHeight = self._config.DefaultJumpHeight,
		HipHeight = self._config.DefaultHipHeight,
		MaxHealth = self._config.DefaultMaxHealth,
	}
end

function DetectionManager:_startHeartbeat()
	if self._heartbeatConn then
		self._heartbeatConn:Disconnect()
	end
	self._heartbeatConn = RunService.Heartbeat:Connect(function(dt)
		if not self._running or not self._enabled then
			return
		end
		self._accumulator += dt
		local interval = self._config.HeartbeatInterval
		while self._accumulator >= interval do
			self._accumulator -= interval
			self:_tick(interval)
		end
	end)
end

function DetectionManager:_tick(dt)
	local allPlayers = Players:GetPlayers()
	local count = #allPlayers
	if count == 0 then
		return
	end
	local batchSize = math.clamp(math.floor(self._config.BatchSize or 25), 1, count)
	self._batchIndex = ((self._batchIndex - 1) % count) + 1
	local start = self._batchIndex
	local processed = 0
	local now = os.clock()

	for i = 0, batchSize - 1 do
		local player = allPlayers[((start - 1 + i) % count) + 1]
		processed += 1
		local ok, state = pcall(function()
			return self:_buildState(player, now)
		end)
		if not ok or not state then
			continue
		end
		for _, module in ipairs(self._detectionModules) do
			local moduleName = tostring(module.Name)
			local cfg = self._config.Modules[moduleName] or {}
			if cfg.Enabled ~= false then
				local modOk, modErr = pcall(function()
					module:OnHeartbeat(self._ctx, state, dt)
				end)
				if not modOk then
					self._framework.Log:Warn("AntiCheat", `Fehler in Detektionsmodul „{moduleName}“: {tostring(modErr)}`)
				end
			end
		end
	end

	self._batchIndex = ((start - 1 + processed) % count) + 1
end

function DetectionManager:_buildState(player, now)
	local state = self._playerStates[player]
	if not state then
		return nil
	end

	local character = player.Character
	state.Character = character
	if not character then
		state.Root = nil
		state.Humanoid = nil
		return state
	end

	local root = state.Root
	if not (root and root:IsA("BasePart") and root:IsDescendantOf(character)) then
		root = character:FindFirstChild("HumanoidRootPart")
		state.Root = root
	end

	local humanoid = state.Humanoid
	if not (humanoid and humanoid:IsA("Humanoid") and humanoid:IsDescendantOf(character)) then
		humanoid = character:FindFirstChildOfClass("Humanoid")
		state.Humanoid = humanoid
	end

	state.Ping = player:GetNetworkPing()

	-- Bodenkontakt per Raycast nach unten (Plattformen werden fuer Geschwindigkeits-Abzug erkannt)
	local onGround, groundPart, groundY, groundVelocity = self:_getGround(root, character)
	state.OnGround = onGround
	state.GroundPart = groundPart
	state.GroundY = groundY
	state.GroundVelocity = groundVelocity or Vector3.new(0, 0, 0)

	-- Positions-Basis: Letzte Position wird zur letzten guten Position, dann aktuelle als neue letzte.
	if root and root:IsA("BasePart") then
		state.LastGoodPosition = state.LastPosition
		state.LastPosition = root.Position
		state.LastTime = now
	end

	return state
end

function DetectionManager:_getGround(root, character)
	if not (root and root:IsA("BasePart")) then
		return false, nil, nil, nil
	end
	local origin = root.Position + Vector3.new(0, 0.5, 0)
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude
	local result = Workspace:Raycast(origin, Vector3.new(0, -5, 0), params)
	if result then
		local part = result.Instance
		if part:IsA("BasePart") then
			if part.CanCollide then
				return true, part, result.Position.Y, part.AssemblyLinearVelocity
			end
			return false, nil, nil, nil
		end
		-- Terrain ist immer kollidierend
		return true, part, result.Position.Y, Vector3.new(0, 0, 0)
	end
	return false, nil, nil, nil
end

-- Oeffentliche API ----------------------------------------------------------

function DetectionManager:IsWhitelisted(userId)
	return self._whitelist[userId] == true
end

function DetectionManager:SetWhitelisted(userId, whitelisted)
	if type(userId) ~= "number" then
		return false, "Ungueltige UserId"
	end
	whitelisted = whitelisted == true
	if whitelisted then
		self._whitelist[userId] = true
	else
		self._whitelist[userId] = nil
	end
	self:_saveWhitelist()
	return true
end

function DetectionManager:SetExpectedHumanoid(player, props)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false, "Ungueltiger Spieler"
	end
	if type(props) ~= "table" then
		return false, "Ungueltige Eigenschaften"
	end
	local state = self._playerStates[player]
	if not state then
		return false, "Spielerzustand nicht vorhanden"
	end
	state.ExpectedHumanoid = Util.deepMerge(self:_defaultExpected(), props)
	return true
end

function DetectionManager:AllowTool(player, toolName)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false
	end
	if type(toolName) ~= "string" or #toolName == 0 then
		return false
	end
	self._allowedTools = self._allowedTools or {}
	self._allowedTools[player.UserId] = self._allowedTools[player.UserId] or {}
	self._allowedTools[player.UserId][toolName] = true
	return true
end

function DetectionManager:GetMode()
	return self._mode
end

function DetectionManager:SetMode(mode)
	if mode ~= "Monitor" and mode ~= "Enforce" then
		return false, "Ungueltiger Modus"
	end
	self._mode = mode
	return true
end

function DetectionManager:SetEnabled(enabled)
	self._enabled = enabled == true
	if self._enabled and not self._heartbeatConn then
		self:_startHeartbeat()
	end
	if not self._enabled and self._heartbeatConn then
		self._heartbeatConn:Disconnect()
		self._heartbeatConn = nil
	end
end

function DetectionManager:GetStatus()
	local moduleInfo = {}
	for _, module in ipairs(self._detectionModules) do
		local moduleName = tostring(module.Name)
		local cfg = self._config.Modules[moduleName] or {}
		table.insert(moduleInfo, {
			Name = moduleName,
			Category = module.Category,
			Enabled = cfg.Enabled ~= false,
		})
	end
	local whitelistCount = 0
	for _ in pairs(self._whitelist) do
		whitelistCount += 1
	end
	local antiCheatConfig = self._framework.Config and self._framework.Config.AntiCheat or {}
	return {
		Enabled = self._enabled,
		Mode = self._mode,
		AutomaticActions = antiCheatConfig.AutomaticActions == true,
		HeartbeatInterval = self._config.HeartbeatInterval,
		Modules = moduleInfo,
		DetectionsRecent = self._recent:Size(),
		Whitelisted = whitelistCount,
		Running = self._running,
	}
end

function DetectionManager:GetRecent(limit, userId)
	local all = self._recent:ToArray(true)
	if type(userId) == "number" then
		local filtered = {}
		for _, detection in ipairs(all) do
			if detection.UserId == userId then
				table.insert(filtered, detection)
			end
		end
		all = filtered
	end
	if type(limit) == "number" and limit > 0 then
		local out = {}
		for i = 1, math.min(limit, #all) do
			table.insert(out, all[i])
		end
		return out
	end
	return all
end

function DetectionManager:GetById(id)
	return self._byId[tostring(id)]
end

function DetectionManager:Report(userId, category, severity, confidence, metadata)
	if type(userId) ~= "number" then
		return nil
	end
	if self:IsWhitelisted(userId) then
		return nil
	end
	if type(category) ~= "string" or #category == 0 then
		return nil
	end
	if not VALID_SEVERITY[severity] then
		severity = "Low"
	end
	confidence = math.clamp(tonumber(confidence) or 0, 0, 1)

	local player = Players:GetPlayerByUserId(userId)
	local state = player and self._playerStates[player]
	if state then
		local violations = state.Violations[category]
		if not violations then
			violations = { Count = 0, LastTime = 0 }
			state.Violations[category] = violations
		end
		local now = os.clock()
		if violations.LastTime and now - violations.LastTime > (self._config.ViolationTtlSeconds or 60) then
			violations.Count = 0
		end
		violations.Count += 1
		violations.LastTime = now
		confidence = math.min(confidence + (violations.Count - 1) * (self._config.ConfidencePerRepeat or 0.1), self._config.ConfidenceMax or 0.95)
	end

	local riskManager = self._framework:TryGetService("RiskManager")
	local risk = 0
	if riskManager and type(riskManager.ScoreFor) == "function" then
		risk = riskManager:ScoreFor(severity, confidence)
	end

	local detection = {
		Id = HttpService:GenerateGUID(false),
		UserId = userId,
		Category = category,
		Severity = severity,
		Confidence = confidence,
		RiskScore = risk,
		Timestamp = Workspace:GetServerTimeNow(),
		Metadata = {},
	}
	if type(metadata) == "table" then
		for key, value in pairs(metadata) do
			detection.Metadata[key] = value
		end
	end

	self._recent:Push(detection)
	self._byId[detection.Id] = detection
	table.insert(self._idOrder, detection.Id)
	if #self._idOrder > 2000 then
		local oldId = table.remove(self._idOrder, 1)
		self._byId[oldId] = nil
	end

	local logger = self._framework:TryGetService("DetectionLogger")
	if logger then
		logger:Write(detection)
	end

	if riskManager then
		riskManager:Add(userId, risk)
		riskManager:Evaluate(userId, detection, self:IsWhitelisted(userId))
	end

	if self._mode == "Enforce" then
		local moduleCfg = self._config.Modules[category] or {}
		if moduleCfg.Correct == true and player then
			self:_correct(player, detection)
		end
	end

	return detection
end

function DetectionManager:ReportRemote(playerOrUserId, kind, metadata)
	local userId = nil
	if type(playerOrUserId) == "number" then
		userId = playerOrUserId
	elseif typeof(playerOrUserId) == "Instance" and playerOrUserId:IsA("Player") then
		userId = playerOrUserId.UserId
	end
	if not userId then
		return nil
	end
	local severity, confidence
	if kind == "RemoteAbuse" then
		severity, confidence = "High", 0.7
	elseif kind == "InvalidRemoteArguments" then
		severity, confidence = "Medium", 0.5
	else
		severity, confidence = "Medium", 0.5
	end
	return self:Report(userId, "Remote", severity, confidence, metadata or {})
end

function DetectionManager:_correct(player, detection)
	local state = self._playerStates[player]
	if not state then
		return
	end
	local lastGood = state.LastGoodPosition
	if not lastGood then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local movement = self._framework:TryGetService("MovementExceptions")
	if movement and type(movement.Grant) == "function" then
		movement:Grant(player, "Teleport", 2, { Source = "AntiCheatCorrection", Category = detection.Category })
	end
	pcall(function()
		root.CFrame = CFrame.new(lastGood)
	end)
	self._framework.Log:Info("AntiCheat", `Sanfte Korrektur fuer {player.Name} ({player.UserId}) nach {detection.Category}`)
end

function DetectionManager:WatchRemote(remote, schema, rateLimit)
	if not (remote:IsA("RemoteEvent") or remote:IsA("RemoteFunction")) then
		return false, "remote muss ein RemoteEvent oder RemoteFunction sein"
	end
	if self._watchedRemotes[remote] then
		return false, "Remote wird bereits beobachtet"
	end
	local cfg = type(rateLimit) == "table" and rateLimit or {}
	local entry = {
		Remote = remote,
		Schema = type(schema) == "table" and schema or {},
		RateLimiter = RateLimiter.new(cfg.Limit or 30, cfg.Window or 10),
		Connections = {},
	}
	local function handler(player, ...)
		self:_onRemoteUsed(player, remote, entry, { ... })
	end
	if remote:IsA("RemoteEvent") then
		table.insert(entry.Connections, remote.OnServerEvent:Connect(handler))
	else
		remote.OnServerInvoke = handler
	end
	self._watchedRemotes[remote] = entry
	return true
end

function DetectionManager:_onRemoteUsed(player, remote, entry, args)
	if not entry.RateLimiter:Check(player) then
		self:Report(player.UserId, "Remote", "High", 0.7, {
			Remote = remote:GetFullName(),
			Reason = "RateLimit",
		})
		return
	end
	local schema = entry.Schema
	if type(schema) == "table" then
		local maxArgs = schema.MaxArgs
		if type(maxArgs) == "number" and #args > maxArgs then
			self:Report(player.UserId, "Remote", "Medium", 0.6, {
				Remote = remote:GetFullName(),
				Reason = "TooManyArguments",
				Given = #args,
				Max = maxArgs,
			})
			return
		end
		for i, arg in ipairs(args) do
			local field = schema[tostring(i)] or schema[i]
			if type(field) == "table" then
				local ok, err = Util.validate(arg, field)
				if not ok then
					self:Report(player.UserId, "Remote", "Medium", 0.6, {
						Remote = remote:GetFullName(),
						Reason = "InvalidArgument",
						Arg = i,
						Error = err,
					})
					return
				end
			end
		end
	end
end

-- Request-Aktionen (ueber RemoteService:OnRequest registriert) -------------

function DetectionManager:_handleGetDetections(player, args)
	args = args or {}
	local ok, err = Util.validate(args, {
		type = "table",
		maxEntries = 5,
		fields = {
			userId = { type = "number" },
			category = { type = "string", max = 100 },
			limit = { type = "number", integer = true, min = 1, max = 1000 },
		},
	})
	if not ok then
		return { ok = false, error = err or "Ungueltige Argumente" }
	end
	local results = self:GetRecent(args.limit, args.userId)
	return { ok = true, data = results }
end

function DetectionManager:_handleGetRiskScores(player, args)
	local riskManager = self._framework:TryGetService("RiskManager")
	local scores = riskManager and riskManager:GetAll() or {}
	return { ok = true, data = scores }
end

function DetectionManager:_handleGetWhitelist(player, args)
	local list = {}
	for id in pairs(self._whitelist) do
		table.insert(list, id)
	end
	table.sort(list)
	return { ok = true, data = list }
end

function DetectionManager:_handleSetWhitelist(player, args)
	args = args or {}
	local ok, err = Util.validate(args, {
		type = "table",
		maxEntries = 5,
		fields = {
			userId = { type = "number" },
			whitelisted = { type = "boolean" },
		},
	})
	if not ok then
		return { ok = false, error = err or "Ungueltige Argumente" }
	end
	local setOk = self:SetWhitelisted(args.userId, args.whitelisted)
	if not setOk then
		return { ok = false, error = "Whitelist konnte nicht gesetzt werden" }
	end
	return { ok = true, data = { userId = args.userId, whitelisted = args.whitelisted == true } }
end

function DetectionManager:_handleClientReport(player, kind, data)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return
	end
	if type(kind) ~= "string" or #kind == 0 then
		return
	end
	local confidence = 0.3
	if type(data) == "table" and type(data.Confidence) == "number" then
		confidence = math.clamp(data.Confidence, 0, 0.3)
	end
	if confidence <= 0 then
		return
	end
	local metadata = { Kind = kind, Source = "ClientReport" }
	if type(data) == "table" then
		local copy = {}
		for key, value in pairs(data) do
			if key ~= "Confidence" then
				copy[key] = value
			end
		end
		metadata.Data = copy
	end
	self:Report(player.UserId, "ClientReport", "Low", confidence, metadata)
end

function DetectionManager:Destroy()
	if self._heartbeatConn then
		self._heartbeatConn:Disconnect()
		self._heartbeatConn = nil
	end
	for _, connection in ipairs(self._lifecycleConns) do
		connection:Disconnect()
	end
	self._lifecycleConns = {}
	for _, connections in pairs(self._playerConnections) do
		for _, connection in pairs(connections) do
			if type(connection) == "table" and type(connection.Disconnect) == "function" then
				connection:Disconnect()
			end
		end
	end
	table.clear(self._playerStates)
	table.clear(self._playerConnections)
	table.clear(self._watchedRemotes)
	table.clear(self._whitelist)
	table.clear(self._byId)
	table.clear(self._idOrder)
	self._running = false
end

return DetectionManager
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Character", "ModuleScript", 19534198, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Character
-- Vergleicht den serverseitig beobachteten Character mit einer Baseline beim
-- Spawn: fehlende/umbenannte Pflichtteile, gelöschtes Rootteil, ungewöhnliche
-- Größe bzw. Scale und veränderte Motor6D-Verbindungen.
local Players = game:GetService("Players")

local Character = {
	Name = "Character",
	Category = "Character",
}

local DEFAULTS = {
	CheckInterval = 1,
	MaxSizeFactor = 1.4,
	MaxScaleFactor = 1.5,
	JointTolerance = 0.15,
	MaxJoints = 40,
}

local function cframeDiff(current, baseline)
	local relative = current * baseline:Inverse()
	local translation = relative.Position.Magnitude
	local rx, ry, rz = relative:ToEulerAnglesXYZ()
	return translation + math.abs(rx) + math.abs(ry) + math.abs(rz)
end

function Character:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Character or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Character) or "High"
	self._profiles = {}
	self._removeConnection = Players.PlayerRemoving:Connect(function(player)
		self._profiles[player] = nil
	end)
end

function Character:_snapshot(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootSize = nil
	if root and root:IsA("BasePart") then
		rootSize = root.Size
	end
	local scale = nil
	local scaleOk, observedScale = pcall(function()
		return character:GetScale()
	end)
	if scaleOk and type(observedScale) == "number" then
		scale = observedScale
	end

	local maxJoints = math.clamp(math.floor(tonumber(self._config.MaxJoints) or DEFAULTS.MaxJoints), 1, 200)
	local joints = {}
	local found = 0
	for _, object in ipairs(character:GetDescendants()) do
		if object:IsA("Motor6D") then
			found += 1
			if found <= maxJoints then
				joints[object] = {
					C0 = object.C0,
					C1 = object.C1,
					Part0 = object.Part0,
					Part1 = object.Part1,
				}
			end
		end
	end

	return {
		Character = character,
		HasRoot = root ~= nil,
		HasHumanoid = humanoid ~= nil,
		HasHead = character:FindFirstChild("Head") ~= nil,
		RootSize = rootSize,
		Scale = scale,
		Joints = joints,
	}
end

function Character:OnCharacter(player, character)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or typeof(character) ~= "Instance" then
		return
	end
	self._profiles[player] = self:_snapshot(character)
end

function Character:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	local character = state.Character
	if not character then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local profile = self._profiles[player]
	if not profile or profile.Character ~= character then
		profile = self:_snapshot(character)
		self._profiles[player] = profile
	end

	local now = os.clock()
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 0.25)
	if now - (profile.LastCheck or 0) < interval then
		return
	end
	profile.LastCheck = now
	if now - (profile.LastReport or 0) < interval then
		return
	end

	local function report(reason, confidence, extra)
		profile.LastReport = now
		local info = { Reason = reason }
		if type(extra) == "table" then
			for key, value in pairs(extra) do
				info[key] = value
			end
		end
		ctx.Report(player.UserId, "Character", self._severity, confidence, info)
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")

	if profile.HasRoot and not root then
		report("RootMissing", 0.75, { Expected = "HumanoidRootPart" })
		return
	end
	if profile.HasHumanoid and not humanoid then
		report("HumanoidMissing", 0.7)
		return
	end
	if profile.HasHead and not character:FindFirstChild("Head") then
		report("PartMissing", 0.65, { Expected = "Head" })
		return
	end

	if profile.RootSize and root and root:IsA("BasePart") then
		local size = root.Size
		local base = profile.RootSize
		local factor = math.max(
			math.abs(size.X - base.X) / math.max(base.X, 0.01),
			math.abs(size.Y - base.Y) / math.max(base.Y, 0.01),
			math.abs(size.Z - base.Z) / math.max(base.Z, 0.01)
		)
		if factor > (tonumber(cfg.MaxSizeFactor) or DEFAULTS.MaxSizeFactor) then
			report("RootScale", 0.6, { Factor = factor, Expected = tostring(base) })
			return
		end
	end

	if profile.Scale then
		local scaleOk, scale = pcall(function()
			return character:GetScale()
		end)
		if scaleOk and type(scale) == "number" then
			local factor = math.abs(scale - profile.Scale) / math.max(math.abs(profile.Scale), 0.01)
			if factor > (tonumber(cfg.MaxScaleFactor) or DEFAULTS.MaxScaleFactor) then
				report("CharacterScale", 0.6, { Factor = factor, Expected = profile.Scale, Observed = scale })
				return
			end
		end
	end

	local tolerance = math.max(tonumber(cfg.JointTolerance) or DEFAULTS.JointTolerance, 0.01)
	for joint, baseline in pairs(profile.Joints) do
		if joint.Parent == nil or not joint:IsDescendantOf(character) then
			report("JointRemoved", 0.55, { Joint = joint.Name })
			return
		end
		if joint.Part0 ~= baseline.Part0 or joint.Part1 ~= baseline.Part1 then
			report("JointReattached", 0.5, { Joint = joint.Name })
			return
		end
		if cframeDiff(joint.C0, baseline.C0) > tolerance or cframeDiff(joint.C1, baseline.C1) > tolerance then
			report("JointModified", 0.5, { Joint = joint.Name })
			return
		end
	end

	local maxJoints = math.clamp(math.floor(tonumber(cfg.MaxJoints) or DEFAULTS.MaxJoints), 1, 200)
	local inspected = 0
	for _, object in ipairs(character:GetDescendants()) do
		if object:IsA("Motor6D") then
			inspected += 1
			if inspected > maxJoints then
				break
			end
			if profile.Joints[object] == nil then
				report("JointAdded", 0.35, { Joint = object.Name })
				return
			end
		end
	end
end

function Character:Destroy()
	if self._removeConnection then
		self._removeConnection:Disconnect()
		self._removeConnection = nil
	end
	table.clear(self._profiles)
end

return Character
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Fly", "ModuleScript", 3928263864, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Fly
-- Erkannt wird Zeit in der Luft ohne Bodenkontakt (Raycast nach unten), Y-Geschwindigkeit
-- und Humanoid-Status. Schwimmen, Klettern, Sitzen sowie Ragdoll/Physik sind ausgenommen.

local Workspace = workspace

local Fly = {
	Name = "Fly",
	Category = "Fly",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.Swimming] = true,
	[Enum.HumanoidStateType.Climbing] = true,
	[Enum.HumanoidStateType.Seated] = true,
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

function Fly:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Fly or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Fly
	self._severity = self._config.Severity or configSeverity or "High"
end

function Fly:OnCharacter(player, character)
end

function Fly:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end
	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end
	local hState = humanoid:GetState()
	if EXEMPT_STATES[hState] then
		return
	end

	local origin = root.Position + Vector3.new(0, 0.5, 0)
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude
	local result = Workspace:Raycast(origin, Vector3.new(0, -(cfg.RaycastDistance or 7), 0), params)
	local onGround = result ~= nil

	if onGround then
		state._FlyAirTime = 0
		return
	end

	state._FlyAirTime = (state._FlyAirTime or 0) + dt
	local airTimeLimit = cfg.AirTime or 1.2
	if state._FlyAirTime < airTimeLimit then
		return
	end

	local vy = root.AssemblyLinearVelocity.Y
	local minFallVelocity = cfg.MinFallVelocity or -8
	if vy <= minFallVelocity then
		-- Schneller Fall (z. B. nach Sprung von einem hohen Objekt) ist kein Flug.
		state._FlyAirTime = airTimeLimit * 0.5
		return
	end

	state._FlyAirTime = 0
	local bonus = vy > 0 and 0.2 or 0
	local confidence = math.clamp(0.5 + bonus, 0, 0.9)
	ctx.Report(player.UserId, "Fly", self._severity, confidence, {
		AirTime = state._FlyAirTime + dt,
		VelocityY = vy,
		PositionY = root.Position.Y,
		State = tostring(hState),
	})
end

return Fly
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Humanoid", "ModuleScript", 759334799, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Humanoid
-- WalkSpeed/JumpPower/HipHeight/PlatformStand/MaxHealth/Health-Regeneration.
-- Client-Property-Änderungen replizieren nicht (per Vertrag), daher wird die
-- physikalisch beobachtete Bewegung gewertet.

local Workspace = workspace

local Humanoid = {
	Name = "Humanoid",
	Category = "Humanoid",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

function Humanoid:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Humanoid or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Humanoid
	self._severity = self._config.Severity or configSeverity or "Medium"
end

function Humanoid:OnCharacter(player, character)
end

function Humanoid:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end
	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end

	local expected = state.ExpectedHumanoid or {}
	local now = os.clock()

	-- MaxHealth weicht vom erwarteten Wert ab.
	local maxHealth = humanoid.MaxHealth
	if type(maxHealth) == "number" and type(expected.MaxHealth) == "number" and maxHealth ~= expected.MaxHealth then
		ctx.Report(player.UserId, "Humanoid", self._severity, 0.4, {
			Reason = "MaxHealth",
			MaxHealth = maxHealth,
			Expected = expected.MaxHealth,
		})
	end

	-- PlatformStand ohne Sitz, Fahrzeug oder Ragdoll/Physik-Zustand.
	if humanoid.PlatformStand == true then
		local hState = humanoid:GetState()
		if not EXEMPT_STATES[hState] then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.4, {
				Reason = "PlatformStand",
				State = tostring(hState),
			})
		end
	end

	-- Health-Regeneration: physikalisch nicht plausible Heilung pro Sekunde.
	local health = humanoid.Health
	local lastHealth = state._HumanoidLastHealth
	local lastTime = state._HumanoidLastTime
	if lastHealth and lastTime and now - lastTime >= 1 then
		local regen = health - lastHealth
		if regen > (cfg.HealthRegenPerSecond or 6) then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.4, {
				Reason = "HealthRegen",
				RegenPerSecond = regen,
			})
		end
	end
	state._HumanoidLastHealth = health
	state._HumanoidLastTime = now

	-- WalkSpeed-Beobachtung (nur extreme Abweichung; das Speed-Modul deckt den Normalfall ab).
	local expectedWS = type(expected.WalkSpeed) == "number" and expected.WalkSpeed or 16
	if state.OnGround and state.GroundPart and state.GroundPart:IsA("BasePart") then
		local vel = root.AssemblyLinearVelocity - state.GroundPart.AssemblyLinearVelocity
		local horizontal = Vector3.new(vel.X, 0, vel.Z).Magnitude
		local limit = expectedWS * (1 + (cfg.SpeedTolerance or 1.0)) + 8
		if horizontal > limit and horizontal > 45 then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.5, {
				Reason = "WalkSpeed",
				ObservedSpeed = horizontal,
				Expected = expectedWS,
			})
		end
	end

	-- HipHeight im Stand: Entfernung Wurzelteil bis Boden gegen erwarteten Wert.
	if state.OnGround and state.GroundY then
		local observed = root.Position.Y - state.GroundY
		-- Erwarteter Abstand Wurzelteil-Mitte → Boden: R15 = HipHeight + halbe Root-Höhe, R6 = Beinlänge (2) + halbe Root-Höhe.
		local hum = state.Humanoid
		local hipHeight = type(expected.HipHeight) == "number" and expected.HipHeight or (hum and hum.HipHeight or 2)
		local legLength = (hum and hum.RigType == Enum.HumanoidRigType.R6) and 2 or hipHeight
		local expectedHH = legLength + root.Size.Y / 2
		local diff = math.abs(observed - expectedHH)
		if diff > (cfg.HipHeightTolerance or 2.2) then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.3, {
				Reason = "HipHeight",
				Observed = observed,
				Expected = expectedHH,
			})
		end
	end
end

return Humanoid
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Instance", "ModuleScript", 2817718964, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Instance
-- Findet serverseitig sichtbare, vom Client erzeugte Bewegungsinstanzen im
-- Character sowie ungesicherte, netzwerkbesessene Teile in Spielernähe.
-- Vom Server erzeugte Instanzen tragen das Attribut/Tag HeadcraftServerInstance.
local Workspace = workspace

local InstanceDetection = {
	Name = "Instance",
	Category = "Instance",
}

local MOVER_CLASSES = {
	BodyVelocity = true,
	BodyGyro = true,
	BodyPosition = true,
	BodyForce = true,
	BodyAngularVelocity = true,
	BodyThrust = true,
	RocketPropulsion = true,
	LinearVelocity = true,
	AngularVelocity = true,
	VectorForce = true,
	AlignPosition = true,
	AlignOrientation = true,
	Torque = true,
}

local DEFAULTS = {
	CheckInterval = 1,
	MinAgeSeconds = 0.75,
	MaxDescendants = 100,
	MaxParts = 10,
	Radius = 25,
	MinSpeed = 60,
	ReportInterval = 3,
	MaxTrackedParts = 200,
	PruneInterval = 5,
}

local function isAuthorized(instance)
	if instance:HasTag("HeadcraftServerInstance") or instance:HasTag("HeadcraftServerOwned") or instance:HasTag("HeadcraftNetworkOwnerAllowed") then
		return true
	end
	if instance:GetAttribute("HeadcraftServerInstance") == true or instance:GetAttribute("HeadcraftServerOwned") == true then
		return true
	end
	return false
end

function InstanceDetection:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Instance or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Instance) or "High"
	self._trackedParts = {}
	self._trackedCount = 0
	self._lastPrune = 0
end

-- Öffentliche API: vom Server erzeugte Instanzen vor dem Flagging schützen.
function InstanceDetection:Authorize(instance)
	if typeof(instance) ~= "Instance" then
		return false
	end
	local ok = pcall(function()
		instance:SetAttribute("HeadcraftServerInstance", true)
	end)
	return ok
end

function InstanceDetection:OnCharacter(_player, _character)
	-- Der Pro-Character-Cache wird im Heartbeat bei Wechsel erneuert.
end

function InstanceDetection:_prune(now)
	if now - self._lastPrune < (tonumber(self._config.PruneInterval) or DEFAULTS.PruneInterval) then
		return
	end
	self._lastPrune = now
	for part, record in pairs(self._trackedParts) do
		if part.Parent == nil or now - record.Last > 10 then
			self._trackedParts[part] = nil
			self._trackedCount = math.max(0, self._trackedCount - 1)
		end
	end
end

function InstanceDetection:_scanWorkspace(ctx, state, player, root, character, cfg, now)
	local radius = math.clamp(tonumber(cfg.Radius) or DEFAULTS.Radius, 4, 100)
	local maxParts = math.clamp(math.floor(tonumber(cfg.MaxParts) or DEFAULTS.MaxParts), 1, 32)
	local minSpeed = math.max(tonumber(cfg.MinSpeed) or DEFAULTS.MinSpeed, 1)
	local minAge = math.max(tonumber(cfg.MinAgeSeconds) or DEFAULTS.MinAgeSeconds, 0.1)

	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude

	local ok, parts = pcall(function()
		return Workspace:GetPartBoundsInRadius(root.Position, radius, params)
	end)
	if not ok or type(parts) ~= "table" then
		return
	end

	local inspected = 0
	for _, part in ipairs(parts) do
		if inspected >= maxParts then
			break
		end
		if part:IsA("BasePart") and not part.Anchored and not part:IsDescendantOf(character) then
			inspected += 1
			if not isAuthorized(part) then
				local ownerOk, owner = pcall(function()
					return part:GetNetworkOwner()
				end)
				if ownerOk and owner == player then
					local record = self._trackedParts[part]
					if not record then
						if self._trackedCount < (tonumber(cfg.MaxTrackedParts) or DEFAULTS.MaxTrackedParts) then
							record = { Since = now, Last = now }
							self._trackedParts[part] = record
							self._trackedCount += 1
						end
					else
						record.Last = now
						local speedOk, speed = pcall(function()
							return part.AssemblyLinearVelocity.Magnitude
						end)
						if speedOk and type(speed) == "number" and speed > minSpeed and now - record.Since >= minAge
							and now - (state._InstanceReport or 0) >= (tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval) then
							state._InstanceReport = now
							ctx.Report(player.UserId, "Instance", self._severity, 0.6, {
								Reason = "ClientPart",
								Part = part:GetFullName(),
								Class = part.ClassName,
								Speed = speed,
							})
							return
						end
					end
				end
			end
		end
	end
end

function InstanceDetection:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	local character = state.Character
	local root = state.Root
	if not character or not root or not root:IsA("BasePart") then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local now = os.clock()
	self:_prune(now)
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 0.25)
	if now - (state._InstanceLastCheck or 0) < interval then
		return
	end
	state._InstanceLastCheck = now

	if state._InstanceCharacter ~= character then
		state._InstanceCharacter = character
		state._InstanceSeen = {}
	end
	local seen = state._InstanceSeen or {}
	state._InstanceSeen = seen

	local maxDescendants = math.clamp(math.floor(tonumber(cfg.MaxDescendants) or DEFAULTS.MaxDescendants), 1, 400)
	local minAge = math.max(tonumber(cfg.MinAgeSeconds) or DEFAULTS.MinAgeSeconds, 0.1)
	local inspected = 0
	-- Client-erzeugte Instanzen replizieren nicht zum Server: Jeder Mover, den der Server im Character sieht,
	-- wurde vom Spiel erzeugt. Die Prüfung ist daher nur aktiv, wenn das Spiel seine eigenen Mover über
	-- InstanceDetection:Authorize markiert (Modules.Instance.StrictMovers = true). Exploit-Bewegung durch
	-- lokale Mover erkennen Speed/Fly/Physics anhand der beobachteten Bewegung.
	local characterObjects = if cfg.StrictMovers == true then character:GetDescendants() else {}
	for _, object in ipairs(characterObjects) do
		inspected += 1
		if inspected > maxDescendants then
			break
		end
		if MOVER_CLASSES[object.ClassName] and not isAuthorized(object) then
			local record = seen[object]
			if not record then
				seen[object] = { Since = now }
			elseif now - record.Since >= minAge and now - (state._InstanceReport or 0) >= (tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval) then
				record.Since = now
				state._InstanceReport = now
				local enabledOk, enabled = pcall(function()
					return object.Enabled
				end)
				ctx.Report(player.UserId, "Instance", self._severity, 0.6, {
					Reason = "ClientBodyMover",
					Instance = object:GetFullName(),
					Class = object.ClassName,
					Enabled = enabledOk and enabled or nil,
				})
			end
		end
	end

	for object in pairs(seen) do
		if object.Parent == nil or not object:IsDescendantOf(character) then
			seen[object] = nil
		end
	end

	self:_scanWorkspace(ctx, state, player, root, character, cfg, now)
end

function InstanceDetection:Destroy()
	table.clear(self._trackedParts)
	self._trackedCount = 0
end

return InstanceDetection
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Jump", "ModuleScript", 470540773, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Jump
-- Infinite Jump: Hoehengewinn in der Luft ohne Bodenkontakt.
-- JumpPower/JumpHeight-Manipulation: beobachtete Sprunghoehe gegen erwartete Werte.

local Workspace = workspace

local Jump = {
	Name = "Jump",
	Category = "Jump",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

local function expectedJumpHeight(expected, gravity)
	if type(expected.JumpHeight) == "number" and expected.JumpHeight > 0 then
		return expected.JumpHeight
	end
	if type(expected.JumpPower) == "number" and expected.JumpPower > 0 and type(gravity) == "number" and gravity > 0 then
		return (expected.JumpPower * expected.JumpPower) / (2 * gravity)
	end
	return 7.2
end

function Jump:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Jump or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Jump
	self._severity = self._config.Severity or configSeverity or "Medium"
end

function Jump:OnCharacter(player, character)
end

function Jump:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end
	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end
	local hState = humanoid:GetState()
	if EXEMPT_STATES[hState] then
		return
	end

	local expected = state.ExpectedHumanoid or {}
	local gravity = Workspace.Gravity
	local expHeight = expectedJumpHeight(expected, gravity)
	local jumpTolerance = cfg.JumpHeightTolerance or 0.3
	local extraHeight = cfg.MaxExtraHeight or 1.5
	local landingLimit = expHeight * (1 + jumpTolerance) + 1
	local midAirLimit = expHeight * 2 + extraHeight

	local nowY = root.Position.Y
	local onGround = state.OnGround

	if onGround then
		if state._JumpWasInAir then
			-- Gerade gelandet: Ueberhoehte Sprunghoehe bei Rueckkehr auf Startniveau.
			local groundY = state._JumpGroundY or nowY
			local apex = state._JumpApexY or nowY
			local gained = apex - groundY
			if math.abs(nowY - groundY) <= 2.5 and gained > landingLimit then
				ctx.Report(player.UserId, "Jump", self._severity, 0.6, {
					Reason = "JumpPowerManipulation",
					GainedHeight = gained,
					Expected = expHeight,
				})
			end
		end
		state._JumpWasInAir = false
		state._JumpGroundY = nowY
		state._JumpApexY = nowY
	else
		if not state._JumpWasInAir then
			state._JumpWasInAir = true
			state._JumpGroundY = nowY
			state._JumpApexY = nowY
		end
		if nowY > (state._JumpApexY or nowY) then
			state._JumpApexY = nowY
		end
		local gained = nowY - (state._JumpGroundY or nowY)
		if gained > midAirLimit then
			ctx.Report(player.UserId, "Jump", self._severity, 0.65, {
				Reason = "InfiniteJump",
				GainedHeight = gained,
				Expected = expHeight,
			})
			state._JumpApexY = nowY
			state._JumpGroundY = nowY
		end
	end
end

return Jump
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Noclip", "ModuleScript", 3765536362, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Noclip
-- Raycast zwischen letzter und aktueller Position gegen kollidierende Geometrie.
-- Ausgenommen: Character selbst und Teile mit Tag „HeadcraftNoclipIgnore“.

local Workspace = workspace

local Noclip = {
	Name = "Noclip",
	Category = "Noclip",
}

local function isIgnoredPart(part, character)
	if part:IsDescendantOf(character) then
		return true
	end
	if part:HasTag("HeadcraftNoclipIgnore") then
		return true
	end
	return false
end

function Noclip:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Noclip or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Noclip
	self._severity = self._config.Severity or configSeverity or "High"
end

function Noclip:OnCharacter(player, character)
end

function Noclip:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end
	local character = state.Character
	local root = state.Root
	if not character or not root then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if state.Humanoid and state.Humanoid.SeatPart then
		return
	end

	local now = os.clock()
	local lastPos = state._NoclipLastPosition
	if not lastPos then
		state._NoclipLastPosition = root.Position
		state._NoclipLastTime = now
		return
	end

	local dir = root.Position - lastPos
	local dist = dir.Magnitude
	if dist <= 0.05 then
		state._NoclipLastTime = now
		return
	end
	if dist > (cfg.MaxCheckDistance or 14) then
		-- Zu weit für eine Geh-Prüfung; das Teleport-Modul ist zuständig.
		state._NoclipLastPosition = root.Position
		state._NoclipLastTime = now
		return
	end

	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude
	local result = Workspace:Raycast(lastPos, dir, params)

	if result then
		local part = result.Instance
		if not isIgnoredPart(part, character) then
			local solid = false
			if part:IsA("BasePart") then
				solid = part.CanCollide == true
			else
				solid = true -- Terrain ist immer kollidierend
			end
			if solid then
				local dirUnit = dir / dist
				local dot = math.abs(result.Normal:Dot(dirUnit))
				if dot < 0.55 then
					-- Seiten-Treffer (Wand). Kopfober-Treffer (Treppe/Aufzug) werden ignoriert.
					local confidence = math.clamp(0.5 + dist / 200, 0, 0.9)
					ctx.Report(player.UserId, "Noclip", self._severity, confidence, {
						Distance = dist,
						Hit = part:GetFullName(),
						Material = part:IsA("BasePart") and tostring(part.Material) or "Terrain",
					})
				end
			end
		end
	end

	state._NoclipLastPosition = root.Position
	state._NoclipLastTime = now
end

return Noclip
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Pattern", "ModuleScript", 2263205106, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Pattern
-- Statistische Auffälligkeit über Zeit: mehrere kleine, einzeln unauffällige
-- Verstöße aus unterschiedlichen Kategorien innerhalb eines Zeitfensters.
-- Die Quelle ist der Ringpuffer des DetectionManager; Pattern-Erkennungen und
-- Client-Indizien zählen nicht, damit keine Rückkopplung entsteht.
local Pattern = {
	Name = "Pattern",
	Category = "Pattern",
}

local DEFAULTS = {
	CheckInterval = 5,
	WindowSeconds = 90,
	Lookback = 200,
	MinViolations = 4,
	MinCategories = 2,
	MaxConfidence = 0.6,
	ReportInterval = 30,
}

function Pattern:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Pattern or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Pattern) or "Low"
end

function Pattern:OnCharacter(_player, _character)
	-- Zeitbasierte Auswertung; kein eigener Character-Zustand nötig.
end

function Pattern:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local nowClock = os.clock()
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 1)
	if nowClock - (state._PatternLastCheck or 0) < interval then
		return
	end
	state._PatternLastCheck = nowClock
	if nowClock - (state._PatternLastReport or 0) < math.max(tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval, 5) then
		return
	end

	local framework = ctx.Framework
	if not framework or type(framework.TryGetService) ~= "function" then
		return
	end
	local ok, manager = pcall(function()
		return framework:TryGetService("DetectionManager")
	end)
	if not ok or not manager or type(manager.GetRecent) ~= "function" then
		return
	end

	local lookback = math.clamp(math.floor(tonumber(cfg.Lookback) or DEFAULTS.Lookback), 10, 1000)
	local okList, list = pcall(function()
		return manager:GetRecent(lookback, player.UserId)
	end)
	if not okList or type(list) ~= "table" then
		return
	end

	local now = workspace:GetServerTimeNow()
	local window = math.max(tonumber(cfg.WindowSeconds) or DEFAULTS.WindowSeconds, 10)
	local maxConfidence = math.clamp(tonumber(cfg.MaxConfidence) or DEFAULTS.MaxConfidence, 0, 1)

	local count = 0
	local categories = {}
	for _, detection in ipairs(list) do
		if type(detection) == "table" and type(detection.Timestamp) == "number" then
			if detection.Category ~= "Pattern" and detection.Category ~= "ClientReport" then
				if now - detection.Timestamp >= 0 and now - detection.Timestamp <= window then
					local confidence = tonumber(detection.Confidence) or 1
					if confidence <= maxConfidence then
						count += 1
						categories[detection.Category] = (categories[detection.Category] or 0) + 1
					end
				end
			end
		end
	end

	local distinct = 0
	local top = {}
	for category, amount in pairs(categories) do
		distinct += 1
		table.insert(top, { Category = category, Count = amount })
		if #top > 32 then
			break
		end
	end
	table.sort(top, function(a, b)
		return a.Count > b.Count
	end)

	if count < math.clamp(math.floor(tonumber(cfg.MinViolations) or DEFAULTS.MinViolations), 2, 100)
		or distinct < math.clamp(math.floor(tonumber(cfg.MinCategories) or DEFAULTS.MinCategories), 1, 12) then
		return
	end

	state._PatternLastReport = nowClock
	ctx.Report(player.UserId, "Pattern", self._severity, 0.45, {
		WindowSeconds = window,
		Violations = count,
		Categories = distinct,
		Top = top,
	})
end

return Pattern
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Physics", "ModuleScript", 1503803368, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Physics
-- Wertet serverseitig beobachtbare Physik-Zustände aus: unplausible
-- Assembly-Geschwindigkeiten, Fling-Spitzen und missbrauchte Netzwerk-Ownership
-- an ungesicherten Teilen in der Nähe des Characters. Vom Client gesendete Werte
-- werden nicht verwendet; Ausnahmen laufen über MovementExceptions.
local Workspace = workspace

local Physics = {
	Name = "Physics",
	Category = "Physics",
}

local DEFAULTS = {
	MaxLinearSpeed = 120,
	MaxAngularSpeed = 25,
	SpeedSamples = 3,
	FlingDelta = 140,
	MinFlingSpeed = 60,
	NetworkRadius = 28,
	NetworkMaxParts = 8,
	NetworkMaxSpeed = 90,
	ScanInterval = 1,
	ReportInterval = 1.5,
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Swimming] = true,
}

local function isSecured(part)
	if part:HasTag("HeadcraftNoclipIgnore") or part:HasTag("HeadcraftNetworkOwnerAllowed") then
		return true
	end
	if part:GetAttribute("HeadcraftServerOwned") == true or part:GetAttribute("HeadcraftServerInstance") == true then
		return true
	end
	return false
end

function Physics:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Physics or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Physics) or "High"
end

function Physics:OnCharacter(_player, _character)
	-- Der Zustand liegt im DetectionManager; Samples werden im Heartbeat erneuert.
end

function Physics:_scanNetworkOwnership(ctx, state, player, root, character, cfg, now)
	local radius = math.clamp(tonumber(cfg.NetworkRadius) or DEFAULTS.NetworkRadius, 4, 80)
	local maxParts = math.clamp(math.floor(tonumber(cfg.NetworkMaxParts) or DEFAULTS.NetworkMaxParts), 1, 32)
	local maxSpeed = math.max(tonumber(cfg.NetworkMaxSpeed) or DEFAULTS.NetworkMaxSpeed, 1)

	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude

	local ok, parts = pcall(function()
		return Workspace:GetPartBoundsInRadius(root.Position, radius, params)
	end)
	if not ok or type(parts) ~= "table" then
		return
	end

	local checked = 0
	for _, part in ipairs(parts) do
		if checked >= maxParts then
			break
		end
		if part:IsA("BasePart") and not part.Anchored and not part:IsDescendantOf(character) then
			checked += 1
			if not isSecured(part) then
				local ownerOk, owner = pcall(function()
					return part:GetNetworkOwner()
				end)
				if ownerOk and owner == player then
					local speedOk, speed = pcall(function()
						return part.AssemblyLinearVelocity.Magnitude
					end)
					if speedOk and type(speed) == "number" and speed > maxSpeed then
						local last = state._PhysicsNetworkReport or 0
						if now - last >= (tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval) then
							state._PhysicsNetworkReport = now
							ctx.Report(player.UserId, "Physics", self._severity, 0.65, {
								Reason = "NetworkOwnership",
								Part = part:GetFullName(),
								Speed = speed,
								Limit = maxSpeed,
							})
						end
						return
					end
				end
			end
		end
	end
end

function Physics:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end

	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not root:IsA("BasePart") or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end
	local hState = humanoid:GetState()
	if EXEMPT_STATES[hState] then
		return
	end

	local now = os.clock()
	local reportInterval = math.max(tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval, 0.2)

	local velocity = root.AssemblyLinearVelocity
	if state.OnGround and state.GroundPart and state.GroundPart:IsA("BasePart") then
		velocity = velocity - state.GroundPart.AssemblyLinearVelocity
	end
	local speed = velocity.Magnitude
	local angular = root.AssemblyAngularVelocity.Magnitude

	local expectedSpeed = 16
	if state.ExpectedHumanoid and type(state.ExpectedHumanoid.WalkSpeed) == "number" then
		expectedSpeed = state.ExpectedHumanoid.WalkSpeed
	end
	expectedSpeed = math.max(expectedSpeed, 0.1)

	local maxLinear = math.max(tonumber(cfg.MaxLinearSpeed) or DEFAULTS.MaxLinearSpeed, expectedSpeed * 3)
	local maxAngular = math.max(tonumber(cfg.MaxAngularSpeed) or DEFAULTS.MaxAngularSpeed, 1)

	if speed > maxLinear or angular > maxAngular then
		state._PhysicsSpeedSamples = (state._PhysicsSpeedSamples or 0) + 1
	else
		state._PhysicsSpeedSamples = 0
	end

	local needSamples = math.clamp(math.floor(tonumber(cfg.SpeedSamples) or DEFAULTS.SpeedSamples), 1, 20)
	if state._PhysicsSpeedSamples >= needSamples and now - (state._PhysicsReport or 0) >= reportInterval then
		state._PhysicsReport = now
		state._PhysicsSpeedSamples = 0
		ctx.Report(player.UserId, "Physics", self._severity, 0.6, {
			Reason = "ExcessiveVelocity",
			Speed = speed,
			AngularSpeed = angular,
			MaxLinear = maxLinear,
			MaxAngular = maxAngular,
		})
	end

	local previous = state._PhysicsLastVelocity
	if previous then
		local delta = (velocity - previous).Magnitude
		local flingDelta = math.max(tonumber(cfg.FlingDelta) or DEFAULTS.FlingDelta, 1)
		local minFling = math.max(tonumber(cfg.MinFlingSpeed) or DEFAULTS.MinFlingSpeed, 1)
		if delta > flingDelta and speed > minFling and now - (state._PhysicsFlingReport or 0) >= reportInterval then
			state._PhysicsFlingReport = now
			ctx.Report(player.UserId, "Physics", self._severity, 0.75, {
				Reason = "Fling",
				Delta = delta,
				Speed = speed,
				Ping = state.Ping,
			})
		end
	end
	state._PhysicsLastVelocity = velocity

	local scanInterval = math.max(tonumber(cfg.ScanInterval) or DEFAULTS.ScanInterval, 0.25)
	if now - (state._PhysicsLastScan or 0) >= scanInterval then
		state._PhysicsLastScan = now
		self:_scanNetworkOwnership(ctx, state, player, root, character, cfg, now)
	end
end

return Physics
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Remote", "ModuleScript", 1526615636, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Remote
-- Beobachtet zwei Quellen: (1) SecurityAlert-Events des RemoteService bei
-- Ratenlimit-/Validierungsverstößen und (2) explizit registrierte Spiel-Remotes
-- über WatchRemote. Einzelmeldungen sind Indizien, erst die Häufung zählt.
-- Die Headcraft-eigenen Remotes werden nicht überschrieben.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Headcraft"):WaitForChild("Shared")
local RateLimiter = require(Shared:WaitForChild("Utilities"):WaitForChild("RateLimiter"))
local Util = require(Shared:WaitForChild("Utilities"):WaitForChild("Util"))

local Remote = {
	Name = "Remote",
	Category = "Remote",
}

local DEFAULTS = {
	AlertWindow = 10,
	AlertThreshold = 3,
	ReportInterval = 2,
	MaxArgs = 32,
	MaxAlerts = 200,
	RateLimit = { Limit = 30, Window = 10 },
}

local ALERT_KINDS = {
	RemoteAbuse = true,
	InvalidRemoteArguments = true,
	RemoteInvalidArguments = true,
}

function Remote:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Remote or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Remote) or "Medium"
	self._alerts = {}
	self._watched = {}
	self._eventConnection = nil
	self._lastPrune = 0

	self._removeConnection = Players.PlayerRemoving:Connect(function(player)
		self._alerts[player.UserId] = nil
	end)
end

function Remote:_report(userId, kind, count, metadata)
	local now = os.clock()
	local entry = self._alerts[userId]
	if not entry then
		entry = { Count = 0, First = now, Last = now, Reported = 0 }
		self._alerts[userId] = entry
	end
	entry.Count += 1
	entry.Last = now

	local window = math.max(tonumber(self._config.AlertWindow) or DEFAULTS.AlertWindow, 1)
	if now - entry.First > window then
		entry.Count = 1
		entry.First = now
	end

	local threshold = math.clamp(math.floor(tonumber(self._config.AlertThreshold) or DEFAULTS.AlertThreshold), 1, 50)
	if entry.Count < threshold then
		return
	end
	if now - entry.Reported < (tonumber(self._config.ReportInterval) or DEFAULTS.ReportInterval) then
		return
	end
	local events = count or entry.Count
	entry.Reported = now
	entry.Count = 0
	entry.First = now

	local info = {
		Reason = kind or "RemoteAbuse",
		Events = events,
		WindowSeconds = window,
		Threshold = threshold,
	}
	if type(metadata) == "table" then
		for key, value in pairs(metadata) do
			info[key] = value
		end
	end
	self._ctx.Report(userId, "Remote", self._severity, 0.65, info)
end

-- Wird von EventService ("SecurityAlert") und von Spielcode genutzt.
function Remote:ReportAbuse(playerOrUserId, kind, metadata)
	local userId
	if type(playerOrUserId) == "number" then
		userId = playerOrUserId
	elseif typeof(playerOrUserId) == "Instance" and playerOrUserId:IsA("Player") then
		userId = playerOrUserId.UserId
	end
	if type(userId) ~= "number" then
		return false
	end
	if type(kind) ~= "string" or not ALERT_KINDS[kind] then
		kind = "RemoteAbuse"
	end
	self:_report(userId, kind, nil, metadata)
	return true
end

function Remote:_onAlert(payload)
	if type(payload) ~= "table" then
		return
	end
	local kind = payload.kind
	if type(kind) ~= "string" or not ALERT_KINDS[kind] then
		return
	end
	local userId = tonumber(payload.userId)
	if not userId or userId < 1 then
		return
	end
	self:_report(userId, kind, nil, { Detail = tostring(payload.message or ""):sub(1, 200) })
end

function Remote:OnHeartbeat(_ctx, _state, _dt)
	if self._config.Enabled == false then
		return
	end
	local now = os.clock()
	if now - self._lastPrune >= 5 then
		self._lastPrune = now
		for userId, entry in pairs(self._alerts) do
			if now - entry.Last > 60 then
				self._alerts[userId] = nil
			end
		end
		local limit = math.clamp(math.floor(tonumber(self._config.MaxAlerts) or DEFAULTS.MaxAlerts), 10, 1000)
		while true do
			local count = 0
			for _ in pairs(self._alerts) do
				count += 1
			end
			if count <= limit then
				break
			end
			for userId in pairs(self._alerts) do
				self._alerts[userId] = nil
				break
			end
		end
	end
	if self._eventConnection then
		return
	end
	local framework = self._ctx.Framework
	if not framework or type(framework.TryGetService) ~= "function" then
		return
	end
	local ok, eventService = pcall(function()
		return framework:TryGetService("EventService")
	end)
	if not ok or not eventService or type(eventService.Connect) ~= "function" then
		return
	end
	self._eventConnection = eventService:Connect("SecurityAlert", function(payload)
		self:_onAlert(payload)
	end)
end

function Remote:_inspect(player, remote, entry, args)
	local userId = player and player.UserId or nil
	if type(userId) ~= "number" then
		return false
	end

	if not entry.Limiter:Check(userId) then
		self._ctx.Report(userId, "Remote", self._severity, 0.7, {
			Reason = "RateLimit",
			Remote = remote:GetFullName(),
			Limit = entry.Limit,
			Window = entry.Window,
		})
		return false
	end

	local maxArgs = math.clamp(math.floor(tonumber(entry.MaxArgs) or DEFAULTS.MaxArgs), 0, DEFAULTS.MaxArgs)
	if #args > maxArgs then
		self._ctx.Report(userId, "Remote", self._severity, 0.6, {
			Reason = "TooManyArguments",
			Remote = remote:GetFullName(),
			Given = #args,
			Max = maxArgs,
		})
		return false
	end

	for index, arg in ipairs(args) do
		local field = entry.Schema[tostring(index)] or entry.Schema[index]
		if type(field) == "table" then
			local valid, err = Util.validate(arg, field)
			if not valid then
				self._ctx.Report(userId, "Remote", self._severity, 0.55, {
					Reason = "InvalidRemoteArguments",
					Remote = remote:GetFullName(),
					Argument = index,
					Error = tostring(err or "ungültig"):sub(1, 200),
				})
				return false
			end
		end
	end
	return true
end

-- Optional: Spiel-Remotes überwachen. Schema: { MaxArgs = n, [1] = {type="string", max=500}, ... }.
-- rateLimit: { Limit = 30, Window = 10 }. Bereits gesetzte OnServerInvoke-Handler
-- werden ausgeführt, aber nur bei gültigen Argumenten (Passthrough schaltet das ab).
function Remote:WatchRemote(remote, schema, rateLimit)
	if typeof(remote) ~= "Instance" or not (remote:IsA("RemoteEvent") or remote:IsA("RemoteFunction")) then
		return false, "remote muss ein RemoteEvent oder RemoteFunction sein"
	end
	if self._watched[remote] then
		return false, "Remote wird bereits beobachtet"
	end

	local rate = type(rateLimit) == "table" and rateLimit or {}
	local limit = math.clamp(math.floor(tonumber(rate.Limit) or DEFAULTS.RateLimit.Limit), 1, 1000)
	local window = math.max(tonumber(rate.Window) or DEFAULTS.RateLimit.Window, 1)
	local entry = {
		Schema = type(schema) == "table" and schema or {},
		MaxArgs = type(schema) == "table" and tonumber(schema.MaxArgs) or nil,
		Limiter = RateLimiter.new(limit, window),
		Limit = limit,
		Window = window,
		Connections = {},
		PreviousInvoke = nil,
		Passthrough = rate.Passthrough == true,
	}

	if remote:IsA("RemoteEvent") then
		table.insert(entry.Connections, remote.OnServerEvent:Connect(function(player, ...)
			self:_inspect(player, remote, entry, { ... })
		end))
	else
		entry.PreviousInvoke = remote.OnServerInvoke
		entry.Handler = function(player, ...)
			local allowed = self:_inspect(player, remote, entry, { ... })
			if not allowed and not entry.Passthrough then
				return nil
			end
			if type(entry.PreviousInvoke) == "function" then
				return entry.PreviousInvoke(player, ...)
			end
			return nil
		end
		remote.OnServerInvoke = entry.Handler
	end

	self._watched[remote] = entry
	return true
end

function Remote:StopWatching(remote)
	local entry = self._watched[remote]
	if not entry then
		return false
	end
	for _, connection in ipairs(entry.Connections) do
		connection:Disconnect()
	end
	if remote:IsA("RemoteFunction") and remote.OnServerInvoke == entry.Handler then
		remote.OnServerInvoke = entry.PreviousInvoke
	end
	self._watched[remote] = nil
	return true
end

function Remote:Destroy()
	if self._eventConnection then
		self._eventConnection:Disconnect()
		self._eventConnection = nil
	end
	if self._removeConnection then
		self._removeConnection:Disconnect()
		self._removeConnection = nil
	end
	for remote, entry in pairs(self._watched) do
		for _, connection in ipairs(entry.Connections) do
			connection:Disconnect()
		end
		if remote:IsA("RemoteFunction") and remote.OnServerInvoke == entry.Handler then
			remote.OnServerInvoke = entry.PreviousInvoke
		end
	end
	table.clear(self._watched)
	table.clear(self._alerts)
end

return Remote
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Speed", "ModuleScript", 2795323899, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Speed
-- Prueft horizontale Distanz pro Zeit gegen den erlaubten WalkSpeed plus Toleranz.
-- Die Erlaubnis kommt vom Server (ExpectedHumanoid / Defaults), nicht vom Client.

local Workspace = workspace

local Speed = {
	Name = "Speed",
	Category = "Speed",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
}

function Speed:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Speed or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Speed
	self._severity = self._config.Severity or configSeverity or "Medium"
end

function Speed:OnCharacter(player, character)
	-- Kein pro-Character-Zustand noetig; der State im DetectionManager traegt die Positionen.
end

function Speed:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end
	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end
	local hState = humanoid:GetState()
	if EXEMPT_STATES[hState] then
		return
	end
	if not state.LastPosition or not state.LastTime then
		return
	end

	local now = os.clock()
	local dtReal = now - state.LastTime
	if dtReal <= 0 or dtReal > 2 then
		return
	end

	local pos = root.Position
	local dist = (pos - state.LastPosition).Magnitude

	-- Geschwindigkeit relativ zum Boden (Plattformen/Fahrzeuge werden abgezogen)
	local vel = root.AssemblyLinearVelocity
	if state.GroundPart and state.GroundPart:IsA("BasePart") then
		vel = vel - state.GroundPart.AssemblyLinearVelocity
	end
	local horizontal = Vector3.new(vel.X, 0, vel.Z).Magnitude

	local expected = 16
	if state.ExpectedHumanoid and type(state.ExpectedHumanoid.WalkSpeed) == "number" then
		expected = state.ExpectedHumanoid.WalkSpeed
	end
	expected = math.max(expected, 0.1)

	local tolerance = (cfg.ToleranceStuds or 6) + expected * (cfg.ToleranceFactor or 0.12)
	local ping = type(state.Ping) == "number" and state.Ping or 0
	local pingStuds = expected * math.clamp(ping, 0, 1)
	local allowedPerTick = expected * dtReal + tolerance + pingStuds
	local maxSpeed = cfg.MaxSpeedStuds or 120

	local violated = false
	local info = {}

	if horizontal > maxSpeed then
		violated = true
		info.Reason = "MaxSpeed"
		info.ObservedSpeed = horizontal
		info.Limit = maxSpeed
	elseif dist > allowedPerTick and dist > 1 then
		violated = true
		info.Reason = "Speed"
		info.Distance = dist
		info.Allowed = allowedPerTick
		info.WalkSpeed = expected
		info.Ping = ping
	end

	if not violated then
		return
	end

	local confidence = math.clamp((self._ctx.Config.ConfidenceBase or 0.5), 0, (self._ctx.Config.ConfidenceMax or 0.95))
	ctx.Report(player.UserId, "Speed", self._severity, confidence, info)
end

return Speed
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Teleport", "ModuleScript", 759665081, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Teleport
-- Sprung > X Studs in einem Sample ohne MovementException.

local Teleport = {
	Name = "Teleport",
	Category = "Teleport",
}

function Teleport:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Teleport or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Teleport
	self._severity = self._config.Severity or configSeverity or "High"
end

function Teleport:OnCharacter(player, character)
end

function Teleport:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player, "Teleport") then
		return
	end
	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end
	if not state.LastPosition or not state.LastTime then
		return
	end

	local now = os.clock()
	local dtReal = now - state.LastTime
	if dtReal <= 0 then
		return
	end

	local dist = (root.Position - state.LastPosition).Magnitude
	local maxStuds = cfg.MaxStuds or 70
	if dist > maxStuds then
		local confidence = math.clamp(0.7 + (dist - maxStuds) / 300, 0, 0.99)
		ctx.Report(player.UserId, "Teleport", self._severity, confidence, {
			Distance = dist,
			Dt = dtReal,
			MaxStuds = maxStuds,
		})
	end
end

return Teleport
]=])
add("ServerScriptService/Headcraft/AntiCheat/Detections/Tool", "ModuleScript", 2342457020, [=[
--!strict
-- Headcraft AntiCheat — Detektion: Tool
-- Erkennt Tools im Character oder Backpack, die nicht vom Server vergeben wurden.
-- Der Server tagt vergebene Tools (Attribut/Tag) und kann Namen zusätzlich über
-- DetectionManager:AllowTool freigeben. Geprüft wird nur der Observed-Zustand.
local Players = game:GetService("Players")

local Tool = {
	Name = "Tool",
	Category = "Tool",
}

local SERVER_ATTRIBUTE = "HeadcraftServerTool"
local OWNER_ATTRIBUTE = "HeadcraftServerToolOwner"
local SERVER_TAG = "HeadcraftServerTool"

local DEFAULTS = {
	CheckInterval = 1,
	MinAgeSeconds = 1.5,
	MaxTools = 32,
}

function Tool:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Tool or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Tool) or "Medium"
	self._granted = {}
	self._removeConnection = Players.PlayerRemoving:Connect(function(player)
		self._granted[player.UserId] = nil
	end)
end

-- Vergibt ein Tool serverseitig: wird getaggt und der Name freigeschaltet.
function Tool:Grant(player, tool)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false, "ungültiger Spieler"
	end
	if typeof(tool) ~= "Instance" or not tool:IsA("Tool") then
		return false, "ungültiges Tool"
	end
	local ok = pcall(function()
		tool:SetAttribute(SERVER_ATTRIBUTE, true)
		tool:SetAttribute(OWNER_ATTRIBUTE, player.UserId)
	end)
	if not ok then
		return false, "Tool konnte nicht getaggt werden"
	end
	self:_allowName(player.UserId, tool.Name)
	return true
end

function Tool:Allow(player, toolName)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false
	end
	if type(toolName) ~= "string" or #toolName == 0 or #toolName > 200 then
		return false
	end
	self:_allowName(player.UserId, toolName)
	return true
end

function Tool:_allowName(userId, toolName)
	self._granted[userId] = self._granted[userId] or {}
	self._granted[userId][toolName] = true
	local framework = self._ctx.Framework
	if framework and type(framework.TryGetService) == "function" then
		local ok, manager = pcall(function()
			return framework:TryGetService("DetectionManager")
		end)
		if ok and manager and type(manager.AllowTool) == "function" then
			pcall(function()
				manager:AllowTool(self._ctx.Players and self._ctx.Players:GetPlayerByUserId(userId), toolName)
			end)
		end
	end
end

function Tool:_isAuthorized(tool, player)
	if tool:GetAttribute(SERVER_ATTRIBUTE) == true then
		return true
	end
	if tool:GetAttribute(OWNER_ATTRIBUTE) == player.UserId then
		return true
	end
	if tool:HasTag(SERVER_TAG) then
		return true
	end
	local granted = self._granted[player.UserId]
	if granted and granted[tool.Name] == true then
		return true
	end
	local names = self._config.AllowedNames
	if type(names) == "table" and names[tool.Name] == true then
		return true
	end
	return false
end

function Tool:OnCharacter(_player, _character)
	-- Pro-Character-Cache liegt im State und wird beim Wechsel zurückgesetzt.
end

function Tool:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	-- Opt-in: Clients können keine Tools erzeugen, die zum Server replizieren. Jedes Tool, das der Server
	-- sieht, stammt also vom Spiel (StarterPack, Shop, Pickup). Sinnvoll ist die Prüfung nur, wenn das
	-- Spiel alle Vergaben über Tool:Grant / DetectionManager:AllowTool meldet → Modules.Tool.Strict = true.
	if cfg.Enabled == false or cfg.Strict ~= true then
		return
	end

	local player = state.Player
	local character = state.Character
	local backpack = player.Backpack
	if not character or not backpack then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local now = os.clock()
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 0.25)
	if now - (state._ToolLastCheck or 0) < interval then
		return
	end
	state._ToolLastCheck = now

	if state._ToolCharacter ~= character then
		state._ToolCharacter = character
		state._ToolSeen = {}
	end
	local seen = state._ToolSeen or {}
	state._ToolSeen = seen

	local maxTools = math.clamp(math.floor(tonumber(cfg.MaxTools) or DEFAULTS.MaxTools), 1, 128)
	local minAge = math.max(tonumber(cfg.MinAgeSeconds) or DEFAULTS.MinAgeSeconds, 0.1)
	local checked = 0

	local function examine(container, location)
		for _, child in ipairs(container:GetChildren()) do
			if checked >= maxTools then
				return
			end
			if child:IsA("Tool") then
				checked += 1
				if self:_isAuthorized(child, player) then
					seen[child] = nil
				else
					local record = seen[child]
					if not record then
						seen[child] = { Since = now }
					elseif now - record.Since >= minAge then
						record.Since = now
						ctx.Report(player.UserId, "Tool", self._severity, 0.5, {
							Reason = "UnauthorizedTool",
							Tool = child.Name,
							Class = child.ClassName,
							Location = location,
						})
					end
				end
			end
		end
	end

	examine(character, "Character")
	examine(backpack, "Backpack")

	for tool in pairs(seen) do
		if tool.Parent ~= character and tool.Parent ~= backpack then
			seen[tool] = nil
		end
	end
end

function Tool:Destroy()
	if self._removeConnection then
		self._removeConnection:Disconnect()
		self._removeConnection = nil
	end
	table.clear(self._granted)
end

return Tool
]=])
add("ServerScriptService/Headcraft/AntiCheat/MovementExceptions", "ModuleScript", 2178902863, [=[
--!nonstrict
-- Legitime Bewegungsänderungen werden ausschließlich serverseitig registriert.
local Players = game:GetService("Players")

local MovementExceptions = {
	Name = "MovementExceptions",
	Dependencies = {},
}

local VALID_KINDS = { Teleport = true, Launch = true, Vehicle = true, Knockback = true, Custom = true }

function MovementExceptions:Init(framework)
	self._framework = framework
	self._entries = {}
	self._connections = {}
	self._connections.playerRemoving = Players.PlayerRemoving:Connect(function(player)
		self._entries[player] = nil
	end)
end

function MovementExceptions:Grant(player, kind, seconds, data)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false, "Ungültiger Spieler"
	end
	if not VALID_KINDS[kind] then
		return false, "Ungültige Ausnahmeart"
	end
	if type(seconds) ~= "number" or seconds <= 0 or seconds > 120 then
		return false, "Ungültige Dauer"
	end
	local expiresAt = os.clock() + seconds
	local entries = self._entries[player] or {}
	entries[kind] = { expiresAt = expiresAt, data = data }
	self._entries[player] = entries
	local character = player.Character
	if character then
		character:SetAttribute("HeadcraftMovementException", expiresAt)
	end
	return true
end

function MovementExceptions:IsExempt(player, kind)
	if not (typeof(player) == "Instance" and player:IsA("Player")) then
		return false
	end
	local now = os.clock()
	local character = player.Character
	if character then
		local attribute = character:GetAttribute("HeadcraftMovementException")
		if type(attribute) == "number" and attribute > now then
			return true
		end
	end
	local entries = self._entries[player]
	if not entries then
		return false
	end
	local found = false
	for entryKind, entry in entries do
		if entry.expiresAt <= now then
			entries[entryKind] = nil
		elseif kind == nil or kind == entryKind then
			found = true
		end
	end
	return found
end

function MovementExceptions:Teleport(player, cframe)
	if not (typeof(player) == "Instance" and player:IsA("Player")) or typeof(cframe) ~= "CFrame" then
		return false, "Ungültige Teleportdaten"
	end
	local character = player.Character
	if not character then
		return false, "Kein Character vorhanden"
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return false, "Kein HumanoidRootPart vorhanden"
	end
	self:Grant(player, "Teleport", 2, { destination = cframe.Position })
	root.CFrame = cframe
	return true
end

function MovementExceptions:Destroy()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._entries)
end

return MovementExceptions
]=])
add("ServerScriptService/Headcraft/AntiCheat/RiskManager", "ModuleScript", 1784179281, [=[
--!nonstrict
local Players = game:GetService("Players")

local RiskManager = {
	Name = "RiskManager",
	Dependencies = {},
}

local SEVERITY_SCORES = {
	Information = 1,
	Low = 3,
	Medium = 8,
	High = 18,
	Critical = 40,
}

function RiskManager:Init(framework)
	self._framework = framework
	self._scores = {}
	self._actionTimes = {}
	self._connections = {
		Players.PlayerRemoving:Connect(function(player)
			self._scores[player.UserId] = nil
			self._actionTimes[player.UserId] = nil
		end),
	}
end

function RiskManager:_decay(entry)
	local now = os.clock()
	local elapsedMinutes = math.max(0, now - entry.updatedAt) / 60
	local antiCheat = self._framework.Config.AntiCheat or {}
	local decay = tonumber(antiCheat.RiskDecayPerMinute) or 2
	entry.score = math.max(0, entry.score - elapsedMinutes * decay)
	entry.updatedAt = now
	return entry.score
end

function RiskManager:Add(userId, score)
	if type(userId) ~= "number" or type(score) ~= "number" or score <= 0 then
		return self:Get(userId)
	end
	local entry = self._scores[userId] or { score = 0, updatedAt = os.clock() }
	self:_decay(entry)
	entry.score = math.clamp(entry.score + score, 0, 10000)
	entry.updatedAt = os.clock()
	self._scores[userId] = entry
	return entry.score
end

function RiskManager:Get(userId)
	local entry = self._scores[userId]
	if not entry then
		return 0
	end
	return self:_decay(entry)
end

function RiskManager:Set(userId, score)
	if type(userId) ~= "number" or type(score) ~= "number" then
		return false
	end
	self._scores[userId] = { score = math.clamp(score, 0, 10000), updatedAt = os.clock() }
	return true
end

function RiskManager:Reset(userId)
	self._scores[userId] = nil
	self._actionTimes[userId] = nil
	return true
end

function RiskManager:GetAll()
	local result = {}
	for userId in self._scores do
		result[userId] = self:Get(userId)
	end
	return result
end

function RiskManager:ScoreFor(severity, confidence)
	return (SEVERITY_SCORES[severity] or 1) * math.clamp(tonumber(confidence) or 0, 0, 1)
end

function RiskManager:Evaluate(userId, detection, whitelisted)
	if whitelisted then
		return
	end
	local antiCheat = self._framework.Config.AntiCheat or {}
	if antiCheat.DetectionMode ~= "Enforce" or antiCheat.AutomaticActions ~= true then
		return
	end
	local thresholds = antiCheat.Thresholds or {}
	local actions = antiCheat.Actions or {}
	local score = self:Get(userId)
	local ordered = { "Ban", "TempBan", "Kick", "Warn", "NotifyAdmin", "Log" }
	for _, action in ordered do
		local threshold = tonumber(thresholds[action])
		if threshold and score >= threshold then
			self:_performAction(userId, action, detection, actions[action])
			break
		end
	end
end

function RiskManager:_performAction(userId, action, detection, actionConfig)
	local cooldown = type(actionConfig) == "table" and tonumber(actionConfig.CooldownSeconds) or 60
	cooldown = math.clamp(cooldown or 60, 5, 3600)
	local key = `{userId}:{action}`
	local now = os.clock()
	if (self._actionTimes[key] or 0) + cooldown > now then
		return
	end
	self._actionTimes[key] = now
	local reason = `AntiCheat: {detection.Category} erkannt`
	if action == "NotifyAdmin" then
		local remote = self._framework:TryGetService("RemoteService")
		if remote then remote:PushToPermission("AntiCheat.ViewDetections", "Detection", detection) end
	elseif action == "Warn" then
		local service = self._framework:TryGetService("WarnService")
		if service then service:Warn(0, userId, reason, "AntiCheat") end
	elseif action == "Kick" then
		local service = self._framework:TryGetService("KickService")
		if service then service:Kick(0, userId, reason, "AntiCheat") end
	elseif action == "TempBan" or action == "Ban" then
		local service = self._framework:TryGetService("BanService")
		if service then
			local duration = if action == "TempBan" then (type(actionConfig) == "table" and tonumber(actionConfig.DurationSeconds) or 86400) else nil
			service:Ban(0, userId, reason, duration, "AntiCheat")
		end
	end
end

function RiskManager:Destroy()
	for _, connection in self._connections do connection:Disconnect() end
	table.clear(self._connections)
	table.clear(self._scores)
	table.clear(self._actionTimes)
end

return RiskManager
]=])
add("ServerScriptService/Headcraft/Backend/APIClient", "ModuleScript", 312065625, [=[
--!strict
-- Technische HTTP-Schicht zum Headcraft-Backend (hc-api, /api/roblox/v1).
-- Zuständig nur für URL, Header-Authentifizierung, Signatur, JSON, Retry, Circuit-Breaker und lokales
-- Rate-Limit – keine fachlichen Entscheidungen.
--
-- Authentifizierung je Request (siehe docs/BACKENDS_AND_HMAC_SCHEMA.md §3.3):
--   X-Project-Id, X-Api-Key, X-Timestamp (Unix-Sekunden), X-Nonce (≥ 12 Zeichen, pro Versuch neu),
--   optional X-Signature (HMAC-SHA256), Idempotency-Key für Schreibzugriffe (über Retries stabil).
-- Der API-Key kommt als Roblox-Secret-Objekt aus Authentication und wird nie gelesen oder geloggt.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RateLimiter = require(ReplicatedStorage.Headcraft.Shared.Utilities.RateLimiter)
local Crypto = require(script.Parent.Crypto)

local APIClient = {
	Name = "APIClient",
	Dependencies = {},
}

local framework: any
local rateLimiter: any = RateLimiter.new(400, 60) -- Roblox erlaubt 500 HTTP-Requests pro Minute und Server

local baseURL = "https://api.headcraft.cloud/roblox/v1"
local signaturePathPrefix = "/api/roblox/v1" -- Pfad, den hc-api intern sieht (für X-Signature)
local consecutiveFailures = 0
local circuitOpenUntil = 0
local probePending = false
local inFlight = 0
local lastSuccess = 0
local lastError: string? = nil
local lastErrorCode: string? = nil
local lastLatencyMs = 0
local totalRequests = 0
local running = true

local ALLOWED_METHODS: { [string]: boolean } = { GET = true, POST = true, PATCH = true, PUT = true, DELETE = true }
local WRITE_METHODS: { [string]: boolean } = { POST = true, PATCH = true, PUT = true, DELETE = true }
local RETRYABLE_STATUS: { [number]: boolean } = { [408] = true, [429] = true, [500] = true, [502] = true, [503] = true, [504] = true }
local CIRCUIT_FAILURES = 5
local CIRCUIT_OPEN_SECONDS = 60

local function clampNumber(value: any, fallback: number, minimum: number, maximum: number): number
	local number = tonumber(value)
	if number == nil or number ~= number or math.abs(number) == math.huge then
		return fallback
	end
	return math.clamp(number, minimum, maximum)
end

local function truncate(value: any, limit: number): string
	local text = value == nil and "" or tostring(value)
	if #text <= limit then
		return text
	end
	return string.sub(text, 1, math.max(0, limit - 1)) .. "…"
end

local function httpEnabled(): boolean
	local ok, enabled = pcall(function()
		return HttpService.HttpEnabled
	end)
	return ok and enabled == true
end

local function newNonce(): string
	return (string.gsub(HttpService:GenerateGUID(false), "-", ""))
end

local function validPath(path: any): boolean
	return type(path) == "string" and path ~= "" and #path <= 512 and string.sub(path, 1, 1) == "/"
		and not string.find(path, "%c") and not string.find(path, "..", 1, true)
end

-- RequestAsync in eigenem Thread mit hartem Timeout: Ein hängender Endpunkt blockiert nie den Server.
local function requestWithTimeout(options: any, timeout: number): (boolean, any)
	local thread = coroutine.running()
	local settled = false
	local function finish(ok: boolean, value: any)
		if settled then
			return
		end
		settled = true
		if coroutine.status(thread) == "suspended" then
			task.spawn(thread, ok, value)
		end
	end
	task.spawn(function()
		local ok, response = pcall(function()
			return HttpService:RequestAsync(options)
		end)
		finish(ok, response)
	end)
	task.delay(timeout, function()
		finish(false, "Timeout nach " .. tostring(timeout) .. " Sekunden")
	end)
	return coroutine.yield()
end

local function decodeBody(body: any): any
	if type(body) ~= "string" or body == "" then
		return {}
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(body)
	end)
	return ok and decoded or nil
end

local function headerValue(headers: any, name: string): string?
	if type(headers) ~= "table" then
		return nil
	end
	for key, value in pairs(headers) do
		if type(key) == "string" and string.lower(key) == name then
			return tostring(value)
		end
	end
	return nil
end

local function backoffSeconds(attempt: number): number
	return math.clamp(math.min(8, 0.5 * (2 ^ math.max(0, attempt - 1))) + math.random() * 0.25, 0.1, 8)
end

local function recordFailure(path: string, reason: string, code: string?)
	consecutiveFailures += 1
	lastError = truncate(reason, 300)
	lastErrorCode = code
	if framework then
		framework.Log:Warn("APIClient", "Backend-Anfrage fehlgeschlagen", { path = path, reason = lastError, code = code })
	end
	if consecutiveFailures >= CIRCUIT_FAILURES and circuitOpenUntil <= os.clock() then
		circuitOpenUntil = os.clock() + CIRCUIT_OPEN_SECONDS
		probePending = false
		if framework then
			framework.Log:Error("APIClient", "Circuit-Breaker geöffnet", { seconds = CIRCUIT_OPEN_SECONDS, failures = consecutiveFailures })
		end
	end
end

local function recordSuccess()
	consecutiveFailures = 0
	circuitOpenUntil = 0
	probePending = false
	lastSuccess = os.time()
	lastError = nil
	lastErrorCode = nil
end

local function circuitState(): string
	if circuitOpenUntil <= os.clock() then
		return "closed"
	end
	if probePending then
		return "open"
	end
	probePending = true
	return "half"
end

function APIClient:Init(currentFramework: any)
	framework = currentFramework
	local backend = type(currentFramework.Config) == "table" and type(currentFramework.Config.Backend) == "table"
		and currentFramework.Config.Backend or {}
	-- Altes Format: BaseURL ".../roblox" + Version "v1"; neues Format: BaseURL bereits inkl. "/v1".
	local base = type(backend.BaseURL) == "string" and backend.BaseURL or baseURL
	base = string.gsub(base, "/+$", "")
	if type(backend.Version) == "string" and backend.Version ~= "" and not string.find(base, "/v%d+$") then
		base ..= "/" .. string.gsub(backend.Version, "^/+", "")
	end
	baseURL = base
	if type(backend.SignaturePathPrefix) == "string" and string.sub(backend.SignaturePathPrefix, 1, 1) == "/" then
		signaturePathPrefix = string.gsub(backend.SignaturePathPrefix, "/+$", "")
	end
end

function APIClient:Start()
	if not httpEnabled() then
		if framework then
			framework.Log:Error("APIClient", "HttpService.HttpEnabled ist false – Backend bleibt deaktiviert, das Spiel läuft weiter.")
			framework:SetServiceStatus(self.Name, "Disabled")
		end
		return
	end
	if framework then
		framework.Log:Info("APIClient", "HTTP-Schicht bereit", { base = baseURL })
	end
end

function APIClient:GetBaseURL(): string
	return baseURL
end

-- Pfad eines projektbezogenen Endpunkts, z. B. ProjectPath("/servers/heartbeat").
function APIClient:ProjectPath(suffix: string): string
	local projectId = framework and framework.Config and framework.Config.ProjectId or ""
	return "/projects/" .. HttpService:UrlEncode(tostring(projectId)) .. suffix
end

-- method: GET/POST/PATCH/PUT/DELETE · path: relativ zur Basis-URL (".../roblox/v1"), darf "?query" enthalten
-- body: Tabelle oder nil · options: { noAuth?, timeoutOverride?, idempotencyKey?, maxRetries? }
-- Rückgabe: ok, data (dekodierte Antwort oder Fehlertext), statusCode, errorCode (Backend-Fehlercode)
function APIClient:Request(method: any, path: any, body: any?, optionsAny: any?): (boolean, any, number, string?)
	if not running then
		return false, "APIClient wurde beendet", 0, "STOPPED"
	end
	if not httpEnabled() then
		return false, "HTTP Requests sind in diesem Experience deaktiviert", 0, "HTTP_DISABLED"
	end
	local options: any = type(optionsAny) == "table" and optionsAny or {}
	local httpMethod = type(method) == "string" and string.upper(method) or ""
	if not ALLOWED_METHODS[httpMethod] then
		return false, "HTTP-Methode nicht erlaubt: " .. httpMethod, 0, "INVALID_METHOD"
	end
	if not validPath(path) then
		return false, "Ungültiger API-Pfad", 0, "INVALID_PATH"
	end
	if body ~= nil and type(body) ~= "table" then
		return false, "Request-Body muss eine Tabelle sein", 0, "INVALID_BODY"
	end

	if not rateLimiter:Check("global") then
		return false, "Lokales Rate-Limit (400/min) erreicht", 429, "LOCAL_RATE_LIMIT"
	end
	local circuit = circuitState()
	if circuit == "open" or (circuit == "half" and inFlight > 0) then
		return false, "Circuit-Breaker ist offen", 503, "CIRCUIT_OPEN"
	end

	-- Credentials (nicht-yieldend; das Secret-Objekt verlässt diese Funktion nur als Header-Wert)
	local apiKey: any = nil
	local signingSecret: string? = nil
	local projectId = tostring(framework and framework.Config and framework.Config.ProjectId or "")
	if options.noAuth ~= true then
		local authentication = framework and framework:TryGetService("Authentication")
		if authentication and type(authentication.GetApiKey) == "function" then
			local ok, value = pcall(authentication.GetApiKey, authentication)
			apiKey = ok and value or nil
		end
		if authentication and type(authentication.GetSigningSecret) == "function" then
			local ok, value = pcall(authentication.GetSigningSecret, authentication)
			signingSecret = ok and type(value) == "string" and value or nil
		end
		if apiKey == nil then
			return false, "Kein API-Key verfügbar", 401, "NO_CREDENTIALS"
		end
		if not string.match(projectId, "^prj_%x+$") then
			return false, "ServerConfig.ProjectId ist nicht gesetzt", 0, "NO_PROJECT_ID"
		end
	end

	local bodyText = body ~= nil and Crypto.canonicalJson(body) or ""
	local idempotencyKey: string? = nil
	if WRITE_METHODS[httpMethod] then
		idempotencyKey = type(options.idempotencyKey) == "string" and options.idempotencyKey or HttpService:GenerateGUID(false)
	end
	local cleanPath = signaturePathPrefix .. (string.split(path, "?")[1])

	local backend = type(framework and framework.Config and framework.Config.Backend) == "table" and framework.Config.Backend or {}
	local timeout = clampNumber(options.timeoutOverride or backend.TimeoutSeconds, 10, 1, 30)
	local maxRetries = math.floor(clampNumber(options.maxRetries or backend.MaxRetries, 3, 0, 5))

	local attempt = 0
	while attempt <= maxRetries do
		attempt += 1
		-- Timestamp und Nonce pro Versuch neu (Replay-Schutz: dieselbe Nonce wird mit 409 abgelehnt)
		local timestamp = tostring(math.floor(workspace:GetServerTimeNow()))
		local nonce = newNonce()
		local headers: { [string]: any } = {}
		if bodyText ~= "" then
			headers["Content-Type"] = "application/json"
		end
		if options.noAuth ~= true then
			headers["X-Project-Id"] = projectId
			headers["X-Api-Key"] = apiKey
			headers["X-Timestamp"] = timestamp
			headers["X-Nonce"] = nonce
			if signingSecret then
				headers["X-Signature"] = Crypto.signRequest(signingSecret, timestamp, nonce, httpMethod, cleanPath, bodyText)
			end
		end
		if idempotencyKey then
			headers["Idempotency-Key"] = idempotencyKey
		end

		local startedAt = os.clock()
		inFlight += 1
		local ok, response = requestWithTimeout({
			Url = baseURL .. path,
			Method = httpMethod,
			Headers = headers,
			Body = bodyText ~= "" and bodyText or nil,
		}, timeout)
		inFlight -= 1
		lastLatencyMs = math.floor((os.clock() - startedAt) * 1000 + 0.5)
		totalRequests += 1

		if not ok or type(response) ~= "table" then
			recordFailure(path, tostring(response), "NETWORK")
			if attempt > maxRetries then
				return false, tostring(response), 0, "NETWORK"
			end
			task.wait(backoffSeconds(attempt))
			continue
		end

		local status = math.floor(clampNumber(response.StatusCode, 0, 0, 599))
		local data = decodeBody(response.Body)
		if response.Success == true and status >= 200 and status < 300 then
			if data == nil then
				recordFailure(path, "Antwort ist kein gültiges JSON", "INVALID_RESPONSE")
				return false, "Antwort ist kein gültiges JSON", status, "INVALID_RESPONSE"
			end
			recordSuccess()
			return true, data, status, nil
		end

		-- Fehler-Envelope: { ok = false, error = { code, message, retryable }, requestId }
		local errorInfo = type(data) == "table" and type(data.error) == "table" and data.error or {}
		local code = type(errorInfo.code) == "string" and errorInfo.code or ("HTTP_" .. status)
		local message = type(errorInfo.message) == "string" and errorInfo.message or truncate(response.StatusMessage, 120)
		local reason = string.format("HTTP %d %s: %s", status, code, message)
		recordFailure(path, reason, code)

		-- 409 NONCE_REPLAY: mit neuer Nonce sofort erneut versuchen (passiert nur bei Uhr-/Retry-Kollisionen)
		local retryable = RETRYABLE_STATUS[status] == true or errorInfo.retryable == true or code == "NONCE_REPLAY"
		if not retryable or attempt > maxRetries then
			if (status == 401 or status == 403) and framework then
				local authentication = framework:TryGetService("Authentication")
				if authentication and type(authentication.ReportRejected) == "function" then
					pcall(authentication.ReportRejected, authentication, code, message)
				end
			end
			return false, reason, status, code
		end
		local retryAfter = tonumber(headerValue(response.Headers, "retry-after"))
		task.wait(retryAfter and math.clamp(retryAfter, 0, 60) or backoffSeconds(attempt))
	end
	return false, "Anfrage fehlgeschlagen", 0, "EXHAUSTED"
end

function APIClient:GetDiagnostics(): { [string]: any }
	return {
		circuitOpen = circuitOpenUntil > os.clock(),
		consecutiveFailures = consecutiveFailures,
		lastSuccess = lastSuccess,
		lastError = lastError,
		lastErrorCode = lastErrorCode,
		latencyMs = lastLatencyMs,
		totalRequests = totalRequests,
		baseURL = baseURL,
	}
end

function APIClient:IsCircuitOpen(): boolean
	return circuitOpenUntil > os.clock()
end

function APIClient:Destroy()
	running = false
	framework = nil
end

return APIClient
]=])
add("ServerScriptService/Headcraft/Backend/Authentication", "ModuleScript", 91972377, [=[
--!strict
-- Credentials und Verbindungsprüfung für das Headcraft-Backend.
--   • API-Key: Roblox Secrets Store (HttpService:GetSecret(Credentials.SecretName)). Das Secret-Objekt wird
--     direkt als Header-Wert genutzt; sein Inhalt ist für Luau nicht lesbar und wird nie geloggt.
--     Nur in Studio: optional Credentials.FallbackApiKey (nie in veröffentlichten Places verwenden).
--   • Signing Secret (optional, nur nötig bei config.security.requireSignature = true): Credentials.SigningSecret.
--     Ein Roblox-Secret kann dafür nicht genutzt werden, weil HMAC den Klartext braucht – der Wert liegt daher
--     ausschließlich in der Server-Konfiguration (ServerScriptService, wird nie repliziert).
--   • Verbindungsprüfung: POST /auth/verify. Es gibt keinen Session-Token; jeder Request authentifiziert sich selbst.

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Authentication = {
	Name = "Authentication",
	Dependencies = { "APIClient" },
}

local REJECTED_RETRY_SECONDS = 300 -- falscher/widerrufener Key: selten erneut prüfen statt das Backend zu fluten
local MAX_RETRY_SECONDS = 120

local framework: any
local credentials: { [string]: any } = {}
local apiKey: any = nil
local serverId = ""
local connected = false
local state = "Idle"
local lastSuccess = 0
local lastError: string? = nil
local failures = 0
local retryAt = 0
local running = true
local verifying = false
local missingLogged = false

local function httpEnabled(): boolean
	local ok, enabled = pcall(function()
		return HttpService.HttpEnabled
	end)
	return ok and enabled == true
end

local function resolveApiKey(): any
	if apiKey ~= nil then
		return apiKey
	end
	local secretName = type(credentials.SecretName) == "string" and credentials.SecretName or "headcraft_api_key"
	local ok, secret = pcall(function()
		return HttpService:GetSecret(secretName)
	end)
	if ok and secret ~= nil then
		apiKey = secret
		return apiKey
	end
	if RunService:IsStudio() and type(credentials.FallbackApiKey) == "string"
		and string.match(credentials.FallbackApiKey, "^hcr_%x+_%x+$") then
		apiKey = credentials.FallbackApiKey
		if framework then
			framework.Log:Warn("Authentication", "Studio-Fallback-API-Key aktiv – vor dem Veröffentlichen entfernen und den Secrets Store nutzen.")
		end
		return apiKey
	end
	if framework and not missingLogged then
		missingLogged = true
		framework.Log:Error("Authentication", "Kein API-Key im Secrets Store – Backend deaktiviert, das Spiel läuft weiter.", { secretName = secretName })
	end
	return nil
end

function Authentication:Init(currentFramework: any)
	framework = currentFramework
	local config = type(currentFramework.Config) == "table" and currentFramework.Config or {}
	credentials = type(config.Credentials) == "table" and config.Credentials or {}
	serverId = game.JobId ~= "" and game.JobId or ("studio-" .. HttpService:GenerateGUID(false))
end

function Authentication:Start()
	if not httpEnabled() then
		state = "HttpDisabled"
		lastError = "HTTP Requests sind in diesem Experience deaktiviert"
		if framework then
			framework.Log:Error("Authentication", "HttpService.HttpEnabled ist false – Backend bleibt aus.")
			framework:SetServiceStatus(self.Name, "Disabled")
		end
		return
	end
	if resolveApiKey() == nil then
		state = "NoCredentials"
		lastError = "Kein API-Key vorhanden"
		if framework then
			framework:SetServiceStatus(self.Name, "Disabled")
		end
		return
	end
	while running do
		if not connected and os.clock() >= retryAt and not verifying then
			self:Verify()
		end
		task.wait(connected and 30 or math.clamp(retryAt - os.clock(), 1, 30))
	end
end

-- Für APIClient (nicht yieldend): Secret-Objekt bzw. Studio-Fallback-String
function Authentication:GetApiKey(): any
	return resolveApiKey()
end

function Authentication:GetSigningSecret(): string?
	local secret = credentials.SigningSecret
	if type(secret) == "string" and string.match(secret, "^hcs_%x+$") then
		return secret
	end
	return nil
end

function Authentication:GetServerId(): string
	return serverId
end

function Authentication:IsConnected(): boolean
	return connected
end

-- Prüft Credentials, Timestamp, Nonce, Signatur und Projektstatus beim Backend.
function Authentication:Verify(): boolean
	local client = framework and framework:TryGetService("APIClient")
	if not client then
		state = "Failed"
		lastError = "APIClient ist nicht verfügbar"
		retryAt = os.clock() + 10
		return false
	end
	verifying = true
	state = "Verifying"
	local ok, data, status, code = client:Request("POST", "/auth/verify", {
		serverId = serverId,
		placeId = tostring(game.PlaceId),
		universeId = tostring(game.GameId),
		isStudio = RunService:IsStudio(),
		frameworkVersion = framework and framework.Version or "1.0.0",
	})
	verifying = false

	if ok then
		connected = true
		state = "Connected"
		failures = 0
		lastSuccess = os.time()
		lastError = nil
		if framework then
			framework:SetServiceStatus(self.Name, "Ok")
			framework.Log:Info("Authentication", "Backend-Verbindung bestätigt", { status = status, serverId = serverId })
			local eventService = framework:TryGetService("EventService")
			if eventService then
				eventService:Fire("BackendConnected", { serverId = serverId })
			end
		end
		return true
	end

	connected = false
	failures += 1
	lastError = tostring(data)
	if status == 401 or status == 403 then
		state = "Rejected"
		retryAt = os.clock() + REJECTED_RETRY_SECONDS
	else
		state = "Failed"
		retryAt = os.clock() + math.min(MAX_RETRY_SECONDS, 2 ^ math.min(failures, 7))
	end
	if framework then
		framework.Log:Warn("Authentication", "Backend-Verbindung fehlgeschlagen", {
			status = status, code = code, reason = lastError, retryIn = math.floor(retryAt - os.clock()),
		})
	end
	return false
end

-- Wird vom APIClient bei 401/403 gemeldet (Key widerrufen/rotiert, Projekt pausiert).
function Authentication:ReportRejected(code: string?, message: string?)
	if not connected and state == "Rejected" then
		return
	end
	connected = false
	state = "Rejected"
	lastError = string.format("%s: %s", tostring(code), tostring(message))
	retryAt = os.clock() + REJECTED_RETRY_SECONDS
	if framework then
		framework.Log:Error("Authentication", "Backend lehnt die Zugangsdaten ab", { code = code })
	end
end

function Authentication:GetAuthStatus(): { [string]: any }
	return {
		state = state,
		connected = connected,
		serverId = serverId,
		lastSuccess = lastSuccess,
		lastError = lastError,
		failures = failures,
		signing = self:GetSigningSecret() ~= nil,
	}
end

function Authentication:Destroy()
	running = false
	apiKey = nil
	connected = false
	state = "Destroyed"
	framework = nil
end

return Authentication
]=])
add("ServerScriptService/Headcraft/Backend/Crypto", "ModuleScript", 2115904609, [=[
--!strict
-- Kryptographie für das Headcraft-Backend (nur Server, liegt in ServerScriptService):
--   • SHA-256 und HMAC-SHA256 in reinem Luau (Roblox bietet kein natives HMAC)
--   • canonicalJson(): exakt das Kanonisierungsschema des Backends (@hc/shared → canonicalizeJson):
--       - Objekte: Keys alphabetisch sortiert, keine Leerzeichen
--       - Arrays: Elemente in Reihenfolge
--       - Primitive wie JSON.stringify
--     Der Request-Body wird als genau dieser Text gesendet. Der Server parst ihn, kanonisiert erneut und
--     erhält denselben Text – deshalb ist die Signatur auch hinter dem JSON-umschreibenden Proxy stabil.
-- Kein Service (keine Init-Funktion): Der ModuleLoader überspringt dieses Modul.

local Crypto = {}

local MOD = 4294967296 -- 2^32

local K = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local band, bor, bxor, bnot, rrotate, rshift = bit32.band, bit32.bor, bit32.bxor, bit32.bnot, bit32.rrotate, bit32.rshift

-- Liefert den SHA-256-Digest als 32-Byte-Binärstring.
local function sha256Raw(message: string): string
	local length = #message
	local padding = 64 - ((length + 9) % 64)
	if padding == 64 then
		padding = 0
	end
	local bitLength = length * 8
	local padded = message .. "\128" .. string.rep("\0", padding)
		.. string.pack(">I4I4", math.floor(bitLength / MOD), bitLength % MOD)

	local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
	local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
	local w = table.create(64, 0)

	for chunk = 1, #padded, 64 do
		for i = 1, 16 do
			w[i] = string.unpack(">I4", padded, chunk + (i - 1) * 4)
		end
		for i = 17, 64 do
			local v15, v2 = w[i - 15], w[i - 2]
			local s0 = bxor(rrotate(v15, 7), rrotate(v15, 18), rshift(v15, 3))
			local s1 = bxor(rrotate(v2, 17), rrotate(v2, 19), rshift(v2, 10))
			w[i] = (w[i - 16] + s0 + w[i - 7] + s1) % MOD
		end

		local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
		for i = 1, 64 do
			local S1 = bxor(rrotate(e, 6), rrotate(e, 11), rrotate(e, 25))
			local ch = bxor(band(e, f), band(bnot(e), g))
			local temp1 = (h + S1 + ch + K[i] + w[i]) % MOD
			local S0 = bxor(rrotate(a, 2), rrotate(a, 13), rrotate(a, 22))
			local maj = bxor(band(a, b), band(a, c), band(b, c))
			local temp2 = (S0 + maj) % MOD
			h, g, f, e = g, f, e, (d + temp1) % MOD
			d, c, b, a = c, b, a, (temp1 + temp2) % MOD
		end

		h0, h1, h2, h3 = (h0 + a) % MOD, (h1 + b) % MOD, (h2 + c) % MOD, (h3 + d) % MOD
		h4, h5, h6, h7 = (h4 + e) % MOD, (h5 + f) % MOD, (h6 + g) % MOD, (h7 + h) % MOD
	end

	return string.pack(">I4I4I4I4I4I4I4I4", h0, h1, h2, h3, h4, h5, h6, h7)
end

local function toHex(raw: string): string
	return (string.gsub(raw, ".", function(char)
		return string.format("%02x", string.byte(char))
	end))
end

function Crypto.sha256Hex(message: string): string
	return toHex(sha256Raw(message))
end

function Crypto.hmacSha256Hex(key: string, message: string): string
	if #key > 64 then
		key = sha256Raw(key)
	end
	key ..= string.rep("\0", 64 - #key)
	local inner = string.gsub(key, ".", function(char)
		return string.char(bxor(string.byte(char), 0x36))
	end)
	local outer = string.gsub(key, ".", function(char)
		return string.char(bxor(string.byte(char), 0x5c))
	end)
	return toHex(sha256Raw(outer .. sha256Raw(inner .. message)))
end

-- ---------------------------------------------------------------------------------- kanonisches JSON

local ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

-- Wie JSON.stringify: nur ", \ und Steuerzeichen < 0x20 werden escaped, Unicode bleibt roh (UTF-8).
local function encodeString(value: string): string
	if utf8.len(value) == nil then
		-- Ungültiges UTF-8 würde der Server beim Parsen ersetzen → Signatur passt nicht mehr. Nur ASCII behalten.
		value = string.gsub(value, "[\128-\255]", "?")
	end
	return '"' .. string.gsub(value, '[%c"\\]', function(char)
		local escaped = ESCAPES[char]
		if escaped then
			return escaped
		end
		local byte = string.byte(char)
		if byte < 0x20 then
			return string.format("\\u%04x", byte)
		end
		return char -- 0x7F (DEL) lässt JSON.stringify unverändert
	end) .. '"'
end

-- Zahlen so ausgeben, wie JSON.stringify denselben Wert ausgeben würde (der Server parst unseren Text
-- und kanonisiert ihn erneut – beide Texte müssen identisch sein).
local function encodeNumber(value: number): string
	if value ~= value or value == math.huge or value == -math.huge then
		return "null" -- JSON.stringify(NaN/Infinity) = null
	end
	if value == math.floor(value) and math.abs(value) < 1e15 then
		return string.format("%d", value)
	end
	if math.abs(value) >= 1e15 then
		return string.format("%d", math.floor(value))
	end
	-- Nachkommazahlen auf 6 Stellen runden, Nullen am Ende entfernen (0.9 → "0.9", nie Exponentschreibweise)
	local text = string.format("%.6f", value)
	text = string.gsub(text, "0+$", "")
	text = string.gsub(text, "%.$", "")
	if text == "-0" then
		text = "0"
	end
	return text
end

local function isArray(value: { [any]: any }): boolean
	local count = 0
	for key in value do
		if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
			return false
		end
		count += 1
	end
	return count == #value
end

local function encode(value: any, depth: number): string
	if depth > 32 then
		error("canonicalJson: zu tief verschachtelt")
	end
	local kind = type(value)
	if kind == "nil" then
		return "null"
	elseif kind == "boolean" then
		return value and "true" or "false"
	elseif kind == "number" then
		return encodeNumber(value)
	elseif kind == "string" then
		return encodeString(value)
	elseif kind == "table" then
		-- Leere Tabellen werden (wie HttpService:JSONEncode) als [] ausgegeben.
		if next(value) == nil or isArray(value) then
			local parts = table.create(#value)
			for index = 1, #value do
				parts[index] = encode(value[index], depth + 1)
			end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local keys = {}
		for key in value do
			table.insert(keys, tostring(key))
		end
		table.sort(keys)
		local parts = table.create(#keys)
		for index, key in ipairs(keys) do
			local item = value[key]
			if item == nil then
				item = value[tonumber(key)]
			end
			parts[index] = encodeString(key) .. ":" .. encode(item, depth + 1)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	error("canonicalJson: nicht unterstützter Typ " .. kind)
end

-- Body-Text für Requests und Signatur. nil bzw. leere Tabelle → "" (wie das Backend für leere Bodies).
function Crypto.canonicalJson(value: any): string
	if value == nil or (type(value) == "table" and next(value) == nil) or value == "" then
		return ""
	end
	return encode(value, 0)
end

-- X-Signature = hex(HMAC-SHA256(signingSecret, "${timestamp}.${nonce}.${METHOD}.${cleanPath}.${sha256(body)}"))
function Crypto.signRequest(signingSecret: string, timestamp: string, nonce: string, method: string, cleanPath: string, body: string): string
	local payload = table.concat({ timestamp, nonce, string.upper(method), cleanPath, Crypto.sha256Hex(body) }, ".")
	return Crypto.hmacSha256Hex(signingSecret, payload)
end

return Crypto
]=])
add("ServerScriptService/Headcraft/Backend/SyncManager", "ModuleScript", 1814905193, [=[
--!nonstrict
-- Einziger Datenfluss zwischen Roblox-Server und Headcraft-Backend (hc-api /api/roblox/v1/projects/:projectId/…).
-- Routen und Header: docs/BACKENDS_AND_HMAC_SCHEMA.md, docs/roblox-connection-ops.md.
--
--   Heartbeat ............ POST /servers/heartbeat              (alle Backend.HeartbeatSeconds)
--   Remote-Commands ...... GET  /commands?serverId=…            (alle Backend.CommandPollSeconds) + POST /commands/:id/ack
--   Join/Leave ........... POST /players/session                (Join sofort → activeBan/activeMute werden durchgesetzt)
--   Moderation ........... POST /moderation                     (Queue, Idempotency-Key = Record-Id)
--   Detections ........... POST /detections                     (Queue, Idempotency-Key = Detection-Id)
--   Events ............... POST /events                         (nur die 11 Backend-Typen, siehe EVENT_TYPES)
--   Konfiguration ........ GET  /config                         (Start + alle Backend.ConfigRefreshSeconds)
--   Version .............. POST /version/report                 (einmal nach Verbindungsaufbau)
--   Server-Ende .......... POST /servers/:serverId/shutdown     (BindToClose)
-- Moderationsaktionen mit Source "Backend" stammen aus dem Backend selbst und werden nicht zurückgesendet.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Stats = game:GetService("Stats")

local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)

local SyncManager = {
	Name = "SyncManager",
	Dependencies = { "APIClient", "Authentication", "EventService" },
}

-- Die 11 Event-Typen, die POST /events annimmt.
local EVENT_TYPES = {
	PlayerJoined = true, PlayerLeft = true, PlayerBanned = true, PlayerWarned = true, PlayerKicked = true,
	PlayerDetected = true, AntiCheatTriggered = true, ServerStarted = true, ServerShutdown = true,
	ConfigurationUpdated = true, ProjectConnected = true,
}
-- Standard: nur Ereignisse, die das Backend nicht schon aus anderen Routen ableitet (Session, Moderation,
-- Detections erzeugen dort eigene Einträge). Über Backend.Events.<Typ> = true/false anpassbar.
local DEFAULT_EVENTS = {
	ServerStarted = true, ServerShutdown = true, ConfigurationUpdated = true, ProjectConnected = true,
	PlayerJoined = false, PlayerLeft = false, PlayerBanned = false, PlayerWarned = false, PlayerKicked = false,
	PlayerDetected = false, AntiCheatTriggered = false,
}
local MODERATION_ACTIONS = {
	Ban = "ban", TempBan = "tempban", Unban = "unban", Warn = "warn", Kick = "kick", Mute = "mute", Unmute = "unmute",
}
local DEFAULT_SEVERITY_MAP = { Information = "info", Low = "low", Medium = "medium", High = "high", Critical = "critical" }
local MAX_COMMANDS_PER_POLL = 20

local framework
local running = true
local startedAt = os.clock()
local serverId = ""
local connections = {}
local boundClose = false
local flushing = false
local shuttingDown = false
local versionReported = false
local lastSuccess = 0
local lastError = nil
local handledCommands = {} -- commandId → os.clock(), verhindert doppelte Ausführung bei erneutem Poll
local currentFps = 0

local settings = {
	maxQueue = 500, batchSize = 25, syncInterval = 15, heartbeatInterval = 30,
	commandPollInterval = 10, configRefreshInterval = 300, events = DEFAULT_EVENTS, severityMap = DEFAULT_SEVERITY_MAP,
}

local queues = { events = {}, detections = {}, moderation = {}, sessions = {} }
local dropped = { events = 0, detections = 0, moderation = 0, sessions = 0 }

local function getService(name)
	return framework and framework:TryGetService(name) or nil
end

local function api()
	return getService("APIClient")
end

local function isConnected(): boolean
	local authentication = getService("Authentication")
	return authentication ~= nil and authentication:IsConnected() == true
end

local function log(level, message, data)
	if framework then
		framework.Log[level](framework.Log, "SyncManager", message, data)
	end
end

local function isoTime(unixSeconds: number?): string
	return DateTime.fromUnixTimestamp(math.floor(unixSeconds or os.time())):ToIsoDate()
end

local function placeId(): string
	return tostring(game.PlaceId)
end

-- Begrenzt Tiefe, Größe und Typen aller Werte aus anderen Modulen (Zyklen werden abgeschnitten).
local function sanitize(value, depth, counter, seen)
	if depth > 4 or counter.count > 200 then
		return nil
	end
	local kind = type(value)
	if kind == "boolean" then
		return value
	elseif kind == "number" then
		return (value == value and math.abs(value) ~= math.huge) and value or nil
	elseif kind == "string" then
		return #value > 1000 and string.sub(value, 1, 1000) or value
	elseif kind == "userdata" or kind == "vector" then
		return tostring(value) -- Vector3, CFrame, EnumItem … als Text
	elseif kind ~= "table" or seen[value] then
		return nil
	end
	seen[value] = true
	local output = {}
	for key, child in pairs(value) do
		counter.count += 1
		if counter.count > 200 then
			break
		end
		if type(key) == "string" or type(key) == "number" then
			local cleaned = sanitize(child, depth + 1, counter, seen)
			if cleaned ~= nil then
				output[key] = cleaned
			end
		end
	end
	seen[value] = nil
	return output
end

local function clean(value)
	return sanitize(value, 0, { count = 0 }, {})
end

local function push(queueName, item)
	local queue = queues[queueName]
	if #queue >= settings.maxQueue then
		table.remove(queue, 1)
		dropped[queueName] += 1
	end
	table.insert(queue, item)
	if #queue >= settings.batchSize and not flushing and isConnected() then
		task.spawn(function()
			SyncManager:Flush(false)
		end)
	end
end

-- Antwortobjekte können je nach Route direkt oder unter data/result liegen.
local function unwrap(data)
	if type(data) ~= "table" then
		return {}
	end
	if type(data.data) == "table" then
		return data.data
	end
	if type(data.result) == "table" then
		return data.result
	end
	return data
end

local function field(source, ...)
	if type(source) ~= "table" then
		return nil
	end
	for _, name in ipairs({ ... }) do
		if source[name] ~= nil then
			return source[name]
		end
	end
	return nil
end

-- ------------------------------------------------------------------------------------------ Einreichen

-- Interne Eventnamen (EventService) bzw. Backend-Typen → POST /events.
function SyncManager:QueueEvent(name, payload)
	if type(name) ~= "string" or type(payload) ~= "table" then
		return false
	end
	local eventType = name
	if name == Constants.Events.ModerationAction then
		local record = type(payload.action) == "table" and payload.action or {}
		if record.Source == "Backend" then
			return false
		end
		eventType = ({ Ban = "PlayerBanned", TempBan = "PlayerBanned", Warn = "PlayerWarned", Kick = "PlayerKicked" })[record.Type]
	elseif name == Constants.Events.Detection then
		local detection = type(payload.detection) == "table" and payload.detection or {}
		local severity = Constants.Severity[detection.Severity] or 0
		eventType = severity >= Constants.Severity.High and "AntiCheatTriggered" or "PlayerDetected"
	end
	if not eventType or not EVENT_TYPES[eventType] or settings.events[eventType] ~= true then
		return false
	end
	local data = clean(payload) or {}
	local userId = field(data, "userId", "UserId")
		or (type(data.action) == "table" and data.action.UserId)
		or (type(data.detection) == "table" and data.detection.UserId)
	push("events", {
		id = HttpService:GenerateGUID(false),
		body = {
			type = eventType,
			serverId = serverId,
			placeId = placeId(),
			userId = userId and tostring(userId) or nil,
			data = data,
			occurredAt = isoTime(),
		},
	})
	return true
end

function SyncManager:QueueDetection(detection)
	if type(detection) ~= "table" or type(detection.UserId) ~= "number" then
		return false
	end
	local player = Players:GetPlayerByUserId(detection.UserId)
	local id = type(detection.Id) == "string" and detection.Id or HttpService:GenerateGUID(false)
	push("detections", {
		id = id,
		body = {
			detectionId = id,
			serverId = serverId,
			placeId = placeId(),
			userId = tostring(detection.UserId),
			playerName = player and player.Name or nil,
			category = type(detection.Category) == "string" and detection.Category or "Unknown",
			severity = settings.severityMap[detection.Severity] or "info",
			confidence = math.clamp(tonumber(detection.Confidence) or 0, 0, 1),
			riskScore = math.clamp(tonumber(detection.RiskScore) or 0, 0, 100000),
			metadata = clean(detection.Metadata) or {},
			detectedAt = isoTime(tonumber(detection.Timestamp)),
		},
	})
	return true
end

function SyncManager:QueueModeration(record)
	if type(record) ~= "table" or type(record.UserId) ~= "number" or record.Source == "Backend" then
		return false
	end
	local action = MODERATION_ACTIONS[record.Type]
	if not action then
		return false
	end
	local id = type(record.Id) == "string" and record.Id or HttpService:GenerateGUID(false)
	local expiresAt = tonumber(record.ExpiresAt)
	local timestamp = tonumber(record.Timestamp) or os.time()
	push("moderation", {
		id = id,
		body = {
			action = action,
			userId = tostring(record.UserId),
			reason = type(record.Reason) == "string" and string.sub(record.Reason, 1, 500) or "",
			durationSec = expiresAt and math.max(0, math.floor(expiresAt - timestamp)) or nil,
			moderatorId = tostring(tonumber(record.ModeratorId) or 0),
			source = type(record.Source) == "string" and record.Source or "Command",
			serverId = serverId,
			placeId = placeId(),
			reference = id,
		},
	})
	return true
end

-- ------------------------------------------------------------------------------------------ Spieler

-- Maßgeblich sind die Booleans banned/muted (Antwort von /players/session bzw. moderationState).
-- activeBan/activeMute sendet das Backend bei jedem Spieler mit – ohne Sanktion als leeres Objekt {}.
local function sanctionState(data, flag, detailField)
	local moderationState = type(data.moderationState) == "table" and data.moderationState or {}
	local active = data[flag] == true or moderationState[flag] == true
	local player = type(data.player) == "table" and data.player or {}
	local details = field(data, detailField) or player[detailField]
	if type(details) ~= "table" or next(details) == nil then
		details = nil
	end
	return active, details or {}
end

local function applyActiveSanctions(player, response)
	local data = unwrap(response)
	local banned, ban = sanctionState(data, "banned", "activeBan")
	if banned and player.Parent then
		local reason = string.sub(tostring(field(ban, "reason", "Reason") or "Du bist in diesem Spiel gesperrt."), 1, 300)
		-- Restlaufzeit aus expiresAt (ISO oder Unix) bzw. durationSec; nil = permanent
		local remaining = nil
		local expiresAt = field(ban, "expiresAt", "ExpiresAt")
		if type(expiresAt) == "string" then
			local ok, dt = pcall(DateTime.fromIsoDate, expiresAt)
			remaining = ok and dt and dt.UnixTimestamp - os.time() or nil
		elseif type(expiresAt) == "number" then
			remaining = (expiresAt > 1e11 and expiresAt / 1000 or expiresAt) - os.time()
		elseif tonumber(field(ban, "durationSec")) then
			remaining = tonumber(field(ban, "durationSec"))
		end
		if remaining ~= nil and remaining <= 0 then
			return -- bereits abgelaufen, Backend hat den Status nur noch nicht aktualisiert
		end
		-- Über die Roblox Ban API (Players:BanAsync via BanService): Roblox blockiert danach jeden Join selbst,
		-- der Ban erscheint im Creator Hub unter Moderation → Bans. Source "Backend" → nicht zurückgesendet.
		local banService = getService("BanService")
		local applied = false
		if banService then
			local ok, success = pcall(banService.Ban, banService, 0, player.UserId, reason,
				remaining and math.max(60, math.floor(remaining)) or nil, "Backend")
			applied = ok and success == true
		end
		log("Info", "Aktiver Backend-Ban über die Roblox Ban API angewendet", { userId = player.UserId, applied = applied })
		if not applied and player.Parent then
			player:Kick("Headcraft Moderation: " .. reason)
		end
		return
	end
	local muted, mute = sanctionState(data, "muted", "activeMute")
	if muted then
		local muteService = getService("MuteService")
		if muteService and not muteService:IsMuted(player.UserId) then
			local expiresAt = field(mute, "expiresAt", "ExpiresAt")
			local remaining = nil
			if type(expiresAt) == "string" then
				local ok, dt = pcall(DateTime.fromIsoDate, expiresAt)
				remaining = ok and dt and math.max(1, dt.UnixTimestamp - os.time()) or nil
			elseif type(expiresAt) == "number" then
				remaining = math.max(1, (expiresAt > 1e11 and expiresAt / 1000 or expiresAt) - os.time())
			end
			pcall(muteService.Mute, muteService, 0, player.UserId, remaining, tostring(field(mute, "reason", "Reason") or "Backend"), "Backend")
		end
	end
end

local function sessionBody(userId, name, displayName, action)
	return {
		serverId = serverId,
		placeId = placeId(),
		userId = tostring(userId),
		username = name,
		displayName = displayName,
		action = action,
	}
end

local function onPlayerJoined(payload)
	if type(payload) ~= "table" or type(payload.userId) ~= "number" then
		return
	end
	local player = Players:GetPlayerByUserId(payload.userId)
	if not player then
		return
	end
	local body = sessionBody(player.UserId, player.Name, player.DisplayName, "join")
	if not isConnected() then
		push("sessions", { id = HttpService:GenerateGUID(false), body = body })
		return
	end
	task.spawn(function()
		local ok, data = api():Request("POST", api():ProjectPath("/players/session"), body, { timeoutOverride = 8, maxRetries = 1 })
		if ok then
			applyActiveSanctions(player, data)
		else
			push("sessions", { id = HttpService:GenerateGUID(false), body = body })
		end
	end)
end

local function onPlayerLeft(payload)
	if type(payload) ~= "table" or type(payload.userId) ~= "number" then
		return
	end
	push("sessions", {
		id = HttpService:GenerateGUID(false),
		body = sessionBody(payload.userId, payload.name or "", payload.name or "", "leave"),
	})
end

-- ------------------------------------------------------------------------------------------ Senden

-- Arbeitet bis zu batchSize Einträge einer Queue ab. Nicht wiederholbare Fehler (z. B. 400 VALIDATION_ERROR)
-- verwerfen den Eintrag, damit eine fehlerhafte Nachricht die Queue nicht dauerhaft blockiert.
local function drain(queueName, path, deadline)
	local client = api()
	local sent = 0
	while sent < settings.batchSize and #queues[queueName] > 0 and os.clock() < deadline do
		if client:IsCircuitOpen() then
			return
		end
		local item = queues[queueName][1]
		local ok, data, status = client:Request("POST", client:ProjectPath(path), item.body, {
			idempotencyKey = item.id,
			timeoutOverride = math.clamp(deadline - os.clock(), 1, 8),
		})
		if ok then
			table.remove(queues[queueName], 1)
			sent += 1
			lastSuccess = os.time()
			lastError = nil
		elseif status >= 400 and status < 500 and status ~= 408 and status ~= 429 and status ~= 401 and status ~= 403 then
			table.remove(queues[queueName], 1)
			dropped[queueName] += 1
			lastError = tostring(data)
			log("Warn", "Eintrag vom Backend abgelehnt und verworfen", { queue = queueName, status = status, reason = tostring(data) })
		else
			lastError = tostring(data)
			return
		end
	end
end

function SyncManager:Flush(force)
	if flushing or not running or not isConnected() then
		return false
	end
	flushing = true
	local deadline = os.clock() + (force and 20 or 12)
	local ok, err = pcall(function()
		drain("sessions", "/players/session", deadline)
		drain("moderation", "/moderation", deadline)
		drain("detections", "/detections", deadline)
		drain("events", "/events", deadline)
	end)
	flushing = false
	if not ok then
		log("Error", "Flush fehlgeschlagen", { error = tostring(err) })
	end
	return ok
end

function SyncManager:Heartbeat()
	if not isConnected() then
		return false
	end
	local playerList = {}
	for _, player in ipairs(Players:GetPlayers()) do
		table.insert(playerList, { userId = tostring(player.UserId), username = player.Name, displayName = player.DisplayName })
	end
	local ok, data = api():Request("POST", api():ProjectPath("/servers/heartbeat"), {
		serverId = serverId,
		placeId = placeId(),
		universeId = tostring(game.GameId),
		playerCount = #playerList,
		maxPlayers = Players.MaxPlayers,
		frameworkVersion = framework and framework.Version or "1.0.0",
		uptimeSec = math.floor(os.clock() - startedAt),
		players = playerList,
		metrics = {
			fps = currentFps,
			memoryMb = math.floor(Stats:GetTotalMemoryUsageMb() * 10 + 0.5) / 10,
		},
	}, { maxRetries = 1 })
	if ok then
		lastSuccess = os.time()
		lastError = nil
	else
		lastError = "Heartbeat fehlgeschlagen: " .. tostring(data)
	end
	return ok
end

-- ------------------------------------------------------------------------------------------ Remote-Commands

-- Ziel per UserId; ersatzweise per Spielername (Feld "target"), solange der Spieler auf diesem Server ist.
local function targetUserId(data)
	local id = tonumber(field(data, "userId", "targetUserId", "UserId"))
	if id then
		return id
	end
	local target = field(data, "target")
	if tonumber(target) then
		return tonumber(target)
	end
	if type(target) == "string" then
		local player = Players:FindFirstChild(target)
		return player and player:IsA("Player") and player.UserId or nil
	end
	return nil
end

local function durationSeconds(data)
	local seconds = tonumber(field(data, "durationSec", "durationSeconds", "duration"))
	return seconds and seconds > 0 and math.floor(seconds) or nil
end

local function reasonOf(data)
	local reason = field(data, "reason", "Reason")
	return type(reason) == "string" and string.sub(reason, 1, 500) or "Aktion aus dem Headcraft-Dashboard"
end

local function characterHumanoid(userId)
	local player = userId and Players:GetPlayerByUserId(userId)
	local character = player and player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function runModeration(serviceName, method, ...)
	local service = getService(serviceName)
	if not service then
		return false, serviceName .. " ist nicht geladen"
	end
	local ok, success, message = pcall(service[method], service, ...)
	if not ok then
		return false, tostring(success)
	end
	return success ~= false, message
end

local shutdownLock = false

-- Jeder Handler gibt (erfolgreich, Meldung) zurück. Moderator 0 = Systemaktion, Source "Backend".
local COMMAND_HANDLERS = {
	kick = function(d) return runModeration("KickService", "Kick", 0, targetUserId(d), reasonOf(d), "Backend") end,
	ban = function(d) return runModeration("BanService", "Ban", 0, targetUserId(d), reasonOf(d), durationSeconds(d), "Backend") end,
	tempban = function(d)
		local seconds = durationSeconds(d)
		if not seconds then
			return false, "tempban ohne gültige Dauer"
		end
		return runModeration("BanService", "Ban", 0, targetUserId(d), reasonOf(d), seconds, "Backend")
	end,
	unban = function(d) return runModeration("BanService", "Unban", 0, targetUserId(d), reasonOf(d), "Backend") end,
	warn = function(d) return runModeration("WarnService", "Warn", 0, targetUserId(d), reasonOf(d), "Backend") end,
	mute = function(d) return runModeration("MuteService", "Mute", 0, targetUserId(d), durationSeconds(d), reasonOf(d), "Backend") end,
	unmute = function(d) return runModeration("MuteService", "Unmute", 0, targetUserId(d), reasonOf(d), "Backend") end,
	announce = function(d)
		local message = field(d, "message", "text")
		if type(message) ~= "string" or message == "" then
			return false, "announce ohne Nachricht"
		end
		local remote = getService("RemoteService")
		if not remote then
			return false, "RemoteService fehlt"
		end
		remote:PushAll(Constants.Channels.Announcement, { message = string.sub(message, 1, 300), from = "Dashboard" })
		return true, "Ankündigung gesendet"
	end,
	setrank = function(d)
		local userId, rank = targetUserId(d), field(d, "rank", "role")
		local permissions = getService("PermissionService")
		if not userId or type(rank) ~= "string" or not permissions then
			return false, "setrank benötigt userId und rank"
		end
		return permissions:ApplyBackendSync({ assignments = { { userId = userId, rank = rank } } })
	end,
	kill = function(d)
		local humanoid = characterHumanoid(targetUserId(d))
		if not humanoid then
			return false, "Spieler ist nicht auf diesem Server"
		end
		humanoid.Health = 0
		return true, "Spieler getötet"
	end,
	heal = function(d)
		local humanoid = characterHumanoid(targetUserId(d))
		if not humanoid then
			return false, "Spieler ist nicht auf diesem Server"
		end
		humanoid.Health = humanoid.MaxHealth
		return true, "Spieler geheilt"
	end,
	settime = function(d)
		local value = field(d, "time", "clockTime", "value")
		local hours = tonumber(value)
		if not hours and type(value) == "string" then
			local h, m = string.match(value, "^(%d+):(%d+)$")
			hours = h and (tonumber(h) + tonumber(m) / 60) or nil
		end
		if not hours then
			return false, "settime ohne gültige Uhrzeit"
		end
		Lighting.ClockTime = math.clamp(hours, 0, 24)
		return true, "Uhrzeit gesetzt"
	end,
	setgravity = function(d)
		local gravity = tonumber(field(d, "gravity", "value"))
		if not gravity then
			return false, "setgravity ohne Wert"
		end
		workspace.Gravity = math.clamp(gravity, 0, 1000)
		return true, "Gravitation gesetzt"
	end,
	cleanup = function()
		-- Entfernt herumliegende Tools und Accessoires, die keinem Character gehören.
		local removed = 0
		for _, child in ipairs(workspace:GetChildren()) do
			if child:IsA("Tool") or child:IsA("Accessory") then
				child:Destroy()
				removed += 1
			end
		end
		return true, removed .. " Objekte entfernt"
	end,
	shutdown = function(d)
		local message = "Der Server wird von der Administration neu gestartet."
		if type(field(d, "reason", "message")) == "string" then
			message = string.sub(field(d, "reason", "message"), 1, 200)
		end
		shutdownLock = true
		for _, player in ipairs(Players:GetPlayers()) do
			player:Kick(message)
		end
		return true, "Server wird geschlossen"
	end,
}
COMMAND_HANDLERS.permban = COMMAND_HANDLERS.ban
COMMAND_HANDLERS.addrole = COMMAND_HANDLERS.setrank
COMMAND_HANDLERS.removerole = function(d)
	local userId = targetUserId(d)
	local permissions = getService("PermissionService")
	if not userId or not permissions then
		return false, "removerole benötigt userId"
	end
	return permissions:ApplyBackendSync({ assignments = { { userId = userId } } })
end

function SyncManager:PollCommands()
	if not isConnected() then
		return
	end
	local client = api()
	local ok, data = client:Request("GET", client:ProjectPath("/commands?serverId=" .. HttpService:UrlEncode(serverId)), nil, { maxRetries = 0 })
	if not ok then
		return
	end
	local list = unwrap(data)
	list = type(list.commands) == "table" and list.commands or (type(list.items) == "table" and list.items) or list
	if type(list) ~= "table" then
		return
	end
	local processed = 0
	for _, command in ipairs(list) do
		if processed >= MAX_COMMANDS_PER_POLL then
			break
		end
		local commandId = field(command, "commandId", "id", "_id")
		local commandType = field(command, "type", "command", "action")
		if type(commandId) == "string" and type(commandType) == "string" and not handledCommands[commandId] then
			processed += 1
			handledCommands[commandId] = os.clock()
			local handler = COMMAND_HANDLERS[string.lower(commandType)]
			-- Backend-Format: userId/target auf oberster Ebene, Details (durationSec, reason, rank …) in payload
			local rawPayload = field(command, "payload", "data", "args")
			local payload = type(rawPayload) == "table" and table.clone(rawPayload) or {}
			for _, key in ipairs({ "userId", "target", "reason", "durationSec", "rank", "role", "message" }) do
				if payload[key] == nil and command[key] ~= nil then
					payload[key] = command[key]
				end
			end
			local success, message = false, "Unbekannter Command-Typ: " .. commandType
			if handler then
				local called, result, detail = pcall(handler, payload)
				success, message = called and result ~= false, called and (detail or result) or result
			end
			log(success and "Info" or "Warn", "Remote-Command " .. commandType, { id = commandId, success = success, message = tostring(message) })
			-- Das Ack-Schema ist im Backend nicht dokumentiert: status ist der dokumentierte Wert (done/failed),
			-- success/ok/error decken die üblichen Alternativen ab, damit ein Fehlschlag nicht als "done" erscheint.
			local text = string.sub(tostring(message or ""), 1, 300)
			client:Request("POST", client:ProjectPath("/commands/" .. HttpService:UrlEncode(commandId) .. "/ack"), {
				status = success and "done" or "failed",
				success = success,
				ok = success,
				result = text,
				message = text,
				error = (not success) and text or nil,
				serverId = serverId,
			}, { idempotencyKey = "ack-" .. commandId, maxRetries = 2 })
		end
	end
	-- Erledigte IDs nach 10 Minuten vergessen (Speicher begrenzen)
	for id, at in pairs(handledCommands) do
		if os.clock() - at > 600 then
			handledCommands[id] = nil
		end
	end
end

-- ------------------------------------------------------------------------------------------ Konfiguration

-- Übersetzt camelCase-Felder des Backends in die Schlüssel von Framework:ApplyRemoteConfig.
local function normalizeAntiCheat(source)
	if type(source) ~= "table" then
		return nil
	end
	local modules = nil
	if type(source.modules) == "table" or type(source.Modules) == "table" then
		modules = {}
		for name, value in pairs(source.modules or source.Modules) do
			if type(name) == "string" and type(value) == "table" then
				modules[string.upper(string.sub(name, 1, 1)) .. string.sub(name, 2)] = { Enabled = field(value, "enabled", "Enabled") }
			end
		end
	end
	return {
		Enabled = field(source, "enabled", "Enabled"),
		DetectionMode = (function()
			local mode = field(source, "detectionMode", "mode", "DetectionMode")
			if type(mode) ~= "string" then
				return nil
			end
			mode = string.lower(mode)
			return mode == "enforce" and "Enforce" or (mode == "monitor" and "Monitor" or nil)
		end)(),
		AutomaticActions = field(source, "automaticActions", "autoActions", "AutomaticActions"),
		Modules = modules,
	}
end

function SyncManager:FetchConfig()
	if not isConnected() then
		return false
	end
	local ok, data = api():Request("GET", api():ProjectPath("/config"), nil, { maxRetries = 1 })
	if not ok then
		lastError = "Konfiguration konnte nicht geladen werden: " .. tostring(data)
		return false
	end
	local config = unwrap(data)
	config = type(config.config) == "table" and config.config or config
	local partial = { antiCheat = normalizeAntiCheat(config.antiCheat or config.AntiCheat) }
	local applied = framework:ApplyRemoteConfig(partial)
	-- Keine Änderung ist kein Fehler (leere oder unveränderte Konfiguration)
	lastSuccess = os.time()
	if applied then
		log("Info", "Backend-Konfiguration übernommen")
	end
	return true
end

-- ------------------------------------------------------------------------------------------ Status

function SyncManager:GetStatus()
	local authentication = getService("Authentication")
	local client = api()
	local authStatus = authentication and authentication:GetAuthStatus() or {}
	local diagnostics = client and client:GetDiagnostics() or {}
	local updateManager = getService("UpdateManager")
	return {
		connected = authStatus.connected == true,
		state = authStatus.state or "Idle",
		serverId = serverId,
		signing = authStatus.signing == true,
		lastSuccess = math.max(lastSuccess, diagnostics.lastSuccess or 0),
		lastError = lastError or diagnostics.lastError or authStatus.lastError,
		lastErrorCode = diagnostics.lastErrorCode,
		circuitOpen = diagnostics.circuitOpen == true,
		latencyMs = diagnostics.latencyMs or 0,
		baseURL = diagnostics.baseURL,
		queueSizes = {
			events = #queues.events, detections = #queues.detections,
			moderation = #queues.moderation, sessions = #queues.sessions,
		},
		dropped = table.clone(dropped),
		update = updateManager and updateManager:GetVersionInfo() or nil,
	}
end

-- ------------------------------------------------------------------------------------------ Lebenszyklus

function SyncManager:Init(currentFramework)
	framework = currentFramework
	running = true
	startedAt = os.clock()
	local backend = type(currentFramework.Config and currentFramework.Config.Backend) == "table" and currentFramework.Config.Backend or {}
	settings.maxQueue = math.floor(math.clamp(tonumber(backend.MaxQueue) or 500, 10, 5000))
	settings.batchSize = math.floor(math.clamp(tonumber(backend.DetectionBatchSize) or 25, 1, 100))
	settings.syncInterval = math.clamp(tonumber(backend.SyncIntervalSeconds) or 15, 5, 3600)
	settings.heartbeatInterval = math.clamp(tonumber(backend.HeartbeatSeconds) or 30, 10, 3600)
	settings.commandPollInterval = math.clamp(tonumber(backend.CommandPollSeconds) or 10, 5, 600)
	settings.configRefreshInterval = math.clamp(tonumber(backend.ConfigRefreshSeconds) or 300, 60, 3600)
	settings.events = table.clone(DEFAULT_EVENTS)
	if type(backend.Events) == "table" then
		for name, enabled in pairs(backend.Events) do
			if EVENT_TYPES[name] and type(enabled) == "boolean" then
				settings.events[name] = enabled
			end
		end
	end
	settings.severityMap = type(backend.SeverityMap) == "table" and backend.SeverityMap or DEFAULT_SEVERITY_MAP
end

local function every(interval, fn)
	task.spawn(function()
		while running do
			task.wait(interval)
			if running and not shuttingDown then
				local ok, err = pcall(fn)
				if not ok then
					log("Error", "Periodische Aufgabe fehlgeschlagen", { error = tostring(err) })
				end
			end
		end
	end)
end

function SyncManager:Start()
	local backend = type(framework.Config.Backend) == "table" and framework.Config.Backend or {}
	local httpOk, httpEnabled = pcall(function()
		return HttpService.HttpEnabled
	end)
	local authentication = getService("Authentication")
	if backend.Enabled ~= true or not httpOk or httpEnabled ~= true then
		log("Error", "Backend ist deaktiviert – Spiel läuft ohne Synchronisation weiter.", { configured = backend.Enabled == true, httpEnabled = httpEnabled })
		framework:SetServiceStatus(self.Name, "Disabled")
		return
	end
	serverId = authentication and authentication:GetServerId() or game.JobId

	local frames, sampleStart = 0, os.clock()
	table.insert(connections, RunService.Heartbeat:Connect(function()
		frames += 1
		local now = os.clock()
		if now - sampleStart >= 1 then
			currentFps = math.floor(frames / (now - sampleStart) + 0.5)
			frames, sampleStart = 0, now
		end
	end))
	table.insert(connections, Players.PlayerAdded:Connect(function(player)
		if shutdownLock then
			player:Kick("Der Server wird gerade geschlossen.")
		end
	end))

	local eventService = getService("EventService")
	if eventService then
		table.insert(connections, eventService:Connect(Constants.Events.PlayerJoined, onPlayerJoined))
		table.insert(connections, eventService:Connect(Constants.Events.PlayerLeft, onPlayerLeft))
		table.insert(connections, eventService:Connect(Constants.Events.ModerationAction, function(payload)
			if type(payload) == "table" then
				self:QueueModeration(payload.action)
			end
		end))
		table.insert(connections, eventService:Connect(Constants.Events.ConfigChanged, function(payload)
			self:QueueEvent("ConfigurationUpdated", payload)
		end))
		-- Erst nach bestätigter Verbindung: Start-Ereignisse, Konfiguration, Version, wartende Spieler
		table.insert(connections, eventService:Connect("BackendConnected", function()
			task.spawn(function()
				self:QueueEvent("ProjectConnected", { serverId = serverId })
				self:QueueEvent("ServerStarted", { serverId = serverId, maxPlayers = Players.MaxPlayers })
				self:FetchConfig()
				if not versionReported then
					local updateManager = getService("UpdateManager")
					if updateManager then
						versionReported = updateManager:ReportVersion()
					end
				end
				-- Spieler, die vor der Verbindung beigetreten sind, nachträglich prüfen. Wartende Join-Einträge
				-- entfernen, damit der Join nicht zusätzlich aus der Queue ein zweites Mal gesendet wird.
				for index = #queues.sessions, 1, -1 do
					if queues.sessions[index].body.action == "join" then
						table.remove(queues.sessions, index)
					end
				end
				for _, player in ipairs(Players:GetPlayers()) do
					onPlayerJoined({ userId = player.UserId })
				end
				self:Heartbeat()
				self:Flush(false)
			end)
		end))
	end

	if not boundClose then
		boundClose = true
		game:BindToClose(function()
			shuttingDown = true
			if not isConnected() then
				return
			end
			for _, player in ipairs(Players:GetPlayers()) do
				onPlayerLeft({ userId = player.UserId, name = player.Name })
			end
			self:QueueEvent("ServerShutdown", { serverId = serverId })
			self:Flush(true)
			api():Request("POST", api():ProjectPath("/servers/" .. HttpService:UrlEncode(serverId) .. "/shutdown"),
				{ reason = "BindToClose", serverId = serverId }, { maxRetries = 0, timeoutOverride = 5 })
		end)
	end

	every(settings.syncInterval, function() self:Flush(false) end)
	every(settings.heartbeatInterval, function() self:Heartbeat() end)
	every(settings.commandPollInterval, function() self:PollCommands() end)
	every(settings.configRefreshInterval, function() self:FetchConfig() end)
end

function SyncManager:Destroy()
	running = false
	for _, connection in ipairs(connections) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	table.clear(connections)
	for name in pairs(queues) do
		table.clear(queues[name])
	end
	table.clear(handledCommands)
	framework = nil
end

return SyncManager
]=])
add("ServerScriptService/Headcraft/Backend/UpdateManager", "ModuleScript", 2036396130, [=[
--!strict
-- Versionsprüfung gegen das Backend (GET /projects/:projectId/version) und Meldung der installierten
-- Version (POST /projects/:projectId/version/report). Ein Pflicht-Update wird als Failed-Status und im Log
-- sichtbar, beendet den Server aber nicht eigenmächtig.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local UpdateManager = {
	Name = "UpdateManager",
	Dependencies = { "APIClient", "Authentication" },
}

local CHECK_INTERVAL = 1800

local framework: any
local running = true
local current = "1.0.0"
local latest: string? = nil
local minimum: string? = nil
local changelogUrl: string? = nil
local critical = false
local outdated = false
local updateRequired = false
local lastChecked = 0
local lastError: string? = nil

local function parseVersion(value: any): { number }?
	if type(value) ~= "string" then
		return nil
	end
	local major, minor, patch = string.match(value, "^v?(%d+)%.(%d+)%.(%d+)")
	if not major then
		return nil
	end
	return { tonumber(major) :: number, tonumber(minor) :: number, tonumber(patch) :: number }
end

local function compareVersions(left: string, right: string): number?
	local a, b = parseVersion(left), parseVersion(right)
	if not a or not b then
		return nil
	end
	for index = 1, 3 do
		if a[index] ~= b[index] then
			return a[index] < b[index] and -1 or 1
		end
	end
	return 0
end

local function field(source: any, ...: string): any
	if type(source) ~= "table" then
		return nil
	end
	for _, name in ipairs({ ... }) do
		if source[name] ~= nil then
			return source[name]
		end
	end
	return nil
end

local function connected(): boolean
	local authentication = framework and framework:TryGetService("Authentication")
	return authentication ~= nil and authentication:IsConnected() == true
end

function UpdateManager:Init(currentFramework: any)
	framework = currentFramework
	current = tostring(currentFramework.Version or "1.0.0")
end

function UpdateManager:Start()
	local backend = type(framework.Config.Backend) == "table" and framework.Config.Backend or {}
	local httpOk, enabled = pcall(function()
		return HttpService.HttpEnabled
	end)
	if backend.Enabled ~= true or not httpOk or enabled ~= true then
		framework:SetServiceStatus(self.Name, "Disabled")
		return
	end
	while running do
		if connected() then
			self:CheckVersion()
			task.wait(CHECK_INTERVAL)
		else
			task.wait(15)
		end
	end
end

function UpdateManager:GetVersionInfo(): { [string]: any }
	return {
		current = current, latest = latest, minimum = minimum, changelogUrl = changelogUrl,
		critical = critical, outdated = outdated, updateRequired = updateRequired,
		lastChecked = lastChecked, lastError = lastError,
	}
end

function UpdateManager:CheckVersion(): boolean
	local client = framework:TryGetService("APIClient")
	if not client then
		return false
	end
	local ok, data, status = client:Request("GET", client:ProjectPath("/version?current=" .. HttpService:UrlEncode(current)), nil, { maxRetries = 1 })
	if not ok or type(data) ~= "table" then
		lastError = tostring(data)
		framework.Log:Warn("UpdateManager", "Versionscheck fehlgeschlagen", { reason = lastError, status = status })
		return false
	end
	local info = type(data.data) == "table" and data.data or data
	latest = field(info, "latest", "latestVersion", "frameworkVersion")
	minimum = field(info, "minimum", "minimumVersion", "minVersion")
	local url = field(info, "changelogUrl", "changelog")
	changelogUrl = type(url) == "string" and string.sub(url, 1, 500) or nil
	critical = field(info, "critical", "mandatory") == true
	lastChecked = os.time()
	lastError = nil

	local latestCmp = type(latest) == "string" and compareVersions(current, latest) or nil
	local minimumCmp = type(minimum) == "string" and compareVersions(current, minimum) or nil
	outdated = latestCmp ~= nil and latestCmp < 0
	updateRequired = (minimumCmp ~= nil and minimumCmp < 0) or (critical and outdated)
		or field(info, "compatible") == false

	if updateRequired then
		framework:SetServiceStatus(self.Name, "Failed")
		framework.Log:Error("UpdateManager", "Diese Version ist nicht mehr zulässig – bitte den Installer erneut ausführen.", {
			current = current, latest = latest, minimum = minimum,
		})
	else
		framework:SetServiceStatus(self.Name, "Ok")
		if outdated then
			framework.Log:Warn("UpdateManager", "Eine neuere Version ist verfügbar", { current = current, latest = latest })
		end
	end
	return true
end

-- Meldet Framework- und Modulversionen (installierte Version aus dem Installer-Attribut).
function UpdateManager:ReportVersion(): boolean
	local client = framework:TryGetService("APIClient")
	local authentication = framework:TryGetService("Authentication")
	if not client or not authentication then
		return false
	end
	local root = ServerScriptService:FindFirstChild("Headcraft")
	local modules = {}
	for name, state in pairs(framework:GetStatus()) do
		if type(state) == "string" then
			modules[name] = state
		end
	end
	local ok = client:Request("POST", client:ProjectPath("/version/report"), {
		serverId = authentication:GetServerId(),
		placeId = tostring(game.PlaceId),
		frameworkVersion = current,
		installedVersion = root and root:GetAttribute("HeadcraftVersion") or current,
		sharedVersion = require(ReplicatedStorage.Headcraft.Shared.Constants).Version,
		modules = modules,
	}, { maxRetries = 1 })
	return ok == true
end

function UpdateManager:Destroy()
	running = false
	framework = nil
end

return UpdateManager
]=])
add("ServerScriptService/Headcraft/Bootstrap", "Script", 2152933576, [=[
--!strict
local root = script.Parent

-- Als Paket (z. B. aus der Toolbox) liegt das Framework zunächst im Workspace.
-- Es startet erst, wenn der Ordner in ServerScriptService verschoben wurde.
if not script:IsDescendantOf(game:GetService("ServerScriptService")) then
	return
end

if root:GetAttribute("HeadcraftStarted") == true then
	return
end
root:SetAttribute("HeadcraftStarted", true)

local ok, FrameworkOrError = pcall(function()
	return require(root.Core.Framework)
end)
if not ok then
	warn("Headcraft: Framework konnte nicht geladen werden: " .. tostring(FrameworkOrError))
	return
end

local startOk, startError = pcall(FrameworkOrError.Start, FrameworkOrError)
if not startOk then
	warn("Headcraft: Start fehlgeschlagen: " .. tostring(startError))
end
]=])
add("ServerScriptService/Headcraft/Commands/CommandExecutor", "ModuleScript", 1114808897, [=[
--!nonstrict
-- Führt Commands serverseitig aus: Parsing, Rechte, Argumenttypen, pcall,
-- History, Admin-Log und CommandExecuted-Event. Client-Eingaben bleiben
-- überall untrusted und werden erneut geprüft.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)
local Maid = require(Shared.Utilities.Maid)

local CommandExecutor = {
	Name = "CommandExecutor",
	Dependencies = { "CommandParser", "TypeRegistry", "PermissionChecker", "CommandRegistry" },
}

local HISTORY_GLOBAL = 100
local HISTORY_USER = 20
local MAX_ARGS = 20
local MAX_TEXT = 500
local SOURCES = { Chat = true, UI = true, Console = true, Test = true }

local function hasPermissionRequirement(permission: any): boolean
	if permission == nil or permission == "" then
		return false
	end
	if type(permission) == "table" then
		return #permission > 0
	end
	return true
end

local framework: any
local maid: any
local globalHistory = Ring.new(HISTORY_GLOBAL)
local userHistory: { [number]: any } = {}

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function normalizeExecutorId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		return value.UserId
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	return nil
end

local function makeResult(success: boolean, message: string, data: any?): any
	return {
		success = success,
		message = Util.truncate(message, 500),
		data = data,
	}
end

local function recordHistory(executorId: number, commandName: string, rawText: string,
	success: boolean, message: string, source: string)
	local entry = {
		userId = executorId,
		commandName = commandName,
		rawText = rawText,
		success = success,
		message = message,
		source = source,
		timestamp = os.time(),
	}
	globalHistory:Push(entry)
	local ring = userHistory[executorId]
	if ring == nil then
		ring = Ring.new(HISTORY_USER)
		userHistory[executorId] = ring
	end
	ring:Push(entry)
end

local function writeLog(level: string, commandName: string, message: string, data: any)
	if framework == nil or type(framework.Log) ~= "table" or type(framework.Log.Write) ~= "function" then
		return
	end
	local ok, err = pcall(function()
		framework.Log:Write("Admin", level, commandName, Util.truncate(message, 400), data)
	end)
	if not ok and type(framework.Log.Warn) == "function" then
		pcall(function()
			framework.Log:Warn("CommandExecutor", "Admin-Log fehlgeschlagen", { error = tostring(err) })
		end)
	end
end

local function fireEvent(executorId: number, commandName: string, rawText: string,
	success: boolean, message: string)
	local eventService = getService("EventService")
	if eventService == nil or type(eventService.Fire) ~= "function" then
		return
	end
	pcall(function()
		eventService:Fire(Constants.Events.CommandExecuted, {
			userId = executorId,
			commandName = commandName,
			rawText = rawText,
			success = success,
			message = message,
		})
	end)
end

local function pushChatResult(player: Player?, success: boolean, message: string, alreadyReplied: boolean)
	if alreadyReplied or player == nil then
		return
	end
	local remote = getService("RemoteService")
	if remote == nil or type(remote.Push) ~= "function" then
		return
	end
	pcall(function()
		remote:Push(player, Constants.Channels.Toast, {
			kind = success and "success" or "error",
			title = "Command",
			message = Util.truncate(message, 400),
		})
	end)
end

function CommandExecutor:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		userHistory[player.UserId] = nil
	end))
end

function CommandExecutor:Execute(executorValue: any, text: any, sourceValue: any): any
	local executorId = normalizeExecutorId(executorValue)
	if executorId == nil then
		return makeResult(false, "Ungültige Spielerkennung.")
	end
	if type(text) ~= "string" or #text == 0 or #text > MAX_TEXT then
		return makeResult(false, "Der Befehl ist ungültig oder zu lang.")
	end
	local source = (type(sourceValue) == "string" and SOURCES[sourceValue] == true) and sourceValue or "Console"

	local parser = getService("CommandParser")
	if parser == nil or type(parser.Parse) ~= "function" then
		return makeResult(false, "Das Befehlssystem ist noch nicht bereit.")
	end
	local parseOk, parsed = pcall(parser.Parse, parser, text)
	if not parseOk or type(parsed) ~= "table" or type(parsed.name) ~= "string" or parsed.name == "" then
		return makeResult(false, "Der Befehl konnte nicht gelesen werden.")
	end

	local registry = getService("CommandRegistry")
	if registry == nil or type(registry.Get) ~= "function" then
		return makeResult(false, "Das Befehlssystem ist noch nicht bereit.")
	end
	local lookupOk, definition = pcall(registry.Get, registry, parsed.name)
	if not lookupOk or type(definition) ~= "table" or type(definition.Run) ~= "function" then
		return makeResult(false, "Unbekannter Command: " .. parsed.name)
	end
	local commandName = type(definition.Name) == "string" and definition.Name or parsed.name

	-- Rechteprüfung ausschließlich serverseitig; ein fehlender Checker sperrt
	-- alle Commands mitPermission-Anforderung (fail closed).
	local checker = getService("PermissionChecker")
	if checker ~= nil and type(checker.CanExecuteCommand) == "function" then
		local checkOk, allowed, reason = pcall(checker.CanExecuteCommand, checker, executorId, definition)
		if not checkOk then
			return makeResult(false, "Die Berechtigung konnte nicht geprüft werden.")
		end
		if allowed ~= true then
			local message = type(reason) == "string" and reason or "Dir fehlt die Berechtigung für diesen Befehl."
			recordHistory(executorId, commandName, text, false, message, source)
			writeLog("Warn", commandName, message, { userId = executorId, source = source })
			fireEvent(executorId, commandName, text, false, message)
			return makeResult(false, message)
		end
	elseif hasPermissionRequirement(definition.Permission) then
		return makeResult(false, "Das Berechtigungssystem ist nicht verfügbar.")
	end

	local executorPlayer = Players:GetPlayerByUserId(executorId)
	local replies: { string } = {}
	local context = {
		Executor = executorPlayer,
		ExecutorId = executorId,
		Framework = framework,
		Source = source,
		PermissionChecker = checker,
		Reply = function(value: any)
			local message = tostring(value or "")
			table.insert(replies, message)
			if source ~= "Chat" then
				return
			end
			local remote = getService("RemoteService")
			if remote == nil or type(remote.Push) ~= "function" then
				return
			end
			pcall(function()
				remote:Push(executorPlayer, Constants.Channels.Toast, {
					kind = "info",
					title = "Command",
					message = Util.truncate(message, 400),
				})
			end)
		end,
	}

	-- Argumente nach Definition auflösen. Rest-Argumente werden zu einem
	-- String zusammengefügt (Anführungszeichen hat der Parser schon entfernt).
	local typeRegistry = getService("TypeRegistry")
	local rawArgs = type(parsed.rawArgs) == "table" and parsed.rawArgs or {}
	local argDefinitions = type(definition.Args) == "table" and definition.Args or {}
	if #argDefinitions > MAX_ARGS then
		return makeResult(false, "Dieser Command hat zu viele Argumente.")
	end

	local args: { [string]: any } = {}
	-- Token-Zeiger statt fester Position: Ein optionales Argument, dessen Token nicht zum Typ passt,
	-- wird übersprungen und das Token dem nächsten Argument überlassen
	-- (z. B. "ban Spieler Spam im Chat" → keine Dauer, Grund "Spam im Chat").
	local cursor = 1
	for index, argDef in ipairs(argDefinitions) do
		if type(argDef) == "table" and type(argDef.Name) == "string" and argDef.Name ~= "" then
			local raw = nil
			if argDef.Rest == true then
				local parts = {}
				for tokenIndex = cursor, #rawArgs do
					table.insert(parts, tostring(rawArgs[tokenIndex]))
				end
				if #parts > 0 then
					raw = table.concat(parts, " ")
				end
				cursor = #rawArgs + 1
			else
				raw = rawArgs[cursor]
				local hasLaterArgs = argDefinitions[index + 1] ~= nil
				if raw ~= nil and argDef.Required ~= true and hasLaterArgs and typeRegistry ~= nil then
					local optionalType = typeRegistry:Get(type(argDef.Type) == "string" and argDef.Type or "string")
					if optionalType ~= nil and type(optionalType.Parse) == "function" then
						local callOk, fits = pcall(optionalType.Parse, raw, context)
						if not callOk or fits ~= true then
							raw = nil -- passt nicht → Argument auslassen, Token bleibt für das nächste
						end
					end
				end
				if raw ~= nil then
					cursor += 1
				end
			end

			if raw == nil then
				if argDef.Required == true then
					local message = "Fehlendes Argument: " .. argDef.Name .. "."
					recordHistory(executorId, commandName, text, false, message, source)
					writeLog("Warn", commandName, message, { userId = executorId, source = source })
					fireEvent(executorId, commandName, text, false, message)
					return makeResult(false, message)
				end
				args[argDef.Name] = argDef.Default
				continue
			end

			local typeName = type(argDef.Type) == "string" and argDef.Type or "string"
			local argType = nil
			if typeRegistry ~= nil and type(typeRegistry.Get) == "function" then
				argType = typeRegistry:Get(typeName)
			end
			if argType == nil or type(argType.Parse) ~= "function" then
				local message = "Unbekannter Argumenttyp: " .. typeName
				recordHistory(executorId, commandName, text, false, message, source)
				writeLog("Error", commandName, message, { userId = executorId, source = source })
				fireEvent(executorId, commandName, text, false, message)
				return makeResult(false, message)
			end

			-- Typ-Funktionen haben die Signatur Parse(raw, context) (CONTRACT §7), kein Methodenaufruf.
			local callOk, parseOk, value = pcall(argType.Parse, raw, context)
			if not callOk then
				local message = "Argument " .. argDef.Name .. " konnte nicht gelesen werden."
				recordHistory(executorId, commandName, text, false, message, source)
				writeLog("Error", commandName, message, { userId = executorId, source = source, error = tostring(parseOk) })
				fireEvent(executorId, commandName, text, false, message)
				return makeResult(false, message)
			end
			if parseOk ~= true then
				local message = type(value) == "string" and value or ("Ungültiges Argument: " .. argDef.Name)
				recordHistory(executorId, commandName, text, false, message, source)
				writeLog("Warn", commandName, message, { userId = executorId, source = source })
				fireEvent(executorId, commandName, text, false, message)
				return makeResult(false, message)
			end
			args[argDef.Name] = value
		end
	end

	local runOk, success, message, data = pcall(definition.Run, context, args)
	if not runOk then
		local detail = "Command " .. commandName .. " ist fehlgeschlagen: " .. Util.truncate(tostring(success), 200)
		recordHistory(executorId, commandName, text, false, detail, source)
		writeLog("Error", commandName, detail, { userId = executorId, source = source, error = tostring(success) })
		fireEvent(executorId, commandName, text, false, detail)
		pushChatResult(source == "Chat" and executorPlayer or nil, false, detail, #replies > 0)
		return makeResult(false, detail)
	end

	local finalMessage = type(message) == "string" and message
		or (success == true and "Command ausgeführt." or "Der Command wurde abgelehnt.")
	finalMessage = Util.truncate(finalMessage, 500)
	recordHistory(executorId, commandName, text, success == true, finalMessage, source)
	writeLog(success == true and "Info" or "Warn", commandName, finalMessage, { userId = executorId, source = source })
	fireEvent(executorId, commandName, text, success == true, finalMessage)
	pushChatResult(source == "Chat" and executorPlayer or nil, success == true, finalMessage, #replies > 0)
	return makeResult(success == true, finalMessage, data)
end

function CommandExecutor:GetHistory(limit: number?): { any }
	local values = globalHistory:ToArray(true)
	if type(limit) == "number" then
		local count = math.clamp(math.floor(limit), 0, HISTORY_GLOBAL)
		while #values > count do
			table.remove(values)
		end
	end
	return values
end

function CommandExecutor:GetUserHistory(userId: number, limit: number?): { any }
	if type(userId) ~= "number" then
		return {}
	end
	local ring = userHistory[userId]
	if ring == nil then
		return {}
	end
	local values = ring:ToArray(true)
	if type(limit) == "number" then
		local count = math.clamp(math.floor(limit), 0, HISTORY_USER)
		while #values > count do
			table.remove(values)
		end
	end
	return values
end

function CommandExecutor:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	table.clear(userHistory)
	globalHistory:Clear()
	framework = nil
end

return CommandExecutor
]=])
add("ServerScriptService/Headcraft/Commands/CommandParser", "ModuleScript", 881936536, [=[
--!strict
-- CommandParser: zerlegt Befehlstexte in Name und Argumente.
-- Die Tokenisierung arbeitet bytegenau: UTF-8-Sequenzen bleiben erhalten und
-- ungültige Bytes vom Client erzeugen keinen Fehler (kein utf8.codes).

local CommandParser = {
	Name = "CommandParser",
	Dependencies = {},
}

type ParsedCommand = {
	name: string,
	rawArgs: { string },
}

local DEFAULT_PREFIX = ";"
local MAX_PREFIX = 8
local MAX_TEXT = 500
local MAX_TOKENS = 50

local framework: any = nil
local fallbackPrefix: string = DEFAULT_PREFIX

local function trim(value: string): string
	return (string.gsub(value, "^%s*(.-)%s*$", "%1"))
end

local function isWhitespace(byte: number): boolean
	return byte == 0x20 or (byte >= 0x09 and byte <= 0x0D)
end

-- Bytes statt Codepoints: 0x22 (") und 0x5C (\) kommen in UTF-8-
-- Fortsetzungsbytes (0x80..0xBF) nie vor, die Erkennung bleibt also korrekt.
local function tokenize(text: string): { string }
	local tokens: { string } = {}
	local buffer: { string } = {}
	local quoted = false
	local escaped = false
	local hasContent = false

	local function finishToken()
		if hasContent then
			table.insert(tokens, table.concat(buffer))
			table.clear(buffer)
			hasContent = false
		end
	end

	local length = #text
	if length > MAX_TEXT then
		return tokens
	end
	local index = 1
	while index <= length do
		if #tokens >= MAX_TOKENS then
			break
		end
		local byte = string.byte(text, index)
		if escaped then
			table.insert(buffer, string.sub(text, index, index))
			escaped = false
			hasContent = true
		elseif byte == 0x5C then
			escaped = true
			hasContent = true
		elseif byte == 0x22 then
			quoted = not quoted
			hasContent = true
		elseif not quoted and isWhitespace(byte) then
			finishToken()
		else
			table.insert(buffer, string.sub(text, index, index))
			hasContent = true
		end
		index += 1
	end
	if escaped then
		table.insert(buffer, "\\")
		hasContent = true
	end
	finishToken()
	return tokens
end

function CommandParser:Init(currentFramework: any)
	framework = currentFramework
end

-- Präfix wird bei jedem Aufruf gelesen, damit eine Änderung über
-- Framework:ApplyRemoteConfig sofort wirkt.
function CommandParser:GetPrefix(): string
	if framework ~= nil and type(framework.Config) == "table" then
		local admin = framework.Config.Admin
		if type(admin) == "table" and type(admin.Prefix) == "string" then
			local value = admin.Prefix
			if #value >= 1 and #value <= MAX_PREFIX then
				fallbackPrefix = value
			end
		end
	end
	return fallbackPrefix
end

function CommandParser:SetPrefix(value: any): boolean
	if type(value) ~= "string" or #value < 1 or #value > MAX_PREFIX then
		return false
	end
	fallbackPrefix = value
	if framework ~= nil and type(framework.Config) == "table" then
		local admin = framework.Config.Admin
		if type(admin) == "table" then
			admin.Prefix = value
		end
	end
	return true
end

function CommandParser:HasPrefix(text: string): boolean
	if type(text) ~= "string" then
		return false
	end
	local prefix = self:GetPrefix()
	if prefix == "" then
		return false
	end
	return string.sub(trim(text), 1, #prefix) == prefix
end

-- Präfix ist optional: UI-Konsolen senden ohne Präfix, Chat mit Präfix.
function CommandParser:Parse(text: string): ParsedCommand?
	if type(text) ~= "string" or #text > MAX_TEXT then
		return nil
	end
	local body = trim(text)
	if body == "" then
		return nil
	end
	local prefix = self:GetPrefix()
	if prefix ~= "" and string.sub(body, 1, #prefix) == prefix then
		body = string.sub(body, #prefix + 1)
	end
	local tokens = tokenize(body)
	local name = tokens[1]
	if name == nil or name == "" then
		return nil
	end
	table.remove(tokens, 1)
	return { name = string.lower(name), rawArgs = tokens }
end

function CommandParser:Tokenize(text: string): { string }
	if type(text) ~= "string" then
		return {}
	end
	return tokenize(text)
end

return CommandParser
]=])
add("ServerScriptService/Headcraft/Commands/CommandRegistry", "ModuleScript", 432387675, [=[
--!strict
-- Verwaltet Command-Definitionen, lädt die Definitions-Module serverseitig,
-- verdrahtet Remotes/Chat und liefert Autocomplete sowie Admin-Requests.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)

local CommandRegistry = {
	Name = "CommandRegistry",
	Dependencies = { "CommandParser", "TypeRegistry", "PermissionChecker" },
}

local MAX_SUGGESTIONS = 50
local MAX_DEFINITION_MODULES = 64
local MAX_ALIASES = 16
local MAX_ARGS = 20

local framework: any
local maid: any
local started = false
local commandsByName: { [string]: any } = {}
local aliases: { [string]: string } = {}
local chatConnections: { [number]: any } = {}

local function normalized(value: string): string
	return string.lower((string.gsub(value, "^%s*(.-)%s*$", "%1")))
end

local function beginsWith(value: string, partial: string): boolean
	return string.sub(string.lower(value), 1, #partial) == string.lower(partial)
end

local function quoteToken(value: string): string
	local needsQuotes = false
	for index = 1, #value do
		local byte = string.byte(value, index)
		if byte == 0x20 or (byte >= 0x09 and byte <= 0x0D) or byte == 0x22 or byte == 0x5C then
			needsQuotes = true
			break
		end
	end
	if not needsQuotes then
		return value
	end
	return string.format("%q", value)
end

local function copyList(values: any, limit: number): { string }
	local result: { string } = {}
	if type(values) ~= "table" then
		return result
	end
	for _, value in ipairs(values) do
		if #result >= limit then
			break
		end
		if type(value) == "string" and value ~= "" then
			table.insert(result, value)
		end
	end
	return result
end

local function serializable(value: any): any?
	local valueType = type(value)
	if valueType == "string" or valueType == "number" or valueType == "boolean" then
		return value
	end
	return nil
end

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function log(level: string, message: string, data: any?)
	if framework == nil or type(framework.Log) ~= "table" then
		return
	end
	local method = framework.Log[level]
	if type(method) ~= "function" then
		return
	end
	pcall(function()
		method(framework.Log, "CommandRegistry", message, data)
	end)
end

function CommandRegistry:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	table.clear(commandsByName)
	table.clear(aliases)
	table.clear(chatConnections)
	started = false
end

function CommandRegistry:Register(definition: any): (boolean, string?)
	if type(definition) ~= "table" or type(definition.Name) ~= "string" then
		return false, "Eine Command-Definition benötigt einen Namen."
	end
	local name = normalized(definition.Name)
	if name == "" or string.match(name, "^[%w_]+$") == nil or #name > 64 then
		return false, "Ungültiger Command-Name."
	end
	if type(definition.Run) ~= "function" then
		return false, "Eine Command-Definition benötigt Run."
	end
	if commandsByName[name] ~= nil or aliases[name] ~= nil then
		return false, "Dieser Command-Name ist bereits registriert."
	end
	if definition.Aliases ~= nil and type(definition.Aliases) ~= "table" then
		return false, "Aliases muss eine Liste sein."
	end
	if definition.Args ~= nil and type(definition.Args) ~= "table" then
		return false, "Args muss eine Liste sein."
	end

	local aliasList = copyList(definition.Aliases, MAX_ALIASES)
	if type(definition.Aliases) == "table" and #aliasList < #definition.Aliases then
		return false, "Zu viele Aliase."
	end
	local seenAliases: { [string]: boolean } = {}
	for _, alias in aliasList do
		local aliasName = normalized(alias)
		if aliasName == "" or #aliasName > 64 or string.match(aliasName, "^[%w_]+$") == nil then
			return false, "Ungültiger Alias."
		end
		if seenAliases[aliasName] == true then
			return false, "Ein Alias ist doppelt angegeben."
		end
		seenAliases[aliasName] = true
		if aliasName == name or commandsByName[aliasName] ~= nil or aliases[aliasName] ~= nil then
			return false, "Ein Alias kollidiert mit einem bestehenden Command."
		end
	end

	local argList: { any } = {}
	if type(definition.Args) == "table" then
		for _, arg in ipairs(definition.Args) do
			if #argList >= MAX_ARGS then
				return false, "Zu viele Argumente."
			end
			if type(arg) ~= "table" or type(arg.Name) ~= "string" or arg.Name == "" then
				return false, "Ein Argument benötigt einen Namen."
			end
			table.insert(argList, arg)
		end
	end

	local permission = definition.Permission
	if permission ~= nil and type(permission) ~= "string" and type(permission) ~= "table" then
		return false, "Ungültige Permission."
	end

	-- Kopie statt Mutation des gemeinsam genutzten Definitions-Moduls.
	local copy: { [string]: any } = {}
	for key, value in pairs(definition) do
		copy[key] = value
	end
	copy.Name = name
	copy.Aliases = aliasList
	copy.Args = argList
	copy.Category = type(definition.Category) == "string" and definition.Category or "Allgemein"
	copy.Description = type(definition.Description) == "string" and definition.Description or "Keine Beschreibung verfügbar."

	commandsByName[name] = copy
	for _, alias in aliasList do
		aliases[normalized(alias)] = name
	end
	return true, nil
end

function CommandRegistry:Unregister(name: string): boolean
	if type(name) ~= "string" then
		return false
	end
	local canonical = normalized(name)
	canonical = aliases[canonical] or canonical
	local definition = commandsByName[canonical]
	if definition == nil then
		return false
	end
	for _, alias in definition.Aliases do
		if aliases[normalized(alias)] == canonical then
			aliases[normalized(alias)] = nil
		end
	end
	commandsByName[canonical] = nil
	return true
end

function CommandRegistry:Get(nameOrAlias: string): any?
	if type(nameOrAlias) ~= "string" then
		return nil
	end
	local key = normalized(nameOrAlias)
	return commandsByName[aliases[key] or key]
end

function CommandRegistry:GetAll(): { any }
	local result: { any } = {}
	for _, definition in commandsByName do
		table.insert(result, definition)
	end
	table.sort(result, function(left, right)
		return left.Name < right.Name
	end)
	return result
end

function CommandRegistry:GetForUser(userId: number): { any }
	local checker = getService("PermissionChecker")
	local result: { any } = {}
	for _, definition in self:GetAll() do
		local permission = definition.Permission
		if permission == nil or permission == "" or (type(permission) == "table" and #permission == 0) then
			table.insert(result, definition)
		elseif checker ~= nil and type(checker.CanExecuteCommand) == "function" then
			local ok, allowed = pcall(checker.CanExecuteCommand, checker, userId, definition)
			if ok and allowed == true then
				table.insert(result, definition)
			end
		end
	end
	return result
end

function CommandRegistry:_registerDefinitionValue(value: any, sourceName: string): number
	local count = 0
	if type(value) ~= "table" then
		log("Warn", "Definitions-Modul liefert keine Tabelle: " .. sourceName)
		return count
	end
	if type(value.Name) == "string" and type(value.Run) == "function" then
		local ok, err = self:Register(value)
		if ok then
			return 1
		end
		log("Warn", "Command " .. tostring(value.Name) .. " abgelehnt: " .. tostring(err))
		return count
	end
	for _, definition in ipairs(value) do
		if type(definition) == "table" then
			local ok, err = self:Register(definition)
			if ok then
				count += 1
			else
				log("Warn", "Command aus " .. sourceName .. " abgelehnt: " .. tostring(err))
			end
		end
	end
	if count == 0 then
		for _, definition in pairs(value) do
			if type(definition) == "table" and type(definition.Name) == "string" then
				local ok = self:Register(definition)
				if ok then
					count += 1
				end
			end
		end
	end
	return count
end

function CommandRegistry:_loadDefinitions()
	local folder = script.Parent:FindFirstChild("Definitions")
	if folder == nil then
		log("Debug", "Kein Definitions-Ordner vorhanden – Registry startet leer.")
		return
	end
	local modules: { Instance } = {}
	if folder:IsA("ModuleScript") then
		table.insert(modules, folder)
	else
		for _, child in folder:GetChildren() do
			if #modules >= MAX_DEFINITION_MODULES then
				log("Warn", "Zu viele Definitions-Module – weitere ignoriert.")
				break
			end
			if child:IsA("ModuleScript") then
				table.insert(modules, child)
			end
		end
	end
	table.sort(modules, function(left, right)
		return left.Name < right.Name
	end)

	local registered = 0
	for _, moduleScript in ipairs(modules) do
		local ok, value = pcall(require, moduleScript)
		if not ok then
			log("Warn", "Definitions-Modul " .. moduleScript.Name .. " konnte nicht geladen werden: " .. tostring(value))
		else
			registered += self:_registerDefinitionValue(value, moduleScript.Name)
		end
	end
	log("Info", string.format("%d Commands aus %d Definitions-Modulen geladen.", registered, #modules))
end

local function buildSuggestions(self: any, player: Player, text: any): any
	if type(text) ~= "string" or #text > 500 then
		return { suggestions = {} }
	end
	local parser = getService("CommandParser")
	local prefix = ";"
	if parser ~= nil and type(parser.GetPrefix) == "function" then
		local ok, value = pcall(parser.GetPrefix, parser)
		if ok and type(value) == "string" and value ~= "" then
			prefix = value
		end
	end

	local rest = string.gsub(text, "^%s+", "")
	if string.sub(rest, 1, #prefix) == prefix then
		rest = string.sub(rest, #prefix + 1)
	end
	rest = string.gsub(rest, "^%s+", "")
	if string.gsub(rest, "%s", "") == "" then
		return { suggestions = {} }
	end
	local endsWithSpace = string.match(rest, "%s$") ~= nil
	local tokens: { string } = {}
	if parser ~= nil and type(parser.Tokenize) == "function" then
		local ok, values = pcall(parser.Tokenize, parser, rest)
		if ok and type(values) == "table" then
			tokens = values
		end
	end

	local allowed = self:GetForUser(player.UserId)
	local suggestions: { any } = {}

	-- Command-Namen zuerst, aber nur erlaubte Commands.
	if #tokens == 0 or (#tokens == 1 and not endsWithSpace) then
		local partial = #tokens == 1 and tostring(tokens[1]) or rest
		for _, definition in ipairs(allowed) do
			if #suggestions >= MAX_SUGGESTIONS then
				break
			end
			if beginsWith(definition.Name, partial) then
				table.insert(suggestions, {
					text = definition.Name,
					display = definition.Name,
					description = definition.Description,
				})
			end
		end
		return { suggestions = suggestions }
	end

	local name = string.lower(tostring(tokens[1]))
	local definition = self:Get(name)
	if definition == nil then
		return { suggestions = {} }
	end
	local isAllowed = false
	-- GetForUser liefert Kopien, daher über den Namen vergleichen (nicht über Tabellenidentität).
	for _, candidate in ipairs(allowed) do
		if candidate.Name == definition.Name then
			isAllowed = true
			break
		end
	end
	if not isAllowed then
		return { suggestions = {} }
	end

	local argDefinitions = type(definition.Args) == "table" and definition.Args or {}
	local argIndex = #tokens - 1 + (endsWithSpace and 1 or 0)
	if argIndex < 1 then
		argIndex = 1
	end
	local argDefinition = argDefinitions[argIndex]
	if argDefinition == nil then
		for _, candidate in ipairs(argDefinitions) do
			if type(candidate) == "table" and candidate.Rest == true then
				argDefinition = candidate
				break
			end
		end
	end
	if type(argDefinition) ~= "table" or type(argDefinition.Type) ~= "string" then
		return { suggestions = {} }
	end

	local typeRegistry = getService("TypeRegistry")
	if typeRegistry == nil or type(typeRegistry.Get) ~= "function" then
		return { suggestions = {} }
	end
	local argType = typeRegistry:Get(argDefinition.Type)
	if argType == nil or type(argType.Suggest) ~= "function" then
		return { suggestions = {} }
	end

	local partial = endsWithSpace and "" or tostring(tokens[#tokens])
	local context = {
		Executor = player,
		ExecutorId = player.UserId,
		Framework = framework,
		Source = "UI",
		Reply = function() end,
	}
	local prefixParts = { definition.Name }
	local previousCount = endsWithSpace and #tokens or (#tokens - 1)
	for tokenIndex = 2, previousCount do
		table.insert(prefixParts, quoteToken(tostring(tokens[tokenIndex])))
	end
	local commandPrefix = table.concat(prefixParts, " ")

	-- Typ-Funktionen haben die Signatur Suggest(partial, context) (CONTRACT §7), kein Methodenaufruf.
	local ok, values = pcall(argType.Suggest, partial, context)
	if ok and type(values) == "table" then
		for _, value in ipairs(values) do
			if #suggestions >= MAX_SUGGESTIONS then
				break
			end
			if type(value) == "table" and type(value.text) == "string" and value.text ~= ""
				and type(value.display) == "string" then
				table.insert(suggestions, {
					text = commandPrefix .. " " .. quoteToken(value.text),
					display = value.display,
					description = type(value.description) == "string" and value.description or nil,
				})
			end
		end
	end
	return { suggestions = suggestions }
end

local function commandSummaries(self: any, player: Player): { any }
	local result: { any } = {}
	for _, definition in ipairs(self:GetForUser(player.UserId)) do
		local args: { any } = {}
		for _, arg in ipairs(definition.Args) do
			if type(arg) == "table" then
				table.insert(args, {
					Name = arg.Name,
					Type = type(arg.Type) == "string" and arg.Type or "string",
					Required = arg.Required == true,
					Description = type(arg.Description) == "string" and arg.Description or "",
					Default = serializable(arg.Default),
					Rest = arg.Rest == true,
				})
			end
		end
		table.insert(result, {
			Name = definition.Name,
			Aliases = copyList(definition.Aliases, MAX_ALIASES),
			Category = definition.Category,
			Description = definition.Description,
			Permission = type(definition.Permission) == "string" and definition.Permission or nil,
			Args = args,
		})
	end
	return result
end

local function commandHistory(): { any }
	local executor = getService("CommandExecutor")
	if executor == nil or type(executor.GetHistory) ~= "function" then
		return {}
	end
	local ok, history = pcall(executor.GetHistory, executor, 100)
	if ok and type(history) == "table" then
		return history
	end
	return {}
end

local function bindChat(self: any, player: Player)
	if chatConnections[player.UserId] ~= nil then
		return
	end
	local connection = player.Chatted:Connect(function(message: any)
		if type(message) ~= "string" then
			return
		end
		local parser = getService("CommandParser")
		local prefix = ";"
		if parser ~= nil and type(parser.GetPrefix) == "function" then
			local ok, value = pcall(parser.GetPrefix, parser)
			if ok and type(value) == "string" and value ~= "" then
				prefix = value
			end
		end
		local trimmed = string.gsub(message, "^%s+", "")
		if string.sub(trimmed, 1, #prefix) ~= prefix then
			return
		end
		local executor = getService("CommandExecutor")
		if executor == nil or type(executor.Execute) ~= "function" then
			return
		end
		pcall(function()
			executor:Execute(player.UserId, message, "Chat")
		end)
	end)
	chatConnections[player.UserId] = connection
	maid:Give(connection)
end

function CommandRegistry:Start()
	if started then
		return
	end
	started = true
	self:_loadDefinitions()

	local remote = getService("RemoteService")
	if remote ~= nil then
		remote:OnCommand(function(player: Player, text: string)
			local executor = getService("CommandExecutor")
			if executor == nil or type(executor.Execute) ~= "function" then
				return { success = false, message = "Das Befehlssystem ist noch nicht bereit." }
			end
			local ok, response = pcall(executor.Execute, executor, player.UserId, text, "UI")
			if not ok or type(response) ~= "table" then
				return { success = false, message = "Der Befehl konnte nicht ausgeführt werden." }
			end
			return response
		end)

		remote:OnAutocomplete(function(player: Player, text: string)
			local ok, response = pcall(buildSuggestions, self, player, text)
			if not ok or type(response) ~= "table" then
				return { suggestions = {} }
			end
			return response
		end)

		remote:OnRequest("GetCommands", "Admin.Panel", function(player: Player)
			local ok, summaries = pcall(commandSummaries, self, player)
			if not ok or type(summaries) ~= "table" then
				return {}
			end
			return summaries
		end)

		remote:OnRequest("GetCommandHistory", "Admin.Panel", function()
			return commandHistory()
		end)
	end

	maid:Give(Players.PlayerAdded:Connect(function(player: Player)
		bindChat(self, player)
	end))
	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		local connection = chatConnections[player.UserId]
		if connection ~= nil then
			pcall(function()
				connection:Disconnect()
			end)
			chatConnections[player.UserId] = nil
		end
	end))
	for _, player in ipairs(Players:GetPlayers()) do
		bindChat(self, player)
	end
end

function CommandRegistry:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	table.clear(chatConnections)
	table.clear(aliases)
	table.clear(commandsByName)
	started = false
	framework = nil
end

return CommandRegistry
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/AntiCheat", "ModuleScript", 4216408506, [=[
--!nonstrict
-- Anti-Cheat-Commands. Alle Dienste werden erst in Run über context.Framework
-- aufgelöst. DetectionManager/RiskManager bleiben die einzigen Schreiber ihrer
-- Daten; die Commands rufen nur deren öffentliche API auf.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}
local MAX_DETECTIONS = 200
local MAX_RISK = 10000

local function tryService(context: any, name: string): any?
	if type(context) ~= "table" or type(context.Framework) ~= "table" then
		return nil
	end
	local framework = context.Framework
	if type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function userIdOf(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	if type(value) == "table" then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
	end
	return nil
end

local function labelOf(value: any): string
	local id = userIdOf(value)
	local name = "Unbekannt"
	if typeof(value) == "Instance" and value:IsA("Player") then
		name = value.Name
	elseif type(value) == "table" and type(value.Name) == "string" then
		name = value.Name
	end
	if id ~= nil then
		return name .. " (" .. tostring(id) .. ")"
	end
	return name
end

local function executorIdOf(context: any): number?
	if type(context) ~= "table" then
		return nil
	end
	local id = userIdOf(context.ExecutorId)
	if id ~= nil then
		return id
	end
	return userIdOf(context.Executor)
end

local function canTarget(context: any, executorId: number, targetId: number): (boolean, string?)
	local checker = type(context) == "table" and context.PermissionChecker or nil
	if checker ~= nil and type(checker.CanTarget) == "function" then
		local ok, allowed, err = pcall(checker.CanTarget, checker, executorId, targetId)
		if ok then
			return allowed == true, type(err) == "string" and err or nil
		end
	end
	local permissionService = tryService(context, "PermissionService")
	if permissionService ~= nil and type(permissionService.CanTarget) == "function" then
		local ok, allowed = pcall(permissionService.CanTarget, permissionService, executorId, targetId)
		if ok then
			return allowed == true, "Du darfst dieses Ziel nicht bearbeiten."
		end
	end
	return false, "Das Berechtigungssystem ist nicht verfügbar."
end

local function clampedLimit(value: any, fallback: number, maximum: number): number
	if type(value) ~= "number" or value ~= value then
		return fallback
	end
	return math.clamp(math.floor(value), 1, maximum)
end

local function formatTimestamp(value: any): string
	if type(value) ~= "number" then
		return "unbekannt"
	end
	local ok, text = pcall(os.date, "!%Y-%m-%d %H:%M:%S", value)
	if ok and type(text) == "string" then
		return text
	end
	return tostring(value)
end

local function formatDetection(detection: any): string
	if type(detection) ~= "table" then
		return "Ungültige Detection."
	end
	local confidence = math.clamp(tonumber(detection.Confidence) or 0, 0, 1) * 100
	return tostring(detection.Id) .. " | " .. tostring(detection.Category)
		.. " | " .. tostring(detection.Severity)
		.. " | " .. string.format("%.0f%%", confidence)
		.. " | User " .. tostring(detection.UserId)
		.. " | " .. formatTimestamp(detection.Timestamp)
end

local function summarize(notes: { string }, successCount: number, total: number, verb: string): (boolean, string)
	local text = verb .. ": " .. tostring(successCount) .. "/" .. tostring(total) .. " erfolgreich."
	if #notes > 0 then
		text = text .. " " .. table.concat(notes, " ")
	end
	return successCount > 0, Util.truncate(text, 500)
end

Definitions[#Definitions + 1] = {
	Name = "anticheat",
	Aliases = { "ac" },
	Category = "AntiCheat",
	Description = "Zeigt den Anti-Cheat-Status oder setzt Modus und Aktivierung.",
	Permission = Constants.Permissions.AntiCheatManage,
	Args = {
		{ Name = "mode", Type = "string", Required = false, Description = "Monitor oder Enforce" },
		{ Name = "enabled", Type = "boolean", Required = false, Description = "An oder aus" },
	},
	Run = function(context: any, args: any)
		local manager = tryService(context, "DetectionManager")
		if manager == nil or type(manager.GetStatus) ~= "function" then
			return false, "DetectionManager ist nicht verfügbar."
		end
		local notes: { string } = {}
		local successCount = 0
		local total = 0
		if args.mode ~= nil then
			total += 1
			-- Groß-/Kleinschreibung egal: "monitor" / "ENFORCE" → kanonische Schreibweise
			local mode = type(args.mode) == "string" and args.mode or ""
			mode = ({ monitor = "Monitor", enforce = "Enforce" })[string.lower(mode)] or mode
			if mode ~= "Monitor" and mode ~= "Enforce" then
				table.insert(notes, "Ungültiger Modus: " .. Util.truncate(mode, 40))
			elseif type(manager.SetMode) ~= "function" then
				table.insert(notes, "Modus kann nicht gesetzt werden.")
			else
				local ok, applied, err = pcall(manager.SetMode, manager, mode)
				if ok and applied == true then
					successCount += 1
				else
					table.insert(notes, ok and tostring(err) or ("Modusfehler: " .. tostring(applied)))
				end
			end
		end
		if args.enabled ~= nil then
			total += 1
			if type(manager.SetEnabled) ~= "function" then
				table.insert(notes, "Aktivierung kann nicht gesetzt werden.")
			else
				local ok = pcall(manager.SetEnabled, manager, args.enabled == true)
				if ok then
					successCount += 1
				else
					table.insert(notes, "Aktivierung konnte nicht gesetzt werden.")
				end
			end
		end
		local statusOk, status = pcall(manager.GetStatus, manager)
		if not statusOk or type(status) ~= "table" then
			return false, "Anti-Cheat-Status konnte nicht gelesen werden."
		end
		local message = "Anti-Cheat: " .. tostring(status.Mode) .. ", "
			.. (status.Enabled == true and "aktiv" or "inaktiv")
			.. ", Module " .. tostring(#status.Modules)
			.. ", Detection-Queue " .. tostring(status.DetectionsRecent) .. "."
		if total > 0 then
			local ok, text = summarize(notes, successCount, total, "Einstellung")
			if not ok then
				return false, text
			end
			message = text .. " " .. message
		end
		return true, Util.truncate(message, 500), status
	end,
}

Definitions[#Definitions + 1] = {
	Name = "detections",
	Aliases = { "dets" },
	Category = "AntiCheat",
	Description = "Zeigt die letzten Detection-Einträge optional für einen Spieler.",
	Permission = Constants.Permissions.AntiCheatViewDetections,
	Args = {
		{ Name = "target", Type = "player", Required = false, Description = "Spieler oder UserId" },
		{ Name = "limit", Type = "integer", Required = false, Default = 25, Description = "Anzahl (1–200)" },
	},
	Run = function(_context: any, args: any)
		local manager = tryService(_context, "DetectionManager")
		if manager == nil or type(manager.GetRecent) ~= "function" then
			return false, "DetectionManager ist nicht verfügbar."
		end
		if args.limit ~= nil and (type(args.limit) ~= "number" or args.limit < 1) then
			return false, "Die Anzahl muss mindestens 1 sein."
		end
		local limit = clampedLimit(args.limit, 25, MAX_DETECTIONS)
		local targetId = userIdOf(args.target)
		if targetId ~= nil and not canTarget(_context, executorIdOf(_context) or 0, targetId) then
			return false, "Du darfst die Detections dieses Spielers nicht einsehen."
		end
		local ok, result = pcall(manager.GetRecent, manager, limit, targetId)
		if not ok or type(result) ~= "table" then
			return false, "Detections konnten nicht gelesen werden."
		end
		local lines: { string } = {}
		for _, detection in ipairs(result) do
			if #lines >= 25 then
				break
			end
			table.insert(lines, formatDetection(detection))
		end
		local message = #result .. " Detection(s)"
		if targetId ~= nil then
			message = message .. " für " .. labelOf(args.target)
		end
		message = message .. "."
		if #lines > 0 then
			message = message .. "\n" .. table.concat(lines, "\n")
		end
		return true, Util.truncate(message, 500), { detections = result }
	end,
}

Definitions[#Definitions + 1] = {
	Name = "detectioninfo",
	Aliases = { "di" },
	Category = "AntiCheat",
	Description = "Zeigt alle Felder einer Detection anhand ihrer ID.",
	Permission = Constants.Permissions.AntiCheatViewDetections,
	Args = {
		{ Name = "id", Type = "detectionId", Required = true, Description = "Detection-ID" },
	},
	Run = function(_context: any, args: any)
		local manager = tryService(_context, "DetectionManager")
		if manager == nil or type(manager.GetById) ~= "function" then
			return false, "DetectionManager ist nicht verfügbar."
		end
		local ok, detection = pcall(manager.GetById, manager, args.id)
		if not ok or type(detection) ~= "table" then
			return false, "Detection nicht gefunden."
		end
		local metadata = type(detection.Metadata) == "table" and detection.Metadata or {}
		local metadataCount = 0
		for _ in pairs(metadata) do
			metadataCount += 1
		end
		local message = formatDetection(detection)
			.. " | Risiko " .. tostring(detection.RiskScore)
			.. " | " .. tostring(metadataCount) .. " Metadaten."
		return true, Util.truncate(message, 500), detection
	end,
}

Definitions[#Definitions + 1] = {
	Name = "whitelist",
	Aliases = { "wl" },
	Category = "AntiCheat",
	Description = "Setzt oder entfernt einen Spieler auf der Anti-Cheat-Whitelist.",
	Permission = Constants.Permissions.AntiCheatManage,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "whitelisted", Type = "boolean", Required = false, Default = true, Description = "true oder false" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local manager = tryService(context, "DetectionManager")
		if manager == nil or type(manager.SetWhitelisted) ~= "function" then
			return false, "DetectionManager ist nicht verfügbar."
		end
		local whitelisted = args.whitelisted == true
		local ok, applied, reason = pcall(manager.SetWhitelisted, manager, targetId, whitelisted)
		if not ok or applied ~= true then
			return false, "Whitelist konnte nicht gesetzt werden: " .. tostring(ok and reason or applied)
		end
		return true, labelOf(args.target) .. (whitelisted
			and " wurde auf die Whitelist gesetzt."
			or " wurde von der Whitelist entfernt.")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "blacklist",
	Aliases = { "bl" },
	Category = "AntiCheat",
	Description = "Setzt einen Spieler auf die Anti-Cheat-Blacklist, also außerhalb der Whitelist.",
	Permission = Constants.Permissions.AntiCheatManage,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "blacklisted", Type = "boolean", Required = false, Default = true, Description = "true oder false" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local manager = tryService(context, "DetectionManager")
		if manager == nil or type(manager.SetWhitelisted) ~= "function" then
			return false, "DetectionManager ist nicht verfügbar."
		end
		local blacklisted = args.blacklisted == true
		local ok, applied, reason = pcall(manager.SetWhitelisted, manager, targetId, not blacklisted)
		if not ok or applied ~= true then
			return false, "Blacklist konnte nicht gesetzt werden: " .. tostring(ok and reason or applied)
		end
		return true, labelOf(args.target) .. (blacklisted
			and " wurde auf die Blacklist gesetzt."
			or " wurde von der Blacklist entfernt.")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "setrisk",
	Aliases = { "sr" },
	Category = "AntiCheat",
	Description = "Setzt den Risikowert eines Spielers direkt zwischen 0 und 10000.",
	Permission = Constants.Permissions.AntiCheatManage,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "score", Type = "integer", Required = true, Description = "Neuer Risikowert" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		if type(args.score) ~= "number" or args.score < 0 or args.score > MAX_RISK then
			return false, "Ungültiger Risikowert – erlaubt ist 0 bis " .. MAX_RISK .. "."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local risk = tryService(context, "RiskManager")
		if risk == nil or type(risk.Set) ~= "function" then
			return false, "RiskManager ist nicht verfügbar."
		end
		local score = math.clamp(math.floor(args.score), 0, MAX_RISK)
		local ok, applied, reason = pcall(risk.Set, risk, targetId, score)
		if not ok or applied ~= true then
			return false, "Risikowert konnte nicht gesetzt werden: " .. tostring(ok and reason or applied)
		end
		return true, "Risikowert von " .. labelOf(args.target) .. " ist jetzt " .. tostring(score) .. "."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "resetrisk",
	Aliases = { "rr" },
	Category = "AntiCheat",
	Description = "Setzt den Risikowert eines Spielers auf Null zurück.",
	Permission = Constants.Permissions.AntiCheatManage,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local risk = tryService(context, "RiskManager")
		if risk == nil or type(risk.Reset) ~= "function" then
			return false, "RiskManager ist nicht verfügbar."
		end
		local ok, applied, reason = pcall(risk.Reset, risk, targetId)
		if not ok or applied ~= true then
			return false, "Risikowert konnte nicht zurückgesetzt werden: " .. tostring(ok and reason or applied)
		end
		return true, "Risikowert von " .. labelOf(args.target) .. " wurde zurückgesetzt."
	end,
}

return Definitions
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/Moderation", "ModuleScript", 2654955063, [=[
--!nonstrict
-- Moderationsauswertungen. Die Commands lesen ausschließlich über die
-- öffentlichen APIs der Moderationsdienste und bauen keine History-Einträge
-- selbst. Rechte und Zielprüfung laufen serverseitig.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}
local MAX_RECORDS = 200
local ALLOWED_KINDS = { Bans = true, Warnings = true, Mutes = true, History = true }

local function tryService(context: any, name: string): any?
	if type(context) ~= "table" or type(context.Framework) ~= "table" then
		return nil
	end
	local framework = context.Framework
	if type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function userIdOf(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	if type(value) == "table" then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
	end
	return nil
end

local function labelOf(value: any): string
	local id = userIdOf(value)
	local name = "Unbekannt"
	if typeof(value) == "Instance" and value:IsA("Player") then
		name = value.Name
	elseif type(value) == "table" and type(value.Name) == "string" then
		name = value.Name
	end
	if id ~= nil then
		return name .. " (" .. tostring(id) .. ")"
	end
	return name
end

local function executorIdOf(context: any): number?
	if type(context) ~= "table" then
		return nil
	end
	local id = userIdOf(context.ExecutorId)
	if id ~= nil then
		return id
	end
	return userIdOf(context.Executor)
end

local function canTarget(context: any, executorId: number, targetId: number): (boolean, string?)
	local checker = type(context) == "table" and context.PermissionChecker or nil
	if checker ~= nil and type(checker.CanTarget) == "function" then
		local ok, allowed, err = pcall(checker.CanTarget, checker, executorId, targetId)
		if ok then
			return allowed == true, type(err) == "string" and err or nil
		end
	end
	local permissionService = tryService(context, "PermissionService")
	if permissionService ~= nil and type(permissionService.CanTarget) == "function" then
		local ok, allowed = pcall(permissionService.CanTarget, permissionService, executorId, targetId)
		if ok then
			return allowed == true, "Du darfst dieses Ziel nicht einsehen."
		end
	end
	return false, "Das Berechtigungssystem ist nicht verfügbar."
end

local function clampedLimit(value: any, fallback: number, maximum: number): number
	if type(value) ~= "number" or value ~= value then
		return fallback
	end
	return math.clamp(math.floor(value), 1, maximum)
end

local function formatTimestamp(value: any): string
	if type(value) ~= "number" then
		return "unbekannt"
	end
	local ok, text = pcall(os.date, "!%Y-%m-%d %H:%M:%S", value)
	if ok and type(text) == "string" then
		return text
	end
	return tostring(value)
end

local function formatRecord(record: any): string
	if type(record) ~= "table" then
		return "Ungültiger Eintrag."
	end
	local text = tostring(record.Type) .. " | " .. formatTimestamp(record.Timestamp)
		.. " | Mod " .. tostring(record.ModeratorId)
		.. " | " .. Util.truncate(tostring(record.Reason or "Kein Grund angegeben."), 80)
	if type(record.ExpiresAt) == "number" then
		text = text .. " | bis " .. formatTimestamp(record.ExpiresAt)
	end
	return text
end

local function formatRecords(records: { any }, heading: string, dataKey: string): (boolean, string, any)
	local lines: { string } = {}
	for _, record in ipairs(records) do
		if #lines >= 25 then
			break
		end
		table.insert(lines, formatRecord(record))
	end
	local message = heading .. ": " .. tostring(#records) .. " Eintrag/Einträge."
	if #lines > 0 then
		message = message .. "\n" .. table.concat(lines, "\n")
	end
	local data = {}
	data[dataKey] = records
	return true, Util.truncate(message, 500), data
end

Definitions[#Definitions + 1] = {
	Name = "viewhistory",
	Aliases = { "vh" },
	Category = "Moderation",
	Description = "Zeigt den Moderationsverlauf eines Spielers.",
	Permission = Constants.Permissions.ModerationViewHistory,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "limit", Type = "integer", Required = false, Default = 50, Description = "Anzahl (1–200)" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local history = tryService(context, "HistoryService")
		if history == nil or type(history.Get) ~= "function" then
			return false, "HistoryService ist nicht verfügbar."
		end
		local limit = clampedLimit(args.limit, 50, MAX_RECORDS)
		local ok, records = pcall(history.Get, history, targetId, limit)
		if not ok or type(records) ~= "table" then
			return false, "Verlauf konnte nicht gelesen werden."
		end
		local applied, message, data = formatRecords(records,
			"Verlauf von " .. labelOf(args.target), "records")
		return applied, message, data
	end,
}

Definitions[#Definitions + 1] = {
	Name = "viewwarnings",
	Aliases = { "vw" },
	Category = "Moderation",
	Description = "Zeigt alle Verwarnungen eines Spielers.",
	Permission = Constants.Permissions.ModerationViewHistory,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local warningsService = tryService(context, "WarnService")
		if warningsService == nil or type(warningsService.GetWarnings) ~= "function" then
			return false, "WarnService ist nicht verfügbar."
		end
		local ok, records = pcall(warningsService.GetWarnings, warningsService, targetId)
		if not ok or type(records) ~= "table" then
			return false, "Verwarnungen konnten nicht gelesen werden."
		end
		local applied, message, data = formatRecords(records,
			"Verwarnungen von " .. labelOf(args.target), "warnings")
		return applied, message, data
	end,
}

Definitions[#Definitions + 1] = {
	Name = "viewprofile",
	Aliases = { "vp" },
	Category = "Moderation",
	Description = "Bündelt Sitzung, Rang, Bans, Mutes, Risiko und Verlauf eines Spielers.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end

		local function read(serviceName, method, ...)
			local service = tryService(context, serviceName)
			if service == nil or type(service[method]) ~= "function" then
				return nil
			end
			local ok, value = pcall(service[method], service, ...)
			if ok then
				return value
			end
			return nil
		end

		local session = read("PlayerService", "GetSession", targetId)
		if type(session) ~= "table" then
			local targetName = "Unbekannt"
			if typeof(args.target) == "Instance" and args.target:IsA("Player") then
				targetName = args.target.Name
			elseif type(args.target) == "table" and type(args.target.Name) == "string" then
				targetName = args.target.Name
			end
			session = {
				userId = targetId,
				name = targetName,
				displayName = targetName,
				joinedAt = nil,
				accountAge = nil,
				ping = nil,
				frozen = false,
				muted = false,
			}
		end

		local rank = read("PermissionService", "GetRank", targetId)
		local rankName = type(rank) == "table" and type(rank.Name) == "string" and rank.Name or "Player"
		local ban = read("BanService", "CheckBan", targetId)
		local warnings = read("WarnService", "GetWarnings", targetId)
		local history = read("HistoryService", "Get", targetId, 50)
		local detections = read("DetectionManager", "GetRecent", 50, targetId)
		local riskScore = read("RiskManager", "Get", targetId)
		local muted = read("MuteService", "IsMuted", targetId)

		if type(warnings) ~= "table" then
			warnings = {}
		end
		if type(history) ~= "table" then
			history = {}
		end
		if type(detections) ~= "table" then
			detections = {}
		end
		if type(riskScore) ~= "number" then
			riskScore = 0
		end

		local profile = {
			session = session,
			rank = rankName,
			ban = ban,
			warnings = warnings,
			history = history,
			detections = detections,
			riskScore = math.floor(riskScore),
			muted = muted == true,
		}
		local message = "Profil " .. labelOf(args.target) .. ": Rang " .. rankName
			.. ", " .. tostring(#warnings) .. " Verwarnung(en), "
			.. tostring(#history) .. " History-Eintrag(Einträge), Risiko "
			.. tostring(profile.riskScore) .. "."
		return true, Util.truncate(message, 500), profile
	end,
}

Definitions[#Definitions + 1] = {
	Name = "moderationhistory",
	Aliases = { "mh" },
	Category = "Moderation",
	Description = "Zeigt Bans, Verwarnungen, Mutes oder den Gesamtverlauf der letzten Aktionen.",
	Permission = Constants.Permissions.ModerationViewHistory,
	Args = {
		{ Name = "kind", Type = "string", Required = false, Default = "History", Description = "Bans, Warnings, Mutes oder History" },
	},
	Run = function(context: any, args: any)
		local kind = type(args.kind) == "string" and args.kind or "History"
		if not ALLOWED_KINDS[kind] then
			return false, "Unbekannte Moderationskategorie: " .. Util.truncate(kind, 40)
		end
		local records: { any } = {}
		local serviceName = "HistoryService"
		local method = "GetRecent"
		if kind == "Bans" then
			serviceName, method = "BanService", "GetActiveBans"
		elseif kind == "Warnings" then
			serviceName, method = "WarnService", "GetAllWarnings"
		elseif kind == "Mutes" then
			serviceName, method = "MuteService", "GetMutes"
		end
		local service = tryService(context, serviceName)
		if service == nil or type(service[method]) ~= "function" then
			return false, serviceName .. " ist nicht verfügbar."
		end
		local ok, source = pcall(service[method], service)
		if not ok or type(source) ~= "table" then
			return false, kind .. " konnten nicht gelesen werden."
		end
		for _, record in ipairs(source) do
			if #records >= MAX_RECORDS then
				break
			end
			if type(record) == "table" then
				table.insert(records, record)
			end
		end
		table.sort(records, function(left, right)
			return (tonumber(left.Timestamp) or 0) > (tonumber(right.Timestamp) or 0)
		end)
		local applied, message, data = formatRecords(records, "Moderation " .. kind, "records")
		return applied, message, data
	end,
}

return Definitions
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/Permissions", "ModuleScript", 1426283992, [=[
--!nonstrict
-- Rang- und Rechteverwaltung. Alle Mutationen laufen ausschließlich über
-- PermissionService; die Commands prüfen zusätzlich die ausführende UserId,
-- damit ein Client keine fremde Identität in den Service schmuggeln kann.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}
local MAX_LISTED = 100

local function tryService(context: any, name: string): any?
	if type(context) ~= "table" or type(context.Framework) ~= "table" then
		return nil
	end
	local framework = context.Framework
	if type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function userIdOf(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	if type(value) == "table" then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
	end
	return nil
end

local function labelOf(value: any): string
	local id = userIdOf(value)
	local name = "Unbekannt"
	if typeof(value) == "Instance" and value:IsA("Player") then
		name = value.Name
	elseif type(value) == "table" and type(value.Name) == "string" then
		name = value.Name
	end
	if id ~= nil then
		return name .. " (" .. tostring(id) .. ")"
	end
	return name
end

local function executorIdOf(context: any): number?
	if type(context) ~= "table" then
		return nil
	end
	local id = userIdOf(context.ExecutorId)
	if id ~= nil then
		return id
	end
	return userIdOf(context.Executor)
end

local function permissionServiceOf(context: any): any?
	local service = tryService(context, "PermissionService")
	if service == nil or type(service.Has) ~= "function" then
		return nil
	end
	return service
end

local function applyChange(context: any, method: string, target: any, extra: any?): (boolean, string)
	local executorId = executorIdOf(context)
	local targetId = userIdOf(target)
	if executorId == nil or targetId == nil then
		return false, "Ungültige Spielerkennung."
	end
	local service = permissionServiceOf(context)
	if service == nil or type(service[method]) ~= "function" then
		return false, "PermissionService ist nicht verfügbar."
	end
	local ok, applied, err
	if extra ~= nil then
		ok, applied, err = pcall(service[method], service, executorId, targetId, extra)
	else
		ok, applied, err = pcall(service[method], service, executorId, targetId)
	end
	if not ok then
		return false, "Änderung fehlgeschlagen: " .. tostring(applied)
	end
	if applied ~= true then
		return false, Util.truncate(tostring(err or "Änderung abgelehnt."), 500)
	end
	return true, "Änderung für " .. labelOf(target) .. " übernommen."
end

Definitions[#Definitions + 1] = {
	Name = "setrank",
	Aliases = { "rank" },
	Category = "Permissions",
	Description = "Setzt den Rang eines Spielers; der eigene Rang bleibt unverändert.",
	Permission = Constants.Permissions.AdminManageRanks,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "rank", Type = "rank", Required = true, Description = "Zielrang" },
	},
	Run = function(context: any, args: any)
		local ok, message = applyChange(context, "SetRank", args.target, args.rank)
		if not ok then
			return false, message
		end
		return true, "Rang von " .. labelOf(args.target) .. " ist jetzt " .. tostring(args.rank) .. "."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "removerank",
	Aliases = { "derank" },
	Category = "Permissions",
	Description = "Entfernt eine lokale Rangzuweisung und stellt den Standardrang wieder her.",
	Permission = Constants.Permissions.AdminManageRanks,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
	},
	Run = function(context: any, args: any)
		local ok, message = applyChange(context, "RemoveRank", args.target)
		if not ok then
			return false, message
		end
		return true, "Rangzuweisung von " .. labelOf(args.target) .. " wurde entfernt. " .. message
	end,
}

Definitions[#Definitions + 1] = {
	Name = "permissions",
	Aliases = { "perms" },
	Category = "Permissions",
	Description = "Zeigt Rang und aufgelöste Berechtigungen eines Spielers.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {
		{ Name = "target", Type = "player", Required = false, Description = "Spieler oder UserId, leer für sich selbst" },
	},
	Run = function(context: any, args: any)
		local service = permissionServiceOf(context)
		if service == nil or type(service.GetPermissions) ~= "function" or type(service.GetRank) ~= "function" then
			return false, "PermissionService ist nicht verfügbar."
		end
		local target = args.target
		if target == nil then
			target = type(context) == "table" and context.Executor or nil
		end
		local targetId = userIdOf(target)
		if targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local okRank, role = pcall(service.GetRank, service, targetId)
		local okPermissions, permissions = pcall(service.GetPermissions, service, targetId)
		if not okRank or not okPermissions or type(role) ~= "table" or type(permissions) ~= "table" then
			return false, "Berechtigungen konnten nicht gelesen werden."
		end
		local rankName = type(role.Name) == "string" and role.Name or "Player"
		local listed: { string } = {}
		for _, permission in ipairs(permissions) do
			if #listed >= MAX_LISTED then
				break
			end
			if type(permission) == "string" then
				table.insert(listed, permission)
			end
		end
		local message = labelOf(target) .. ": Rang " .. rankName .. ", "
			.. tostring(#listed) .. " Berechtigung(en)."
		if #listed > 0 then
			message = message .. "\n" .. table.concat(listed, ", ")
		end
		return true, Util.truncate(message, 500), {
			userId = targetId,
			rank = rankName,
			permissions = listed,
			total = #permissions,
		}
	end,
}

Definitions[#Definitions + 1] = {
	Name = "grantpermission",
	Aliases = { "grant" },
	Category = "Permissions",
	Description = "Gibt einem Spieler eine einzelne Berechtigung zusätzlich zu seinem Rang.",
	Permission = Constants.Permissions.AdminManagePermissions,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "permission", Type = "permission", Required = true, Description = "Berechtigung, z. B. Moderation.Warn" },
	},
	Run = function(context: any, args: any)
		if type(args.permission) ~= "string" then
			return false, "Ungültige Berechtigung."
		end
		local ok, message = applyChange(context, "Grant", args.target, args.permission)
		if not ok then
			return false, message
		end
		return true, tostring(args.permission) .. " wurde " .. labelOf(args.target) .. " gewährt."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "revokepermission",
	Aliases = { "revoke" },
	Category = "Permissions",
	Description = "Entzieht einem Spieler eine einzelne Berechtigung.",
	Permission = Constants.Permissions.AdminManagePermissions,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Spieler oder UserId" },
		{ Name = "permission", Type = "permission", Required = true, Description = "Berechtigung, z. B. Moderation.Warn" },
	},
	Run = function(context: any, args: any)
		if type(args.permission) ~= "string" then
			return false, "Ungültige Berechtigung."
		end
		local ok, message = applyChange(context, "Revoke", args.target, args.permission)
		if not ok then
			return false, message
		end
		return true, tostring(args.permission) .. " wurde " .. labelOf(args.target) .. " entzogen."
	end,
}

return Definitions
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/Player", "ModuleScript", 2358843736, [=[
--!nonstrict
-- Spielerbezogene Commands. Alle Zielangaben kommen aus TypeRegistry und
-- können Online-Player oder Offline-Deskriptoren sein. Rechte- und Zielprüfung
-- laufen zusätzlich serverseitig über PermissionChecker/PermissionService.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}

-- Der gefrorene Zustand liegt pro UserId im Modul. Die Verbindung wird beim
-- Aufheben des Freeze und beim Verlassen des Servers sauber getrennt.
local frozen: { [number]: any } = {}

Players.PlayerRemoving:Connect(function(player: Player)
	local state = frozen[player.UserId]
	if state == nil then
		return
	end
	if state.connection ~= nil then
		pcall(function()
			state.connection:Disconnect()
		end)
	end
	frozen[player.UserId] = nil
end)

local function tryService(context: any, name: string): any?
	if type(context) ~= "table" or type(context.Framework) ~= "table" then
		return nil
	end
	local framework = context.Framework
	if type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function userIdOf(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	if type(value) == "table" then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
	end
	return nil
end

local function executorIdOf(context: any): number?
	if type(context) ~= "table" then
		return nil
	end
	local id = userIdOf(context.ExecutorId)
	if id ~= nil then
		return id
	end
	return userIdOf(context.Executor)
end

local function playerOf(value: any): Player?
	if typeof(value) == "Instance" and value:IsA("Player") and value.Parent ~= nil then
		return value
	end
	return nil
end

local function labelOf(value: any): string
	local id = userIdOf(value)
	local name = "Unbekannt"
	if typeof(value) == "Instance" and value:IsA("Player") then
		name = value.Name
	elseif type(value) == "table" and type(value.Name) == "string" then
		name = value.Name
	end
	if id ~= nil then
		return name .. " (" .. tostring(id) .. ")"
	end
	return name
end

local function reasonOf(value: any, fallback: string): string
	if type(value) == "string" and value ~= "" then
		return Util.truncate(value, 500)
	end
	return fallback
end

local function canTarget(context: any, executorId: number, targetId: number): (boolean, string?)
	local checker = type(context) == "table" and context.PermissionChecker or nil
	if checker ~= nil and type(checker.CanTarget) == "function" then
		local ok, allowed, err = pcall(checker.CanTarget, checker, executorId, targetId)
		if ok then
			return allowed == true, type(err) == "string" and err or nil
		end
	end
	local permissionService = tryService(context, "PermissionService")
	if permissionService ~= nil and type(permissionService.CanTarget) == "function" then
		local ok, allowed = pcall(permissionService.CanTarget, permissionService, executorId, targetId)
		if ok then
			return allowed == true, "Du darfst dieses Ziel nicht bearbeiten."
		end
	end
	return false, "Das Berechtigungssystem ist nicht verfügbar."
end

local function pushFreeze(context: any, player: Player?, frozenState: boolean)
	if player == nil then
		return
	end
	local playerService = tryService(context, "PlayerService")
	if playerService ~= nil and type(playerService.SetFrozen) == "function" then
		pcall(playerService.SetFrozen, playerService, player.UserId, frozenState)
		return
	end
	local remote = tryService(context, "RemoteService")
	if remote ~= nil and type(remote.Push) == "function" then
		pcall(remote.Push, remote, player, Constants.Channels.Freeze, { frozen = frozenState })
	end
end

local function applyFreezeToCharacter(userId: number)
	local state = frozen[userId]
	if state == nil then
		return
	end
	local player = Players:GetPlayerByUserId(userId)
	local character = player ~= nil and player.Character or nil
	if character == nil then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		if state.anchored == nil then
			state.anchored = root.Anchored
		end
		pcall(function()
			root.Anchored = true
		end)
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		if state.walkSpeed == nil then
			state.walkSpeed = humanoid.WalkSpeed
		end
		if state.jumpPower == nil then
			state.jumpPower = humanoid.JumpPower
		end
		pcall(function()
			humanoid.WalkSpeed = 0
			humanoid.JumpPower = 0
		end)
	end
end

local function freezeTarget(context: any, player: Player): (boolean, string?)
	local userId = player.UserId
	if frozen[userId] ~= nil then
		return true, labelOf(player) .. " ist bereits eingefroren."
	end
	local state = { anchored = nil, walkSpeed = nil, jumpPower = nil, connection = nil }
	frozen[userId] = state
	applyFreezeToCharacter(userId)
	local ok, connection = pcall(function()
		return player.CharacterAdded:Connect(function()
			task.defer(applyFreezeToCharacter, userId)
		end)
	end)
	if ok then
		state.connection = connection
	end
	pushFreeze(context, player, true)
	return true, labelOf(player) .. " wurde eingefroren."
end

local function unfreezeTarget(context: any, player: Player): (boolean, string?)
	local userId = player.UserId
	local state = frozen[userId]
	if state == nil then
		return true, labelOf(player) .. " ist nicht eingefroren."
	end
	if state.connection ~= nil then
		pcall(function()
			state.connection:Disconnect()
		end)
	end
	local character = player.Character
	if character ~= nil then
		local root = character:FindFirstChild("HumanoidRootPart")
		if root ~= nil and root:IsA("BasePart") then
			pcall(function()
				root.Anchored = state.anchored == true
			end)
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid ~= nil then
			pcall(function()
				humanoid.WalkSpeed = type(state.walkSpeed) == "number" and state.walkSpeed or 16
				humanoid.JumpPower = type(state.jumpPower) == "number" and state.jumpPower or 50
			end)
		end
	end
	frozen[userId] = nil
	pushFreeze(context, player, false)
	return true, labelOf(player) .. " wurde freigegeben."
end

local function teleportPlayer(context: any, player: Player, destination: CFrame): (boolean, string?)
	local movement = tryService(context, "MovementExceptions")
	if movement ~= nil and type(movement.Teleport) == "function" then
		local ok, moved = pcall(movement.Teleport, movement, player, destination)
		if ok and moved == true then
			return true, nil
		end
	end
	local character = player.Character
	local root = character ~= nil and character:FindFirstChild("HumanoidRootPart") or nil
	if root == nil or not root:IsA("BasePart") then
		return false, "Kein HumanoidRootPart vorhanden."
	end
	local ok, err = pcall(function()
		root:PivotTo(destination)
	end)
	if not ok then
		return false, "Teleport fehlgeschlagen: " .. tostring(err)
	end
	return true, nil
end

local function summarize(results: { string }, successCount: number, total: number, verb: string): (boolean, string)
	local text = verb .. ": " .. tostring(successCount) .. "/" .. tostring(total) .. " erfolgreich."
	if #results > 0 then
		text = text .. " " .. table.concat(results, " ")
	end
	return successCount > 0, Util.truncate(text, 500)
end

Definitions[#Definitions + 1] = {
	Name = "kick",
	Aliases = { "k" },
	Category = "Player",
	Description = "Kickt einen oder mehrere online Spieler mit Begründung.",
	Permission = Constants.Permissions.PlayerKick,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "KickService")
		if service == nil or type(service.Kick) ~= "function" then
			return false, "KickService ist nicht verfügbar."
		end
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Kick, service, executorId, targetId, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Kick fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Kick")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "ban",
	Aliases = { "b" },
	Category = "Player",
	Description = "Bannt einen oder mehrere Spieler dauerhaft oder temporär.",
	Permission = Constants.Permissions.PlayerBan,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "duration", Type = "duration", Required = false, Description = "Dauer oder perm" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "BanService")
		if service == nil or type(service.Ban) ~= "function" then
			return false, "BanService ist nicht verfügbar."
		end
		local duration = args.duration
		if duration ~= nil and (type(duration) ~= "number" or duration <= 0) then
			return false, "Ungültige Ban-Dauer."
		end
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Ban, service, executorId, targetId, reason, duration, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Ban fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Ban")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "unban",
	Aliases = { "ub" },
	Category = "Player",
	Description = "Hebt einen Ban über die UserId oder einen Offline-Deskriptor auf.",
	Permission = Constants.Permissions.PlayerBan,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Zielspieler oder UserId" },
		{ Name = "reason", Type = "string", Required = false, Default = "Ban aufgehoben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "BanService")
		if service == nil or type(service.Unban) ~= "function" then
			return false, "BanService ist nicht verfügbar."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local ok, applied, message = pcall(service.Unban, service, executorId, targetId,
			reasonOf(args.reason, "Ban aufgehoben"), "Command")
		if not ok then
			return false, "Unban fehlgeschlagen: " .. tostring(applied)
		end
		return applied == true, Util.truncate(tostring(message), 500)
	end,
}

Definitions[#Definitions + 1] = {
	Name = "tempban",
	Aliases = { "tb" },
	Category = "Player",
	Description = "Bannt einen oder mehrere Spieler für eine endliche Dauer.",
	Permission = Constants.Permissions.PlayerBan,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "duration", Type = "duration", Required = true, Description = "Endliche Dauer" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		if type(args.duration) ~= "number" or args.duration <= 0 then
			return false, "Ein temporärer Ban benötigt eine endliche Dauer."
		end
		local service = tryService(context, "BanService")
		if service == nil or type(service.Ban) ~= "function" then
			return false, "BanService ist nicht verfügbar."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Ban, service, executorId, targetId,
						reason, args.duration, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Ban fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Tempban")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "warn",
	Aliases = { "w" },
	Category = "Player",
	Description = "Verwarnt einen oder mehrere Spieler dauerhaft in der History.",
	Permission = Constants.Permissions.ModerationWarn,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "reason", Type = "string", Required = true, Rest = true, Description = "Grund der Verwarnung" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "WarnService")
		if service == nil or type(service.Warn) ~= "function" then
			return false, "WarnService ist nicht verfügbar."
		end
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Warn, service, executorId, targetId, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Warnung fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Warnung")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "mute",
	Aliases = { "m" },
	Category = "Player",
	Description = "Schaltet einen oder mehrere Spieler für eine Dauer oder dauerhaft stumm.",
	Permission = Constants.Permissions.ModerationMute,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "duration", Type = "duration", Required = false, Description = "Dauer oder perm" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "MuteService")
		if service == nil or type(service.Mute) ~= "function" then
			return false, "MuteService ist nicht verfügbar."
		end
		local duration = args.duration
		if duration ~= nil and (type(duration) ~= "number" or duration <= 0) then
			return false, "Ungültige Mute-Dauer."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Mute, service, executorId, targetId,
						duration, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Mute fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Mute")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "unmute",
	Aliases = { "um" },
	Category = "Player",
	Description = "Hebt die Stummschaltung für einen oder mehrere Spieler auf.",
	Permission = Constants.Permissions.ModerationMute,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "reason", Type = "string", Required = false, Default = "Mute aufgehoben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "MuteService")
		if service == nil or type(service.Unmute) ~= "function" then
			return false, "MuteService ist nicht verfügbar."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local reason = reasonOf(args.reason, "Mute aufgehoben")
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Unmute, service, executorId, targetId, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Unmute fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Unmute")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "freeze",
	Aliases = { "fz" },
	Category = "Player",
	Description = "Friert einen oder mehrere Spieler serverseitig ein.",
	Permission = Constants.Permissions.PlayerManage,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht eingefroren werden.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, message = freezeTarget(context, player)
					if ok then
						successCount += 1
					else
						table.insert(notes, tostring(message))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Freeze")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "unfreeze",
	Aliases = { "ufz" },
	Category = "Player",
	Description = "Gibt eingefrorene Spieler wieder frei und stellt ihre Bewegung wieder her.",
	Permission = Constants.Permissions.PlayerManage,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht freigegeben werden.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, message = unfreezeTarget(context, player)
					if ok then
						successCount += 1
					else
						table.insert(notes, tostring(message))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Unfreeze")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "bring",
	Aliases = { "br" },
	Category = "Player",
	Description = "Holt Zielspieler zum ausführenden Administrator.",
	Permission = Constants.Permissions.PlayerTeleport,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executor = playerOf(context.Executor)
		local executorId = executorIdOf(context)
		if executor == nil or executorId == nil then
			return false, "Der ausführende Spieler ist nicht online."
		end
		local executorRoot = executor.Character ~= nil and executor.Character:FindFirstChild("HumanoidRootPart") or nil
		if executorRoot == nil or not executorRoot:IsA("BasePart") then
			return false, "Kein gültiger Character beim ausführenden Spieler."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		local slot = 1
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht teleportiert werden.")
			elseif targetId == executorId then
				table.insert(notes, "Der ausführende Spieler wurde übersprungen.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local offset = ((slot - 1) % 5) * 3
					local destination = executorRoot.CFrame + Vector3.new(offset, 0, 3)
					local ok, teleportErr = teleportPlayer(context, player, destination)
					if ok then
						successCount += 1
						slot += 1
					else
						table.insert(notes, tostring(teleportErr))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Bring")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "goto",
	Aliases = { "gt" },
	Category = "Player",
	Description = "Teleportiert den ausführenden Spieler zu einem Zielspieler.",
	Permission = Constants.Permissions.PlayerTeleport,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executor = playerOf(context.Executor)
		local executorId = executorIdOf(context)
		if executor == nil or executorId == nil then
			return false, "Der ausführende Spieler ist nicht online."
		end
		local target = playerOf(args.target)
		local targetId = userIdOf(args.target)
		if target == nil or targetId == nil then
			return false, "Das Ziel ist nicht online."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local targetRoot = target.Character ~= nil and target.Character:FindFirstChild("HumanoidRootPart") or nil
		if targetRoot == nil or not targetRoot:IsA("BasePart") then
			return false, "Das Ziel hat keinen gültigen Character."
		end
		local ok, teleportErr = teleportPlayer(context, executor, targetRoot.CFrame + Vector3.new(0, 2, 0))
		if not ok then
			return false, tostring(teleportErr)
		end
		return true, "Zu " .. labelOf(args.target) .. " teleportiert."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "teleport",
	Aliases = { "tp" },
	Category = "Player",
	Description = "Teleportiert ein Ziel zu Koordinaten oder zu einem Spieler.",
	Permission = Constants.Permissions.PlayerTeleport,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Zielspieler" },
		{ Name = "destination", Type = "string", Required = true, Rest = true, Description = "x,y,z oder Spielername" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local target = playerOf(args.target)
		local targetId = userIdOf(args.target)
		if target == nil or targetId == nil then
			return false, "Das Ziel ist nicht online."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local destinationText = type(args.destination) == "string" and args.destination or ""
		local coordinates = string.split(destinationText, ",")
		local destination: CFrame? = nil
		if #coordinates == 3 then
			local x = tonumber(coordinates[1])
			local y = tonumber(coordinates[2])
			local z = tonumber(coordinates[3])
			if x ~= nil and y ~= nil and z ~= nil
				and x == x and y == y and z == z
				and math.abs(x) <= 100000 and math.abs(y) <= 100000 and math.abs(z) <= 100000 then
				destination = CFrame.new(x, y, z)
			end
		end
		if destination == nil then
			local playerService = tryService(context, "PlayerService")
			if playerService == nil or type(playerService.FindPlayers) ~= "function" then
				return false, "Ziel konnte nicht aufgelöst werden."
			end
			local ok, found = pcall(playerService.FindPlayers, playerService, destinationText, context.Executor)
			if not ok or type(found) ~= "table" or #found ~= 1 then
				return false, "Der Zielort ist nicht eindeutig."
			end
			local destinationPlayer = playerOf(found[1])
			if destinationPlayer == nil then
				return false, "Der Zielspieler ist nicht online."
			end
			local destinationRoot = destinationPlayer.Character ~= nil
				and destinationPlayer.Character:FindFirstChild("HumanoidRootPart") or nil
			if destinationRoot == nil or not destinationRoot:IsA("BasePart") then
				return false, "Der Zielspieler hat keinen gültigen Character."
			end
			destination = destinationRoot.CFrame + Vector3.new(0, 2, 0)
		end
		local ok, teleportErr = teleportPlayer(context, target, destination)
		if not ok then
			return false, tostring(teleportErr)
		end
		return true, labelOf(args.target) .. " wurde teleportiert."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "respawn",
	Aliases = { "rs" },
	Category = "Player",
	Description = "Lädt den Character eines oder mehrerer Spieler neu.",
	Permission = Constants.Permissions.PlayerManage,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht neu geladen werden.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, loadErr = pcall(function()
						player:LoadCharacter()
					end)
					if ok then
						successCount += 1
					else
						table.insert(notes, "Respawn fehlgeschlagen: " .. tostring(loadErr))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Respawn")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "spectate",
	Aliases = { "spec" },
	Category = "Player",
	Description = "Setzt oder beendet die Zuschaueransicht des ausführenden Spielers.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {
		{ Name = "target", Type = "string", Required = false, Default = "off", Rest = true, Description = "Zielspieler oder off" },
	},
	Run = function(context: any, args: any)
		local executor = playerOf(context.Executor)
		if executor == nil then
			return false, "Der ausführende Spieler ist nicht online."
		end
		local remote = tryService(context, "RemoteService")
		if remote == nil or type(remote.Push) ~= "function" then
			return false, "RemoteService ist nicht verfügbar."
		end
		local raw = type(args.target) == "string" and args.target or "off"
		local lower = string.lower(raw)
		if lower == "off" or lower == "stop" or lower == "none" or lower == "clear" then
			pcall(remote.Push, remote, executor, Constants.Channels.Spectate, { targetUserId = nil })
			return true, "Zuschaueransicht beendet."
		end
		local targetId: number? = nil
		local numeric = tonumber(raw)
		if numeric ~= nil and numeric % 1 == 0 and numeric > 0 then
			targetId = numeric
		else
			local playerService = tryService(context, "PlayerService")
			if playerService ~= nil and type(playerService.FindPlayers) == "function" then
				local ok, found = pcall(playerService.FindPlayers, playerService, raw, executor)
				if ok and type(found) == "table" and #found == 1 then
					targetId = userIdOf(found[1])
				end
			end
		end
		if targetId == nil then
			return false, "Zielspieler nicht eindeutig."
		end
		if Players:GetPlayerByUserId(targetId) == nil then
			return false, "Der Zielspieler ist nicht online."
		end
		pcall(remote.Push, remote, executor, Constants.Channels.Spectate, { targetUserId = targetId })
		return true, "Zuschaueransicht auf UserId " .. tostring(targetId) .. " gesetzt."
	end,
}

return Definitions
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/Server", "ModuleScript", 2556968995, [=[
--!nonstrict
-- Serverweite Commands. Die Definitionen halten keinen Spielerzustand und
-- holen alle Dienste erst in Run über context.Framework:TryGetService.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}
local startedAt = os.time()

local function tryService(context: any, name: string): any?
	if type(context) ~= "table" or type(context.Framework) ~= "table" then
		return nil
	end
	local framework = context.Framework
	if type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function executorName(context: any): string
	if type(context) == "table" and typeof(context.Executor) == "Instance"
		and context.Executor:IsA("Player") then
		return context.Executor.Name
	end
	return "System"
end

local function clampedLimit(value: any, fallback: number, maximum: number): number
	if type(value) ~= "number" or value ~= value then
		return fallback
	end
	return math.clamp(math.floor(value), 1, maximum)
end

Definitions[#Definitions + 1] = {
	Name = "announce",
	Aliases = { "say" },
	Category = "Server",
	Description = "Sendet eine serverweite Ankündigung an alle Spieler.",
	Permission = Constants.Permissions.ServerAnnounce,
	Args = {
		{ Name = "message", Type = "string", Required = true, Rest = true, Description = "Ankündigungstext" },
	},
	Run = function(context: any, args: any)
		local message = type(args.message) == "string" and Util.truncate(args.message, 500) or ""
		if message == "" then
			return false, "Die Ankündigung darf nicht leer sein."
		end
		local remote = tryService(context, "RemoteService")
		if remote == nil or type(remote.PushAll) ~= "function" then
			return false, "RemoteService ist nicht verfügbar."
		end
		local from = executorName(context)
		pcall(remote.PushAll, remote, Constants.Channels.Announcement, { message = message, from = from })

		local eventService = tryService(context, "EventService")
		if eventService ~= nil and type(eventService.Fire) == "function" then
			pcall(eventService.Fire, eventService, Constants.Events.ServerEvent, {
				kind = "Announcement",
				message = message,
				data = { from = from },
			})
		end
		return true, "Ankündigung an alle Spieler gesendet."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "serverinfo",
	Aliases = { "si" },
	Category = "Server",
	Description = "Zeigt Laufzeit, Spielerzahl, Place und Job des Servers.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {},
	Run = function(context: any)
		local data = {
			jobId = game.JobId,
			placeId = game.PlaceId,
			uptimeSeconds = math.max(0, os.time() - startedAt),
			players = #Players:GetPlayers(),
			maxPlayers = Players.MaxPlayers,
		}
		local remote = tryService(context, "RemoteService")
		if remote ~= nil and type(remote.PushToPermission) == "function" then
			pcall(remote.PushToPermission, remote, Constants.Permissions.AdminPanel, Constants.Channels.Activity, {
				Id = "serverinfo-" .. tostring(data.uptimeSeconds),
				Kind = "ServerInfo",
				Message = "Serverinfo abgerufen.",
				Timestamp = os.time(),
				UserId = type(context) == "table" and context.ExecutorId or nil,
			})
		end
		return true, "Serverinfo: " .. tostring(data.players) .. "/" .. tostring(data.maxPlayers)
			.. " Spieler, Laufzeit " .. Util.formatDuration(data.uptimeSeconds) .. ".", data
	end,
}

Definitions[#Definitions + 1] = {
	Name = "players",
	Aliases = { "pl" },
	Category = "Server",
	Description = "Listet aktive Spieler mit Rang, Sitzung und Risikowert auf.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {
		{ Name = "limit", Type = "integer", Required = false, Default = 50, Description = "Maximale Anzahl (1–100)" },
	},
	Run = function(_context: any, args: any)
		local playerService = tryService(_context, "PlayerService")
		if playerService == nil or type(playerService.GetSessions) ~= "function" then
			return false, "PlayerService ist nicht verfügbar."
		end
		local permissionService = tryService(_context, "PermissionService")
		local riskManager = tryService(_context, "RiskManager")
		local sessions = playerService:GetSessions()
		local limit = clampedLimit(args.limit, 50, 100)
		local result = {}
		for _, session in ipairs(sessions) do
			if #result >= limit then
				break
			end
			local userId = session.userId
			local rank = "Player"
			if permissionService ~= nil and type(permissionService.GetRank) == "function" then
				local ok, role = pcall(permissionService.GetRank, permissionService, userId)
				if ok and type(role) == "table" and type(role.Name) == "string" then
					rank = role.Name
				end
			end
			local risk = 0
			if riskManager ~= nil and type(riskManager.Get) == "function" then
				local ok, score = pcall(riskManager.Get, riskManager, userId)
				if ok and type(score) == "number" then
					risk = math.floor(score)
				end
			end
			table.insert(result, {
				userId = userId,
				name = session.name,
				displayName = session.displayName,
				ping = session.ping,
				accountAge = session.accountAge,
				joinedAt = session.joinedAt,
				frozen = session.frozen == true,
				muted = session.muted == true,
				rank = rank,
				riskScore = risk,
			})
		end
		return true, tostring(#result) .. " Spieler aufgelistet.", { players = result }
	end,
}

Definitions[#Definitions + 1] = {
	Name = "shutdown",
	Aliases = { "sd" },
	Category = "Server",
	Description = "Fährt den Server nach einer kurzen Ankündigung herunter.",
	Permission = Constants.Permissions.ServerShutdown,
	Args = {},
	Run = function(context: any)
		local remote = tryService(context, "RemoteService")
		if remote ~= nil and type(remote.PushAll) == "function" then
			pcall(remote.PushAll, remote, Constants.Channels.Toast, {
				kind = "warning",
				title = "Server",
				message = "Der Server wird gleich heruntergefahren.",
			})
		end
		local eventService = tryService(context, "EventService")
		if eventService ~= nil and type(eventService.Fire) == "function" then
			pcall(eventService.Fire, eventService, Constants.Events.ServerEvent, {
				kind = "Shutdown",
				message = "Server-Shutdown angefordert.",
				data = { by = type(context) == "table" and context.ExecutorId or nil },
			})
		end
		local ok, err = pcall(function()
			game:Shutdown()
		end)
		if not ok then
			return false, "Shutdown konnte nicht ausgelöst werden: " .. tostring(err)
		end
		return true, "Server-Shutdown eingeleitet."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "clearlogs",
	Aliases = { "cl" },
	Category = "Server",
	Description = "Leert Admin-, Security- und System-Log sowie den Moderationsverlauf.",
	Permission = Constants.Permissions.LogsManage,
	Args = {},
	Run = function(context: any)
		local framework = type(context) == "table" and context.Framework or nil
		local cleared = 0
		if framework ~= nil and type(framework.Log) == "table" and type(framework.Log.Clear) == "function" then
			for _, category in ipairs({ "Admin", "Security", "System" }) do
				local ok = pcall(framework.Log.Clear, framework.Log, category)
				if ok then
					cleared += 1
				end
			end
		end

		local historyCleared = false
		local history = tryService(context, "HistoryService")
		if history ~= nil and type(history.Clear) == "function" then
			local ok, applied = pcall(history.Clear, history, context.ExecutorId)
			historyCleared = ok and applied == true
		end

		if framework ~= nil and type(framework.Log) == "table" and type(framework.Log.Write) == "function" then
			pcall(framework.Log.Write, framework.Log, "Admin", "Info", "clearlogs",
				"Logs wurden geleert.", { userId = context.ExecutorId, categories = cleared })
		end
		return true, "Log-Kategorien geleert: " .. tostring(cleared) .. "/3. Moderationsverlauf: "
			.. (historyCleared and "geleert" or "nicht verfügbar") .. "."
	end,
}

return Definitions
]=])
add("ServerScriptService/Headcraft/Commands/Definitions/Utility", "ModuleScript", 3817873881, [=[
--!nonstrict
-- Hilfecommands. Sie lesen nur die CommandRegistry und sind für jeden Spieler
-- verfügbar. Die Registry liefert bereits die für den Nutzer erlaubten Commands.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Util = require(Shared.Utilities.Util)

local Definitions = {}
local MAX_LISTED = 50

local function tryService(context: any, name: string): any?
	if type(context) ~= "table" or type(context.Framework) ~= "table" then
		return nil
	end
	local framework = context.Framework
	if type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function executorIdOf(context: any): number?
	if type(context) ~= "table" then
		return nil
	end
	local id = context.ExecutorId
	if type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	if typeof(context.Executor) == "Instance" and context.Executor:IsA("Player") then
		return context.Executor.UserId
	end
	return nil
end

local function allowedCommands(context: any): { any }?
	local executorId = executorIdOf(context)
	if executorId == nil then
		return nil
	end
	local registry = tryService(context, "CommandRegistry")
	if registry == nil or type(registry.GetForUser) ~= "function" then
		return nil
	end
	local ok, commands = pcall(registry.GetForUser, registry, executorId)
	if not ok or type(commands) ~= "table" then
		return nil
	end
	return commands
end

local function describe(definition: any): string
	if type(definition) ~= "table" then
		return "Unbekannter Command."
	end
	local aliases = type(definition.Aliases) == "table" and definition.Aliases or {}
	local args = type(definition.Args) == "table" and definition.Args or {}
	local parts: { string } = {}
	for _, alias in ipairs(aliases) do
		if #parts >= 6 then
			break
		end
		if type(alias) == "string" then
			table.insert(parts, alias)
		end
	end
	local text = tostring(definition.Name)
	if #parts > 0 then
		text = text .. " (" .. table.concat(parts, ", ") .. ")"
	end
	text = text .. " — " .. tostring(definition.Description or "Keine Beschreibung verfügbar.")
	if #args > 0 then
		local argNames: { string } = {}
		for _, arg in ipairs(args) do
			if #argNames >= 8 then
				break
			end
			if type(arg) == "table" and type(arg.Name) == "string" then
				table.insert(argNames, arg.Name .. ":" .. tostring(arg.Type or "string"))
			end
		end
		if #argNames > 0 then
			text = text .. " | Argumente: " .. table.concat(argNames, ", ")
		end
	end
	return text
end

Definitions[#Definitions + 1] = {
	Name = "help",
	Aliases = { "h" },
	Category = "Utility",
	Description = "Zeigt die erlaubten Commands oder die Details eines einzelnen Commands.",
	Args = {
		{ Name = "command", Type = "command", Required = false, Description = "Commandname oder Alias" },
	},
	Run = function(context: any, args: any)
		local commands = allowedCommands(context)
		if commands == nil then
			return false, "Die Command-Liste ist nicht verfügbar."
		end
		if args.command ~= nil then
			local name = type(args.command) == "string" and string.lower(args.command) or ""
			local found = nil
			for _, definition in ipairs(commands) do
				if type(definition) == "table" and type(definition.Name) == "string"
					and string.lower(definition.Name) == name then
					found = definition
					break
				end
			end
			if found == nil then
				return false, "Du hast keinen Zugriff auf diesen Command."
			end
			return true, describe(found), found
		end
		local lines: { string } = {}
		for _, definition in ipairs(commands) do
			if #lines >= MAX_LISTED then
				break
			end
			table.insert(lines, describe(definition))
		end
		local message = #commands .. " verfügbare Command(s)."
		if #lines > 0 then
			message = message .. "\n" .. table.concat(lines, "\n")
		end
		return true, Util.truncate(message, 500), { commands = commands }
	end,
}

Definitions[#Definitions + 1] = {
	Name = "cmds",
	Aliases = { "commands" },
	Category = "Utility",
	Description = "Listet alle für dich erlaubten Commands, optional nach Kategorie gefiltert.",
	Args = {
		{ Name = "category", Type = "string", Required = false, Description = "Kategorie, z. B. Player oder Moderation" },
	},
	Run = function(context: any, args: any)
		local commands = allowedCommands(context)
		if commands == nil then
			return false, "Die Command-Liste ist nicht verfügbar."
		end
		local category = type(args.category) == "string" and string.lower(args.category) or ""
		local filtered: { any } = {}
		for _, definition in ipairs(commands) do
			if type(definition) == "table" then
				if category == "" or string.lower(tostring(definition.Category or "")) == category then
					table.insert(filtered, definition)
				end
			end
		end
		table.sort(filtered, function(left, right)
			return tostring(left.Name) < tostring(right.Name)
		end)
		local lines: { string } = {}
		for _, definition in ipairs(filtered) do
			if #lines >= MAX_LISTED then
				break
			end
			table.insert(lines, tostring(definition.Name))
		end
		local message = tostring(#filtered) .. " Command(s)"
		if category ~= "" then
			message = message .. " in " .. category
		end
		message = message .. "."
		if #lines > 0 then
			message = message .. "\n" .. table.concat(lines, ", ")
		end
		return true, Util.truncate(message, 500), { commands = filtered }
	end,
}

return Definitions
]=])
add("ServerScriptService/Headcraft/Commands/PermissionChecker", "ModuleScript", 3569032778, [=[
--!strict
-- Command-seitige Rechteprüfung. Alle Entscheidungen fallen serverseitig über
-- den PermissionService; ein Client kann hier nichts überschreiben.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)

local PermissionChecker = {
	Name = "PermissionChecker",
	Dependencies = { "PermissionService" },
}

local framework: any

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		return value.UserId
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	return nil
end

local function getPermissionService(): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, "PermissionService")
	if ok then
		return service
	end
	return nil
end

function PermissionChecker:Init(currentFramework: any)
	framework = currentFramework
end

function PermissionChecker:CanExecute(userId: any, permission: string?): (boolean, string?)
	if permission == nil or permission == "" then
		return true, nil
	end
	if type(permission) ~= "string" or #permission > 100 then
		return false, "Ungültige Berechtigungsanforderung."
	end

	local id = normalizeUserId(userId)
	if id == nil then
		return false, "Ungültige Spielerkennung."
	end

	local service = getPermissionService()
	if service == nil or type(service.Has) ~= "function" then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end

	local ok, allowed = pcall(service.Has, service, id, permission)
	if not ok then
		if framework ~= nil and type(framework.Log) == "table" and type(framework.Log.Warn) == "function" then
			pcall(function()
				framework.Log:Warn("PermissionChecker", "Berechtigungsprüfung fehlgeschlagen", {
					userId = id,
					permission = permission,
					error = tostring(allowed),
				})
			end)
		end
		return false, "Die Berechtigung konnte nicht geprüft werden."
	end
	if allowed == true then
		return true, nil
	end
	return false, "Dir fehlt die Berechtigung: " .. permission
end

-- Einzelne Permission oder eine Liste alternativer Permissions.
function PermissionChecker:CanExecuteCommand(userId: any, definition: any): (boolean, string?)
	if type(definition) ~= "table" then
		return false, "Ungültige Command-Definition."
	end
	local permission = definition.Permission
	if type(permission) == "table" and #permission == 0 then
		return true, nil
	end
	if type(permission) == "table" then
		local lastError = "Dir fehlt die Berechtigung für diesen Befehl."
		for _, candidate in ipairs(permission) do
			local allowed, err = self:CanExecute(userId, candidate)
			if allowed then
				return true, nil
			end
			if type(err) == "string" then
				lastError = err
			end
		end
		return false, lastError
	end
	return self:CanExecute(userId, permission)
end

function PermissionChecker:CanTarget(executorId: any, targetId: any): (boolean, string?)
	local source = normalizeUserId(executorId)
	local destination = normalizeUserId(targetId)
	if source == nil or destination == nil then
		return false, "Ungültige Zielangabe."
	end
	local service = getPermissionService()
	if service == nil or type(service.CanTarget) ~= "function" then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local ok, allowed = pcall(service.CanTarget, service, source, destination)
	if not ok then
		return false, "Die Zielprüfung ist fehlgeschlagen."
	end
	if allowed == true then
		return true, nil
	end
	return false, "Du darfst dieses Ziel nicht bearbeiten."
end

function PermissionChecker:GetRank(userId: any): string
	local service = getPermissionService()
	local id = normalizeUserId(userId)
	if service == nil or id == nil or type(service.GetRank) ~= "function" then
		return "Player"
	end
	local ok, role = pcall(service.GetRank, service, id)
	if ok and type(role) == "table" and type(role.Name) == "string" then
		return role.Name
	end
	return "Player"
end

function PermissionChecker:GetPermissions(userId: any): { string }
	local service = getPermissionService()
	local id = normalizeUserId(userId)
	if service == nil or id == nil or type(service.GetPermissions) ~= "function" then
		return {}
	end
	local ok, permissions = pcall(service.GetPermissions, service, id)
	if ok and type(permissions) == "table" then
		local result: { string } = {}
		for _, permission in ipairs(permissions) do
			if type(permission) == "string" then
				table.insert(result, permission)
			end
		end
		return result
	end
	return {}
end

function PermissionChecker:IsAdmin(userId: any): boolean
	local allowed = self:CanExecute(userId, Constants.Permissions.AdminPanel)
	return allowed
end

return PermissionChecker
]=])
add("ServerScriptService/Headcraft/Commands/TypeRegistry", "ModuleScript", 1887299975, [=[
--!strict
-- Argumenttypen für Commands. Jeder Typ bietet Parse(raw, context) -> (ok, value|err)
-- und Suggest(partial, context) -> {Suggestion}. Weitere Typen können zur Laufzeit
-- über Register(name, definition) nachgerüstet werden.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Util = require(ReplicatedStorage.Headcraft.Shared.Utilities.Util)
local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)

local TypeRegistry = {
	Name = "TypeRegistry",
	Dependencies = { "PermissionService" },
}

type Suggestion = { text: string, display: string, description: string? }

local MAX_SUGGESTIONS = 50
local MAX_RAW = 500
local framework: any
local types: { [string]: any } = {}

local function suggestion(text: string, description: string?): Suggestion
	return { text = text, display = text, description = description }
end

local function beginsWith(value: string, partial: string): boolean
	return string.sub(string.lower(value), 1, #partial) == string.lower(partial)
end

local function fromValues(values: { string }, partial: string): { Suggestion }
	local result: { Suggestion } = {}
	for _, value in ipairs(values) do
		if #result >= MAX_SUGGESTIONS then
			break
		end
		if beginsWith(value, partial) then
			table.insert(result, suggestion(value))
		end
	end
	return result
end

local function tryService(context: any, name: string): any?
	if type(context) ~= "table" or type(context.Framework) ~= "table" then
		return nil
	end
	local frameworkRef: any = context.Framework
	if type(frameworkRef.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(frameworkRef.TryGetService, frameworkRef, name)
	if ok then
		return service
	end
	return nil
end

-- Offline-Ziel: Keine Player-Instanz vorhanden, aber die UserId ist bekannt.
-- Die Felder spiegeln die von Player benötigten Werte, damit Definitionen
-- einheitlich auf target.UserId / target.Name zugreifen können.
local function offlineDescriptor(userId: number, name: string, displayName: string?): any
	return {
		UserId = userId,
		Name = name,
		DisplayName = displayName or name,
		IsOffline = true,
		Offline = true,
	}
end

local function resolveOffline(raw: string): (any?, string?)
	if raw == "" or #raw > 100 then
		return nil, "Ungültige Spielerangabe."
	end
	local numeric = tonumber(raw)
	if numeric ~= nil then
		if numeric % 1 ~= 0 or numeric <= 0 or numeric > 9999999999 then
			return nil, "Ungültige Spieler-ID."
		end
		return offlineDescriptor(numeric, "Spieler " .. tostring(numeric)), nil
	end

	-- Nur echte Namen async auflösen; Sonderausdrücke (all/me/…) werden
	-- ausschließlich von PlayerService:FindPlayers bearbeitet.
	if string.match(raw, "^[%w_]+$") == nil then
		return nil, "Spieler nicht gefunden."
	end
	local ok, userId = pcall(function()
		return Players:GetUserIdFromNameAsync(raw)
	end)
	if not ok or type(userId) ~= "number" or userId % 1 ~= 0 or userId <= 0 then
		return nil, "Spieler nicht gefunden."
	end
	return offlineDescriptor(userId, raw), nil
end

local function findCandidates(raw: string, context: any): { any }
	local result: { any } = {}
	local playerService = tryService(context, "PlayerService")
	local executor = type(context) == "table" and context.Executor or nil
	if playerService ~= nil and type(playerService.FindPlayers) == "function" then
		local ok, found = pcall(playerService.FindPlayers, playerService, raw, executor)
		if ok and type(found) == "table" then
			for _, player in ipairs(found) do
				table.insert(result, player)
			end
			if #result > 0 then
				return result
			end
		end
	end

	local lower = string.lower(raw)
	local special = lower == "me" or lower == "all" or lower == "others"
		or lower == "random" or lower == "admins" or lower == "nonadmins"
	if special or string.sub(raw, 1, 1) == "@" or string.find(raw, ",", 1, true) ~= nil then
		return result
	end
	local found = resolveOffline(raw)
	if found ~= nil then
		table.insert(result, found)
	end
	return result
end

local TARGET_KEYWORDS = {
	{ "me", "Du selbst" },
	{ "all", "Alle Spieler" },
	{ "others", "Alle außer dir" },
	{ "random", "Ein zufälliger Spieler" },
	{ "admins", "Alle Teammitglieder" },
	{ "nonadmins", "Alle Spieler ohne Teamrang" },
}

local function playerSuggestions(partial: string): { Suggestion }
	local result: { Suggestion } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if #result >= MAX_SUGGESTIONS then
			break
		end
		if beginsWith(player.Name, partial) or beginsWith(player.DisplayName, partial) then
			local description: string? = player.DisplayName ~= player.Name and player.DisplayName or nil
			table.insert(result, {
				text = player.Name,
				display = player.Name,
				description = description,
			})
		end
	end
	return result
end

function TypeRegistry:Init(currentFramework: any)
	framework = currentFramework

	self:Register("string", {
		Parse = function(raw: string)
			if type(raw) ~= "string" or #raw > MAX_RAW then
				return false, "Der Text ist ungültig oder zu lang."
			end
			return true, raw
		end,
		Suggest = function()
			return {}
		end,
	})

	self:Register("number", {
		Parse = function(raw: string)
			local value = tonumber(raw)
			if value == nil or value ~= value or value == math.huge or value == -math.huge then
				return false, "Eine gültige Zahl wird erwartet."
			end
			return true, value
		end,
		Suggest = function()
			return {}
		end,
	})

	self:Register("integer", {
		Parse = function(raw: string)
			local value = tonumber(raw)
			if value == nil or value % 1 ~= 0 or value > 9999999999 or value < -9999999999 then
				return false, "Eine ganze Zahl wird erwartet."
			end
			return true, value
		end,
		Suggest = function()
			return {}
		end,
	})

	self:Register("boolean", {
		Parse = function(raw: string)
			local lower = string.lower(raw)
			if lower == "true" or lower == "ja" or lower == "1" or lower == "an" then
				return true, true
			end
			if lower == "false" or lower == "nein" or lower == "0" or lower == "aus" then
				return true, false
			end
			return false, "Erwartet wird true oder false."
		end,
		Suggest = function(partial: string)
			return fromValues({ "true", "false" }, partial)
		end,
	})

	self:Register("player", {
		Parse = function(raw: string, context: any)
			if type(raw) ~= "string" or #raw > 100 then
				return false, "Ungültige Spielerangabe."
			end
			local found = findCandidates(raw, context)
			if #found == 0 then
				return false, "Spieler nicht gefunden."
			end
			if #found > 1 then
				return false, "Die Spielerauswahl ist nicht eindeutig."
			end
			return true, found[1]
		end,
		Suggest = function(partial: string)
			return playerSuggestions(partial)
		end,
	})

	self:Register("players", {
		Parse = function(raw: string, context: any)
			if type(raw) ~= "string" or #raw > 200 then
				return false, "Ungültige Spielerangabe."
			end
			local found = findCandidates(raw, context)
			if #found == 0 then
				return false, "Keine Spieler gefunden."
			end
			if #found > 50 then
				return false, "Zu viele Spieler ausgewählt."
			end
			return true, found
		end,
		Suggest = function(partial: string)
			-- Mehrfachziele: zuerst passende Schlüsselwörter, danach konkrete Spieler.
			local result: { Suggestion } = {}
			for _, keyword in ipairs(TARGET_KEYWORDS) do
				if partial ~= "" and beginsWith(keyword[1], partial) then
					table.insert(result, suggestion(keyword[1], keyword[2]))
				end
			end
			for _, entry in ipairs(playerSuggestions(partial)) do
				if #result >= MAX_SUGGESTIONS then
					break
				end
				table.insert(result, entry)
			end
			return result
		end,
	})

	self:Register("duration", {
		Parse = function(raw: string)
			if type(raw) ~= "string" or #raw > 32 then
				return false, "Ungültige Dauer."
			end
			local seconds, valid = Util.parseDuration(raw)
			if not valid then
				return false, "Ungültige Dauer."
			end
			-- seconds == nil bedeutet "perm" und ist ausdrücklich erlaubt.
			return true, seconds
		end,
		Suggest = function(partial: string)
			return fromValues({ "10m", "1h", "1d", "7d", "perm" }, partial)
		end,
	})

	self:Register("rank", {
		Parse = function(raw: string, context: any)
			if type(raw) ~= "string" or #raw > 32 then
				return false, "Ungültiger Rang."
			end
			local service = tryService(context, "PermissionService")
			if service == nil or type(service.GetRoles) ~= "function" then
				return false, "Das Berechtigungssystem ist nicht verfügbar."
			end
			local ok, roles = pcall(service.GetRoles, service)
			if not ok or type(roles) ~= "table" then
				return false, "Das Berechtigungssystem ist nicht verfügbar."
			end
			for _, role in ipairs(roles) do
				if type(role) == "table" and type(role.Name) == "string"
					and string.lower(role.Name) == string.lower(raw) then
					return true, role.Name
				end
			end
			return false, "Unbekannter Rang."
		end,
		Suggest = function(partial: string, context: any)
			local result: { Suggestion } = {}
			local service = tryService(context, "PermissionService")
			if service ~= nil and type(service.GetRoles) == "function" then
				local ok, roles = pcall(service.GetRoles, service)
				if ok and type(roles) == "table" then
					for _, role in ipairs(roles) do
						if #result >= MAX_SUGGESTIONS then
							break
						end
						if type(role) == "table" and type(role.Name) == "string" and beginsWith(role.Name, partial) then
							table.insert(result, suggestion(role.Name))
						end
					end
				end
			end
			return result
		end,
	})

	-- Nur bekannte Permissions (Constants.Permissions), "Familie.*" einer bekannten Familie oder "*".
	-- Groß-/Kleinschreibung der Eingabe ist egal, gespeichert wird die kanonische Schreibweise.
	local knownPermissions: { [string]: string } = {}
	local knownFamilies: { [string]: string } = {}
	for _, permission in pairs(Constants.Permissions) do
		knownPermissions[string.lower(permission)] = permission
		local family = string.match(permission, "^([%w]+)%.")
		if family then
			knownFamilies[string.lower(family)] = family
		end
	end
	self:Register("permission", {
		Parse = function(raw: string)
			if type(raw) ~= "string" or #raw == 0 or #raw > 100 then
				return false, "Ungültige Berechtigung."
			end
			local lower = string.lower(raw)
			if knownPermissions[lower] then
				return true, knownPermissions[lower]
			end
			local family = string.match(lower, "^([%w]+)%.%*$")
			if family and knownFamilies[family] then
				return true, knownFamilies[family] .. ".*"
			end
			return false, "Unbekannte Berechtigung: " .. Util.truncate(raw, 60)
		end,
		Suggest = function(partial: string, context: any)
			local result: { Suggestion } = {}
			local seen: { [string]: boolean } = {}
			local service = tryService(context, "PermissionService")
			local executorId = type(context) == "table" and context.ExecutorId or nil
			if service ~= nil and type(service.GetPermissions) == "function" and executorId ~= nil then
				local ok, permissions = pcall(service.GetPermissions, service, executorId)
				if ok and type(permissions) == "table" then
					for _, permission in ipairs(permissions) do
						if #result >= MAX_SUGGESTIONS then
							break
						end
						if type(permission) == "string" and not seen[permission] and beginsWith(permission, partial) then
							seen[permission] = true
							table.insert(result, suggestion(permission))
						end
					end
				end
			end
			for _, value in pairs(Constants.Permissions) do
				if #result >= MAX_SUGGESTIONS then
					break
				end
				if type(value) == "string" and not seen[value] and beginsWith(value, partial) then
					seen[value] = true
					table.insert(result, suggestion(value))
				end
			end
			return result
		end,
	})

	self:Register("command", {
		Parse = function(raw: string, context: any)
			if type(raw) ~= "string" or #raw > 64 then
				return false, "Ungültiger Command."
			end
			local registry = tryService(context, "CommandRegistry")
			if registry == nil or type(registry.Get) ~= "function" then
				return false, "Das Command-System ist nicht verfügbar."
			end
			local ok, command = pcall(registry.Get, registry, raw)
			if not ok or type(command) ~= "table" or type(command.Name) ~= "string" then
				return false, "Unbekannter Command."
			end
			return true, command.Name
		end,
		Suggest = function(partial: string, context: any)
			local result: { Suggestion } = {}
			local registry = tryService(context, "CommandRegistry")
			local executorId = type(context) == "table" and context.ExecutorId or nil
			if registry ~= nil and type(registry.GetForUser) == "function" and executorId ~= nil then
				local ok, commands = pcall(registry.GetForUser, registry, executorId)
				if ok and type(commands) == "table" then
					for _, command in ipairs(commands) do
						if #result >= MAX_SUGGESTIONS then
							break
						end
						if type(command) == "table" and type(command.Name) == "string"
							and beginsWith(command.Name, partial) then
							local description = type(command.Description) == "string" and command.Description or nil
							table.insert(result, suggestion(command.Name, description))
						end
					end
				end
			end
			return result
		end,
	})

	self:Register("detectionId", {
		Parse = function(raw: string, context: any)
			if type(raw) ~= "string" or #raw == 0 or #raw > 100 then
				return false, "Ungültige Detection-ID."
			end
			local manager = tryService(context, "DetectionManager")
			if manager == nil or type(manager.GetById) ~= "function" then
				return false, "Anti-Cheat ist nicht geladen."
			end
			local ok, detection = pcall(manager.GetById, manager, raw)
			if not ok or detection == nil then
				return false, "Detection nicht gefunden."
			end
			return true, raw
		end,
		Suggest = function(partial: string, context: any)
			local result: { Suggestion } = {}
			local manager = tryService(context, "DetectionManager")
			if manager ~= nil and type(manager.GetRecent) == "function" then
				local ok, detections = pcall(manager.GetRecent, manager, 25)
				if ok and type(detections) == "table" then
					for _, detection in ipairs(detections) do
						if #result >= MAX_SUGGESTIONS then
							break
						end
						if type(detection) == "table" and type(detection.Id) == "string"
							and beginsWith(detection.Id, partial) then
							local description = type(detection.Category) == "string" and detection.Category or nil
							table.insert(result, suggestion(detection.Id, description))
						end
					end
				end
			end
			return result
		end,
	})
end

function TypeRegistry:Register(name: string, definition: any): (boolean, string?)
	if type(name) ~= "string" or name == "" or #name > 32
		or string.match(name, "^[%w_]+$") == nil then
		return false, "Ungültiger Typname."
	end
	if type(definition) ~= "table" or type(definition.Parse) ~= "function"
		or type(definition.Suggest) ~= "function" then
		return false, "Ein Typ benötigt Parse und Suggest."
	end
	types[string.lower(name)] = definition
	return true, nil
end

function TypeRegistry:Get(name: string): any?
	if type(name) ~= "string" then
		return nil
	end
	return types[string.lower(name)]
end

function TypeRegistry:GetNames(): { string }
	local result: { string } = {}
	for name in types do
		table.insert(result, name)
	end
	table.sort(result)
	return result
end

return TypeRegistry
]=])
add("ServerScriptService/Headcraft/Configuration", "ModuleScript", 3226131221, [=[
--!strict
-- Serverseitige Konfiguration. Diese Tabelle wird nie an Clients repliziert.
return {
	-- Projekt-ID aus /setuproblox bzw. dem Headcraft-Dashboard (Format prj_ + 12 Hex-Zeichen).
	-- Die Projekt-ID ist kein Geheimnis und allein kein Zugangsnachweis.
	ProjectId = "YOUR_PROJECT_ID",
	Credentials = {
		-- API-Key (hcr_…) gehört in den Roblox Secrets Store (Creator Hub → Experience → Secrets),
		-- NIE in ein Skript. Hier steht nur der Name des Secrets.
		SecretName = "headcraft_api_key",
		-- Nur für Tests in Studio, wird außerhalb von Studio ignoriert. Vor dem Veröffentlichen leeren.
		FallbackApiKey = nil,
		-- Signing Secret (hcs_…) – nur nötig, wenn im Dashboard "Signatur erzwingen" aktiv ist.
		-- Bleibt serverseitig (diese Datei wird nie repliziert). Leer lassen, wenn nicht benötigt.
		SigningSecret = nil,
	},
	Backend = {
		Enabled = true,
		-- Alternative: "https://headcraft.cloud/headcraft-bot/api/roblox/v1"
		BaseURL = "https://api.headcraft.cloud/roblox/v1",
		-- Pfad, unter dem hc-api die Routen intern sieht (Teil der X-Signature-Berechnung).
		SignaturePathPrefix = "/api/roblox/v1",
		TimeoutSeconds = 10,
		MaxRetries = 3,
		SyncIntervalSeconds = 15, -- Queues (Moderation, Detections, Events, Sessions) senden
		HeartbeatSeconds = 30,
		CommandPollSeconds = 10, -- Remote-Commands aus dem Dashboard abholen
		ConfigRefreshSeconds = 300,
		DetectionBatchSize = 25, -- maximale Einträge je Queue und Durchlauf
		MaxQueue = 500,
		-- Welche der 11 Event-Typen zusätzlich an POST /events gehen. Join/Leave, Moderation und
		-- Detections meldet das Framework bereits über eigene Routen – dort nur bei Bedarf aktivieren.
		Events = {
			ServerStarted = true, ServerShutdown = true, ConfigurationUpdated = true, ProjectConnected = true,
			PlayerJoined = false, PlayerLeft = false, PlayerBanned = false, PlayerWarned = false,
			PlayerKicked = false, PlayerDetected = false, AntiCheatTriggered = false,
		},
	},
	AntiCheat = {
		Enabled = true,
		DetectionMode = "Monitor",
		AutomaticActions = false,
		RiskDecayPerMinute = 2,
		Thresholds = {
			Log = 0,
			NotifyAdmin = 10,
			Warn = 20,
			Kick = 40,
			TempBan = 70,
			Ban = 100,
		},
		Actions = {
			Log = { Enabled = true },
			NotifyAdmin = { Enabled = true, CooldownSeconds = 15 },
			Warn = { Enabled = true, CooldownSeconds = 60 },
			Kick = { Enabled = true, CooldownSeconds = 120 },
			TempBan = { Enabled = true, CooldownSeconds = 300, DurationSeconds = 86400 },
			Ban = { Enabled = true, CooldownSeconds = 600 },
		},
		Modules = {
			Speed = { Enabled = true },
			Fly = { Enabled = true },
			Noclip = { Enabled = true },
			Teleport = { Enabled = true },
			Jump = { Enabled = true },
			Humanoid = { Enabled = true },
			Physics = { Enabled = true },
			Remote = { Enabled = true },
			-- Strict = true erst aktivieren, wenn das Spiel jede Tool-Vergabe über
			-- DetectionManager:AllowTool(player, toolName) meldet – sonst Fehlalarme bei StarterPack-Tools.
			Tool = { Enabled = true, Strict = false },
			Character = { Enabled = true },
			Pattern = { Enabled = true },
			-- StrictMovers = true nur, wenn das Spiel eigene BodyMover/Constraints im Character mit
			-- InstanceDetection:Authorize markiert. Der Netzwerk-Ownership-Scan ist immer aktiv.
			Instance = { Enabled = true, StrictMovers = false },
		},
	},
	Admin = {
		Enabled = true,
		Prefix = ";",
	},
	Interface = {
		Enabled = true,
		Theme = "Dark",
	},
	Logging = {
		Level = "Info",
		MaxEntries = 1000,
	},
}
]=])
add("ServerScriptService/Headcraft/Configuration/Ranks", "ModuleScript", 1383680406, [=[
--!strict
-- Rangquellen der Serverkonfiguration.
-- Priorität bei der Auflösung: Backend-Sync > DataStore (Headcraft_Ranks) > diese Datei.
-- Der Platzbesitzer (game.CreatorId bzw. Gruppenbesitzer) ist unabhängig davon immer Owner.
--
-- Beispiele:
--   UserIds = { [1234567] = "Admin" },
--   Groups = { { GroupId = 123456, MinRank = 250, Rank = "HeadAdmin" } },
--   Roles = {
--       { Name = "Builder", Priority = 55, Inherits = { "Player" }, Permissions = { "Admin.Panel" }, Color = "#38BDF8" },
--   },

type GroupRankRule = {
	GroupId: number,
	MinRank: number,
	Rank: string,
}

type RoleDefinition = {
	Name: string,
	Priority: number,
	Inherits: { string }?,
	Permissions: { string },
	Color: string,
}

local Ranks = {
	-- Feste UserId-Zuweisungen. Schlüssel dürfen Zahl oder String sein.
	UserIds = {} :: { [any]: string },

	-- Gruppen-Ränge: erreicht ein Spieler mindestens MinRank, erhält er Rank.
	Groups = {} :: { GroupRankRule },

	-- Zusätzliche benutzerdefinierte Rollen (werden beim Start geladen und persistiert).
	Roles = {} :: { [string]: RoleDefinition },
}

return Ranks
]=])
add("ServerScriptService/Headcraft/Core/AdminRequests", "ModuleScript", 1358107506, [=[
--!nonstrict
-- AdminRequests: registriert die Request-Aktionen der Admin-Oberfläche
-- (GetBootstrap, GetOverview, GetPlayers, GetRoles, GetLogs, GetSettings,
-- UpdateSetting) und pflegt den Activity-Feed. Alle Aktionen laufen über
-- RemoteService, damit Validierung, Rate-Limits und Permission-Gate greifen.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)
local Maid = require(Shared.Utilities.Maid)

local AdminRequests = {
	Name = "AdminRequests",
	Dependencies = {},
}

local ACTIVITY_CAPACITY = 200
local OVERVIEW_ACTIVITY_LIMIT = 30
local DETECTION_WINDOW_SECONDS = 3600
local SETTINGS_STORE = "Headcraft_Settings"
local SETTINGS_KEY = "Overrides"

-- Nur diese Pfade dürfen über die UI geändert werden.
local SETTINGS: { [string]: any } = {
	["AntiCheat.Enabled"] = { type = "boolean", antiCheat = true },
	["AntiCheat.DetectionMode"] = { type = "enum", values = { Monitor = true, Enforce = true }, antiCheat = true },
	["AntiCheat.AutomaticActions"] = { type = "boolean", antiCheat = true },
	["AntiCheat.Thresholds.Log"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.NotifyAdmin"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.Warn"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.Kick"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.TempBan"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["AntiCheat.Thresholds.Ban"] = { type = "number", min = 0, max = 10000, antiCheat = true },
	["Admin.Enabled"] = { type = "boolean" },
	["Admin.Prefix"] = { type = "string", minLength = 1, maxLength = 5 },
	["Interface.Enabled"] = { type = "boolean" },
	["Interface.Theme"] = { type = "enum", values = { Dark = true, Light = true } },
	["Logging.Level"] = { type = "enum", values = { Debug = true, Info = true, Warn = true, Error = true } },
	["Backend.Enabled"] = { type = "boolean" },
}

local framework: any
local maid: any

local function setPath(root: any, path: string, value: any)
	local parts = string.split(path, ".")
	local node = root
	for index = 1, #parts - 1 do
		local key = parts[index]
		if type(node[key]) ~= "table" then
			node[key] = {}
		end
		node = node[key]
	end
	node[parts[#parts]] = value
end

local function validateSetting(path: string, value: any): (boolean, string?)
	local spec = SETTINGS[path]
	if spec == nil then
		return false, "Dieser Einstellungspfad ist nicht erlaubt."
	end
	if spec.type == "boolean" then
		if type(value) ~= "boolean" then
			return false, "Für diesen Pfad wird ein Boolean erwartet."
		end
	elseif spec.type == "string" then
		if type(value) ~= "string" then
			return false, "Für diesen Pfad wird ein Text erwartet."
		end
		if spec.minLength ~= nil and #value < spec.minLength then
			return false, "Der Text ist zu kurz."
		end
		if spec.maxLength ~= nil and #value > spec.maxLength then
			return false, "Der Text ist zu lang."
		end
	elseif spec.type == "number" then
		if type(value) ~= "number" or value ~= value then
			return false, "Für diesen Pfad wird eine Zahl erwartet."
		end
		if spec.min ~= nil and value < spec.min then
			return false, "Die Zahl ist zu klein."
		end
		if spec.max ~= nil and value > spec.max then
			return false, "Die Zahl ist zu groß."
		end
	elseif spec.type == "enum" then
		if type(value) ~= "string" or not spec.values[value] then
			return false, "Ungültiger Wert für diesen Pfad."
		end
	else
		return false, "Unbekannter Einstellungstyp."
	end
	return true
end

function AdminRequests:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	self._activity = Ring.new(ACTIVITY_CAPACITY)
	self._overrides = {}
	self._startTime = os.time()
end

function AdminRequests:Start()
	self:_loadSettings()
	self:_connectActivity()

	local remote = framework and framework:TryGetService("RemoteService")
	if remote == nil then
		framework.Log:Warn("AdminRequests", "RemoteService fehlt – Admin-Anfragen sind deaktiviert.")
		return
	end

	remote:OnRequest("GetBootstrap", nil, function(player: Player)
		return self:_getBootstrap(player)
	end)
	remote:OnRequest("GetOverview", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getOverview(player)
	end)
	remote:OnRequest("GetPlayers", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getPlayers(player)
	end)
	remote:OnRequest("GetRoles", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getRoles(player)
	end)
	remote:OnRequest("GetLogs", Constants.Permissions.LogsView, function(player: Player, args: any)
		return self:_getLogs(player, args)
	end)
	remote:OnRequest("GetSettings", Constants.Permissions.AdminPanel, function(player: Player)
		return self:_getSettings(player)
	end)
	remote:OnRequest("UpdateSetting", Constants.Permissions.ServerManage, function(player: Player, args: any)
		return self:_updateSetting(player, args)
	end)
end

function AdminRequests:_loadSettings()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		return
	end
	local success, fetchOk, stored = pcall(function()
		return dataService:Get(SETTINGS_STORE, SETTINGS_KEY)
	end)
	if not success or not fetchOk or type(stored) ~= "table" then
		return
	end
	for path, value in pairs(stored) do
		if type(path) == "string" then
			local valid = validateSetting(path, value)
			if valid then
				setPath(framework.Config, path, value)
				self._overrides[path] = value
			end
		end
	end
end

function AdminRequests:_saveSettings()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		return
	end
	local success, saved = pcall(function()
		return dataService:Set(SETTINGS_STORE, SETTINGS_KEY, Util.deepCopy(self._overrides))
	end)
	if (not success or saved ~= true) and framework ~= nil then
		framework.Log:Warn("AdminRequests", "Einstellungen konnten nicht gespeichert werden.")
	end
end

function AdminRequests:_playerLabel(userId: number): string
	local player = Players:GetPlayerByUserId(userId)
	if player ~= nil then
		return player.Name
	end
	return "UserId " .. tostring(userId)
end

function AdminRequests:_recordActivity(kind: string, message: string, userId: number?)
	local item = {
		Id = HttpService:GenerateGUID(false),
		Kind = kind,
		Message = Util.truncate(message, 300),
		Timestamp = os.time(),
		UserId = userId,
	}
	self._activity:Push(item)

	local remote = framework and framework:TryGetService("RemoteService")
	if remote ~= nil then
		remote:PushToPermission(Constants.Permissions.AdminPanel, Constants.Channels.Activity, item)
	end
end

function AdminRequests:_connectActivity()
	local eventService = framework and framework:TryGetService("EventService")
	if eventService == nil then
		return
	end

	maid:Give(eventService:Connect(Constants.Events.PlayerJoined, function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local name = type(payload.name) == "string" and payload.name or ("UserId " .. tostring(payload.userId))
		self:_recordActivity("Join", name .. " ist dem Server beigetreten.", payload.userId)
	end))

	maid:Give(eventService:Connect(Constants.Events.PlayerLeft, function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local name = type(payload.name) == "string" and payload.name or ("UserId " .. tostring(payload.userId))
		local duration = Util.formatDuration(tonumber(payload.sessionSeconds) or 0)
		self:_recordActivity("Leave", name .. " hat den Server verlassen (" .. duration .. ").", payload.userId)
	end))

	maid:Give(eventService:Connect(Constants.Events.ModerationAction, function(payload: any)
		if type(payload) ~= "table" or type(payload.action) ~= "table" then
			return
		end
		local action = payload.action
		local kind = type(action.Type) == "string" and action.Type or "Aktion"
		local reason = type(action.Reason) == "string" and action.Reason or "Kein Grund angegeben."
		local userId = tonumber(action.UserId)
		self:_recordActivity(
			"Moderation",
			string.format("%s gegen %s: %s", kind, userId ~= nil and self:_playerLabel(userId) or "unbekannt", reason),
			userId
		)
	end))

	maid:Give(eventService:Connect(Constants.Events.Detection, function(payload: any)
		if type(payload) ~= "table" or type(payload.detection) ~= "table" then
			return
		end
		local detection = payload.detection
		local userId = tonumber(detection.UserId)
		self:_recordActivity(
			"Detection",
			string.format(
				"Anti-Cheat: %s bei %s (%s)",
				tostring(detection.Category),
				userId ~= nil and self:_playerLabel(userId) or "unbekannt",
				tostring(detection.Severity)
			),
			userId
		)
	end))

	maid:Give(eventService:Connect(Constants.Events.CommandExecuted, function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local userId = tonumber(payload.userId)
		local status = payload.success == true and "erfolgreich" or "fehlgeschlagen"
		self:_recordActivity(
			"Command",
			string.format(
				"%s hat den Befehl „%s“ ausgeführt (%s).",
				userId ~= nil and self:_playerLabel(userId) or "Unbekannt",
				tostring(payload.commandName),
				status
			),
			userId
		)
	end))
end

function AdminRequests:_getBootstrap(player: Player): any
	local permissionService = framework and framework:TryGetService("PermissionService")
	local rank = { Name = "Player", Priority = 0, Color = "#9CA3AF" }
	local permissions = {}
	local isAdmin = false

	if permissionService ~= nil then
		local success, result = pcall(function()
			return permissionService:GetRank(player.UserId)
		end)
		if success and type(result) == "table" then
			rank = result
		end
		local permissionsSuccess, resolved = pcall(function()
			return permissionService:GetPermissions(player.UserId)
		end)
		if permissionsSuccess and type(resolved) == "table" then
			permissions = resolved
		end
		local adminSuccess, allowed = pcall(function()
			return permissionService:Has(player.UserId, Constants.Permissions.AdminPanel)
		end)
		isAdmin = adminSuccess and allowed == true
	end

	local config = framework.Config or {}
	local theme = "Dark"
	local prefix = ";"
	if type(config.Interface) == "table" and type(config.Interface.Theme) == "string" then
		theme = config.Interface.Theme
	end
	if type(config.Admin) == "table" and type(config.Admin.Prefix) == "string" then
		prefix = config.Admin.Prefix
	end

	return {
		isAdmin = isAdmin,
		rank = rank.Name,
		rankPriority = rank.Priority,
		rankColor = rank.Color,
		permissions = permissions,
		theme = theme,
		prefix = prefix,
		version = Constants.Version,
	}
end

function AdminRequests:_getOverview(player: Player): any
	local playerService = framework and framework:TryGetService("PlayerService")
	local permissionService = framework and framework:TryGetService("PermissionService")
	local riskManager = framework and framework:TryGetService("RiskManager")

	local sessions = {}
	if playerService ~= nil then
		local success, result = pcall(function()
			return playerService:GetSessions()
		end)
		if success and type(result) == "table" then
			sessions = result
		end
	end

	local moderatorsOnline = {}
	for _, session in ipairs(sessions) do
		local isModerator = false
		if permissionService ~= nil then
			local success, allowed = pcall(function()
				return permissionService:Has(session.userId, Constants.Permissions.AdminPanel)
			end)
			isModerator = success and allowed == true
		end
		if isModerator then
			local rankName = "Player"
			if permissionService ~= nil then
				local rankSuccess, rank = pcall(function()
					return permissionService:GetRank(session.userId)
				end)
				if rankSuccess and type(rank) == "table" then
					rankName = rank.Name
				end
			end
			table.insert(moderatorsOnline, {
				userId = session.userId,
				name = session.name,
				displayName = session.displayName,
				rank = rankName,
			})
		end
	end

	local detectionsLastHour = 0
	local detectionManager = framework and framework:TryGetService("DetectionManager")
	if detectionManager ~= nil and type(detectionManager.GetRecent) == "function" then
		local success, recent = pcall(function()
			return detectionManager:GetRecent(1000)
		end)
		if success and type(recent) == "table" then
			local cutoff = os.time() - DETECTION_WINDOW_SECONDS
			for _, detection in ipairs(recent) do
				if type(detection) == "table" and type(detection.Timestamp) == "number" and detection.Timestamp >= cutoff then
					detectionsLastHour += 1
				end
			end
		end
	end

	local recentActivity = {}
	for _, item in ipairs(self._activity:ToArray(true)) do
		if #recentActivity >= OVERVIEW_ACTIVITY_LIMIT then
			break
		end
		table.insert(recentActivity, item)
	end

	local fps = nil
	local fpsSuccess, physicsFps = pcall(function()
		return Workspace:GetRealPhysicsFPS()
	end)
	if fpsSuccess and type(physicsFps) == "number" then
		fps = math.floor(physicsFps + 0.5)
	end

	return {
		server = {
			jobId = game.JobId,
			placeId = game.PlaceId,
			uptime = math.max(0, os.time() - self._startTime),
			players = #Players:GetPlayers(),
			maxPlayers = Players.MaxPlayers,
			fps = fps,
		},
		moderatorsOnline = moderatorsOnline,
		detectionsLastHour = detectionsLastHour,
		recentActivity = recentActivity,
		riskScoresKnown = riskManager ~= nil,
	}
end

function AdminRequests:_getPlayers(player: Player): any
	local playerService = framework and framework:TryGetService("PlayerService")
	local permissionService = framework and framework:TryGetService("PermissionService")
	local riskManager = framework and framework:TryGetService("RiskManager")

	local sessions = {}
	if playerService ~= nil then
		local success, result = pcall(function()
			return playerService:GetSessions()
		end)
		if success and type(result) == "table" then
			sessions = result
		end
	end

	local list = {}
	for _, session in ipairs(sessions) do
		local rankName = "Player"
		local rankPriority = 0
		local rankColor = "#9CA3AF"
		if permissionService ~= nil then
			local success, rank = pcall(function()
				return permissionService:GetRank(session.userId)
			end)
			if success and type(rank) == "table" then
				rankName = rank.Name
				rankPriority = rank.Priority
				rankColor = rank.Color
			end
		end

		local riskScore = 0
		if riskManager ~= nil and type(riskManager.Get) == "function" then
			local success, score = pcall(function()
				return riskManager:Get(session.userId)
			end)
			if success and type(score) == "number" then
				riskScore = score
			end
		end

		table.insert(list, {
			userId = session.userId,
			name = session.name,
			displayName = session.displayName,
			joinedAt = session.joinedAt,
			accountAge = session.accountAge,
			ping = session.ping,
			frozen = session.frozen,
			muted = session.muted,
			rank = rankName,
			rankPriority = rankPriority,
			rankColor = rankColor,
			riskScore = riskScore,
		})
	end

	return list
end

function AdminRequests:_getRoles(player: Player): any
	local permissionService = framework and framework:TryGetService("PermissionService")
	if permissionService == nil then
		return { roles = {}, assignments = {} }
	end
	local rolesSuccess, roles = pcall(function()
		return permissionService:GetRoles()
	end)
	local assignmentsSuccess, assignments = pcall(function()
		return permissionService:GetAssignments()
	end)
	return {
		roles = rolesSuccess and roles or {},
		assignments = assignmentsSuccess and assignments or {},
	}
end

function AdminRequests:_getLogs(player: Player, args: any): any
	if args ~= nil and type(args) ~= "table" then
		return { ok = false, error = "Ungültige Argumente." }
	end
	args = args or {}

	local kind = args.kind
	if kind == nil then
		kind = "Admin"
	end
	if kind ~= "Admin" and kind ~= "Security" and kind ~= "System" then
		return { ok = false, error = "Unbekannte Log-Kategorie." }
	end

	local limit = args.limit
	if limit == nil then
		limit = 100
	end
	if type(limit) ~= "number" or limit % 1 ~= 0 or limit < 1 or limit > 500 then
		return { ok = false, error = "Das Limit muss zwischen 1 und 500 liegen." }
	end

	local entries = {}
	if framework ~= nil and framework.Log ~= nil then
		entries = framework.Log:Get(kind, limit)
	end
	return { kind = kind, entries = entries }
end

function AdminRequests:_getSettings(player: Player): any
	local config = framework.Config or {}

	local antiCheat = type(config.AntiCheat) == "table" and config.AntiCheat or {}
	local admin = type(config.Admin) == "table" and config.Admin or {}
	local interface = type(config.Interface) == "table" and config.Interface or {}
	local logging = type(config.Logging) == "table" and config.Logging or {}

	local status = {}
	local statusSuccess, result = pcall(function()
		return framework:GetStatus()
	end)
	if statusSuccess and type(result) == "table" then
		status = result
	end

	local backendStatus = nil
	for _, name in ipairs({ "Backend", "SyncManager", "Authentication", "APIClient" }) do
		local service = framework:TryGetService(name)
		if service ~= nil and type(service.GetStatus) == "function" then
			local success, value = pcall(function()
				return service:GetStatus()
			end)
			if success and type(value) == "table" then
				backendStatus = value
				break
			end
		end
	end

	return {
		framework = {
			version = Constants.Version,
			started = framework.Started == true,
			status = status,
		},
		antiCheat = {
			enabled = antiCheat.Enabled ~= false,
			mode = antiCheat.DetectionMode or "Monitor",
			automaticActions = antiCheat.AutomaticActions == true,
			thresholds = antiCheat.Thresholds or {},
		},
		admin = {
			enabled = admin.Enabled ~= false,
			prefix = admin.Prefix or ";",
		},
		interface = {
			enabled = interface.Enabled ~= false,
			theme = interface.Theme or "Dark",
		},
		logging = {
			level = logging.Level or "Info",
			maxEntries = logging.MaxEntries or 1000,
		},
		backend = backendStatus or { connected = false, queueSizes = {} },
		overrides = Util.deepCopy(self._overrides),
	}
end

function AdminRequests:_updateSetting(player: Player, args: any): any
	if type(args) ~= "table" then
		return { ok = false, error = "Ungültige Argumente." }
	end
	local path = args.path
	if type(path) ~= "string" or #path == 0 or #path > 64 then
		return { ok = false, error = "Ungültiger Einstellungspfad." }
	end
	local spec = SETTINGS[path]
	if spec == nil then
		return { ok = false, error = "Dieser Einstellungspfad ist nicht erlaubt." }
	end

	if spec.antiCheat then
		local permissionService = framework and framework:TryGetService("PermissionService")
		local allowed = false
		if permissionService ~= nil then
			local success, result = pcall(function()
				return permissionService:Has(player.UserId, Constants.Permissions.AntiCheatManage)
			end)
			allowed = success and result == true
		end
		if not allowed then
			return { ok = false, error = "Für Anti-Cheat-Einstellungen fehlt dir AntiCheat.Manage." }
		end
	end

	local valid, err = validateSetting(path, args.value)
	if not valid then
		return { ok = false, error = err or "Ungültiger Wert." }
	end

	setPath(framework.Config, path, args.value)
	self._overrides[path] = args.value
	self:_saveSettings()

	local eventService = framework and framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.ConfigChanged, { path = path, value = args.value })
	end

	return { path = path, value = args.value }
end

function AdminRequests:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	if self._activity ~= nil then
		self._activity:Clear()
	end
end

return AdminRequests
]=])
add("ServerScriptService/Headcraft/Core/DataService", "ModuleScript", 3301055461, [=[
--!strict
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local sharedRoot = ReplicatedStorage:FindFirstChild("Headcraft")
local sharedInstance = sharedRoot and sharedRoot:FindFirstChild("Shared")
if not sharedInstance then
	error("Headcraft.Shared wurde nicht gefunden.")
end
local sharedFolder: Instance = sharedInstance

local function requireShared(name: string): any
	local moduleScript: Instance? = sharedFolder
	for segment in string.gmatch(name, "[^/]+") do
		moduleScript = moduleScript and moduleScript:FindFirstChild(segment)
	end
	if not moduleScript or not moduleScript:IsA("ModuleScript") then
		error("Shared-Modul fehlt: " .. name)
	end
	return require(moduleScript)
end

local Util = requireShared("Utilities/Util")

local DataService = {
	Name = "DataService",
	Dependencies = {},
}

local framework: any
local stores: { [string]: any } = {}
local cache: { [string]: { value: any } } = {}
local memory: { [string]: { [string]: any } } = {}
local memoryMode = false

local MAX_NAME_LENGTH = 64
local MAX_KEY_LENGTH = 64
local MAX_ATTEMPTS = 3
local MAX_TABLE_ENTRIES = 5000
local MAX_DEPTH = 8

local function enableMemoryMode(reason: any)
	if memoryMode then
		return
	end
	memoryMode = true
	if framework then
		framework.Log:Warn("DataService", "DataStore nicht verfügbar – In-Memory-Fallback ist aktiv", { reason = tostring(reason) })
	end
end

local function normalizeKey(storeName: any, key: any): (boolean, any)
	if type(storeName) ~= "string" or storeName == "" or #storeName > MAX_NAME_LENGTH then
		return false, "Ungültiger Store-Name"
	end
	if type(key) == "number" and key >= 0 and key % 1 == 0 then
		key = tostring(key)
	end
	if type(key) ~= "string" or key == "" or #key > MAX_KEY_LENGTH then
		return false, "Ungültiger Schlüssel"
	end
	return true, key
end

local function cacheKey(storeName: string, key: string): string
	return storeName .. "\0" .. key
end

local function ensureBucket(storeName: string): { [string]: any }
	local bucket = memory[storeName]
	if not bucket then
		bucket = {}
		memory[storeName] = bucket
	end
	return bucket
end

local function memoryGet(storeName: string, key: string): any
	local bucket = memory[storeName]
	if not bucket then
		return nil
	end
	return bucket[key]
end

local function memorySet(storeName: string, key: string, value: any)
	ensureBucket(storeName)[key] = value
end

local function validateValue(value: any, depth: number?, seen: { [any]: boolean }): (boolean, string?)
	depth = depth or 0
	if depth > MAX_DEPTH then
		return false, "Wert ist zu tief verschachtelt"
	end
	local kind = type(value)
	if kind == "nil" or kind == "boolean" then
		return true
	end
	if kind == "number" then
		if value ~= value or math.abs(value) == math.huge then
			return false, "Ungültige Zahl im Wert"
		end
		return true
	end
	if kind == "string" then
		if #value > 1000000 then
			return false, "String im Wert ist zu lang"
		end
		return true
	end
	if kind ~= "table" then
		return false, "Nicht unterstützter Wertstyp: " .. kind
	end
	if seen[value] then
		return false, "Zyklische Tabelle im Wert"
	end
	seen[value] = true
	local count = 0
	for key, child in value do
		count += 1
		if count > MAX_TABLE_ENTRIES then
			seen[value] = nil
			return false, "Tabelle im Wert ist zu groß"
		end
		if type(key) ~= "string" and type(key) ~= "number" then
			seen[value] = nil
			return false, "Ungültiger Tabellenschlüssel im Wert"
		end
		local ok, err = validateValue(child, depth + 1, seen)
		if not ok then
			seen[value] = nil
			return false, err
		end
	end
	seen[value] = nil
	return true
end

local function getStore(storeName: string): any?
	if memoryMode then
		return nil
	end
	local store = stores[storeName]
	if store then
		return store
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(storeName)
	end)
	if not ok then
		enableMemoryMode(result)
		return nil
	end
	stores[storeName] = result
	return result
end

local function hasBudget(kind: string): boolean
	if memoryMode then
		return true
	end
	local requestType = if kind == "Get"
		then Enum.DataStoreRequestType.GetAsync
		else Enum.DataStoreRequestType.SetIncrementAsync
	local ok, budget = pcall(function()
		return DataStoreService:GetRequestBudgetForRequestType(requestType)
	end)
	if not ok then
		return true
	end
	return type(budget) ~= "number" or budget > 0
end

local function callWithRetry(label: string, storeName: string, kind: string, operation: () -> any, stop: (() -> boolean)?): (boolean, any, boolean)
	local lastError: any = "Unbekannter DataStore-Fehler"
	local sawApiError = false

	for attempt = 1, MAX_ATTEMPTS do
		if not hasBudget(kind) then
			lastError = "DataStore-Budget erschöpft"
			task.wait(math.min(0.5 * attempt, 2))
			continue
		end

		local packed: { any } = table.pack(pcall(operation))
		if packed[1] == true then
			return true, packed[2], false
		end

		sawApiError = true
		lastError = packed[2]
		if stop and stop() then
			return false, packed[2], false
		end
		if attempt < MAX_ATTEMPTS then
			task.wait(math.min(0.25 * (2 ^ (attempt - 1)) + math.random() * 0.1, 2))
		end
	end

	if framework then
		framework.Log:Error("DataService", label .. " fehlgeschlagen", { store = storeName, error = tostring(lastError) })
	end
	return false, lastError, sawApiError
end

function DataService:Init(currentFramework: any)
	framework = currentFramework
end

function DataService:Get(storeName: string, key: string): (boolean, any)
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false, normalized
	end
	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)

	local cached = cache[identifier]
	if cached ~= nil then
		return true, Util.deepCopy(cached.value)
	end
	if memoryMode then
		return true, Util.deepCopy(memoryGet(name, normalizedKey))
	end

	local store = getStore(name)
	if not store then
		return true, Util.deepCopy(memoryGet(name, normalizedKey))
	end

	local ok, value, apiFailed = callWithRetry("Get", name, "Get", function()
		return store:GetAsync(normalizedKey)
	end)
	if not ok then
		if apiFailed then
			enableMemoryMode(value)
			return true, Util.deepCopy(memoryGet(name, normalizedKey))
		end
		return false, value
	end

	cache[identifier] = { value = Util.deepCopy(value) }
	return true, Util.deepCopy(value)
end

function DataService:Set(storeName: string, key: string, value: any): boolean
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false
	end
	if value == nil then
		return false
	end
	local valueOk, valueError = validateValue(value, 0, {})
	if not valueOk then
		if framework then
			framework.Log:Warn("DataService", "Wert wurde nicht gespeichert", { reason = valueError })
		end
		return false
	end

	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)
	local storedValue = Util.deepCopy(value)

	if memoryMode then
		memorySet(name, normalizedKey, storedValue)
		cache[identifier] = { value = Util.deepCopy(storedValue) }
		return true
	end

	local store = getStore(name)
	if not store then
		memorySet(name, normalizedKey, storedValue)
		cache[identifier] = { value = Util.deepCopy(storedValue) }
		return true
	end

	local ok, result, apiFailed = callWithRetry("Set", name, "Set", function()
		store:SetAsync(normalizedKey, storedValue)
	end)
	if not ok then
		if apiFailed then
			enableMemoryMode(result)
			memorySet(name, normalizedKey, storedValue)
			cache[identifier] = { value = Util.deepCopy(storedValue) }
			return true
		end
		return false
	end

	cache[identifier] = { value = Util.deepCopy(storedValue) }
	return true
end

function DataService:Update(storeName: string, key: string, transform: (any) -> any): (boolean, any)
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false, normalized
	end
	if type(transform) ~= "function" then
		return false, "Update erwartet eine Funktion"
	end

	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)

	local function applyTransform(old: any): (boolean, any)
		local ok, result = pcall(transform, Util.deepCopy(old))
		if not ok then
			return false, result
		end
		if result == nil then
			return false, "Update-Funktion darf nil nicht zurückgeben"
		end
		local valueOk, valueError = validateValue(result, 0, {})
		if not valueOk then
			return false, valueError
		end
		return true, Util.deepCopy(result)
	end

	if memoryMode then
		local ok, result = applyTransform(memoryGet(name, normalizedKey))
		if not ok then
			return false, result
		end
		memorySet(name, normalizedKey, result)
		cache[identifier] = { value = Util.deepCopy(result) }
		return true, Util.deepCopy(result)
	end

	local store = getStore(name)
	if not store then
		local ok, result = applyTransform(memoryGet(name, normalizedKey))
		if not ok then
			return false, result
		end
		memorySet(name, normalizedKey, result)
		cache[identifier] = { value = Util.deepCopy(result) }
		return true, Util.deepCopy(result)
	end

	local transformFailed = false
	local transformError: any
	local ok, result, apiFailed = callWithRetry("Update", name, "Set", function()
		return store:UpdateAsync(normalizedKey, function(old: any)
			local applied, newValue = applyTransform(old)
			if not applied then
				transformFailed = true
				transformError = newValue
				error(newValue, 0)
			end
			return newValue
		end)
	end, function()
		return transformFailed
	end)

	if transformFailed then
		return false, tostring(transformError)
	end
	if not ok then
		if apiFailed then
			enableMemoryMode(result)
			local applied, newValue = applyTransform(memoryGet(name, normalizedKey))
			if not applied then
				return false, newValue
			end
			memorySet(name, normalizedKey, newValue)
			cache[identifier] = { value = Util.deepCopy(newValue) }
			return true, Util.deepCopy(newValue)
		end
		return false, result
	end

	cache[identifier] = { value = Util.deepCopy(result) }
	return true, Util.deepCopy(result)
end

function DataService:Remove(storeName: string, key: string): boolean
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false
	end
	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)

	if memoryMode then
		memorySet(name, normalizedKey, nil)
		cache[identifier] = { value = nil }
		return true
	end

	local store = getStore(name)
	if not store then
		memorySet(name, normalizedKey, nil)
		cache[identifier] = { value = nil }
		return true
	end

	local ok, result, apiFailed = callWithRetry("Remove", name, "Set", function()
		store:RemoveAsync(normalizedKey)
	end)
	if not ok then
		if apiFailed then
			enableMemoryMode(result)
			memorySet(name, normalizedKey, nil)
			cache[identifier] = { value = nil }
			return true
		end
		return false
	end

	cache[identifier] = { value = nil }
	return true
end

function DataService:IsMemoryMode(): boolean
	return memoryMode
end

function DataService:GetCacheSize(): number
	local count = 0
	for _ in cache do
		count += 1
	end
	return count
end

function DataService:ClearCache(storeName: string?)
	if type(storeName) == "string" then
		local prefix = storeName .. "\0"
		for identifier in cache do
			if string.sub(identifier, 1, #prefix) == prefix then
				cache[identifier] = nil
			end
		end
		return
	end
	table.clear(cache)
end

function DataService:Destroy()
	table.clear(stores)
	table.clear(cache)
	table.clear(memory)
	framework = nil
end

return DataService
]=])
add("ServerScriptService/Headcraft/Core/EventService", "ModuleScript", 2405794076, [=[
--!strict
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local sharedRoot = ReplicatedStorage:FindFirstChild("Headcraft")
local sharedInstance = sharedRoot and sharedRoot:FindFirstChild("Shared")
if not sharedInstance then
	error("Headcraft.Shared wurde nicht gefunden.")
end
local sharedFolder: Instance = sharedInstance

local function requireShared(name: string): any
	local moduleScript: Instance? = sharedFolder
	for segment in string.gmatch(name, "[^/]+") do
		moduleScript = moduleScript and moduleScript:FindFirstChild(segment)
	end
	if not moduleScript or not moduleScript:IsA("ModuleScript") then
		error("Shared-Modul fehlt: " .. name)
	end
	return require(moduleScript)
end

local Constants = requireShared("Constants")
local Signal = requireShared("Utilities/Signal")
local Ring = requireShared("Utilities/Ring")
local Util = requireShared("Utilities/Util")

local EventService = {
	Name = "EventService",
	Dependencies = {},
}

local framework: any
local signals: { [string]: any } = {}
local connections: { any } = {}
local activity = Ring.new(200)

local DISCORD_EVENTS = {
	[Constants.Events.PlayerJoined] = true,
	[Constants.Events.PlayerLeft] = true,
	[Constants.Events.Detection] = true,
	[Constants.Events.ModerationAction] = true,
	[Constants.Events.CommandExecuted] = true,
	[Constants.Events.ServerEvent] = true,
	[Constants.Events.SecurityAlert] = true,
}

local ACTIVITY_EVENTS = {
	[Constants.Events.PlayerJoined] = true,
	[Constants.Events.PlayerLeft] = true,
	[Constants.Events.ModerationAction] = true,
	[Constants.Events.Detection] = true,
	[Constants.Events.CommandExecuted] = true,
}

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" then
		return value
	end
	return string.format("activity-%d-%d", os.time(), math.random(1, 1000000000))
end

local function severityValue(value: any): number
	if type(value) == "number" then
		return value
	end
	if type(value) == "string" then
		return (Constants.Severity :: { [string]: number })[value] or -1
	end
	return -1
end

local function makeActivityItem(eventName: string, payload: { [string]: any }): any?
	local kind: string
	local message: string
	local userId: number?

	if eventName == Constants.Events.PlayerJoined then
		kind = "Join"
		userId = tonumber(payload.userId)
		message = tostring(payload.name or payload.userId or "Unbekannt") .. " ist beigetreten."
	elseif eventName == Constants.Events.PlayerLeft then
		kind = "Leave"
		userId = tonumber(payload.userId)
		message = tostring(payload.name or payload.userId or "Unbekannt") .. " hat den Server verlassen."
	elseif eventName == Constants.Events.ModerationAction then
		local record = type(payload.action) == "table" and payload.action or {}
		kind = "ModerationAction"
		userId = tonumber(record.UserId)
		message = "Moderation: " .. tostring(record.Type or "Aktion") .. " gegen " .. tostring(record.UserId or "?") .. "."
	elseif eventName == Constants.Events.Detection then
		local detection = type(payload.detection) == "table" and payload.detection or {}
		kind = "Detection"
		userId = tonumber(detection.UserId)
		message = "Anti-Cheat: " .. tostring(detection.Category or "Erkennung") .. " bei " .. tostring(detection.UserId or "?") .. "."
	elseif eventName == Constants.Events.CommandExecuted then
		kind = "CommandExecuted"
		userId = tonumber(payload.userId)
		message = "Command " .. tostring(payload.commandName or "?") .. (payload.success == true and " ausgeführt." or " fehlgeschlagen.")
	else
		return nil
	end

	return {
		Id = newId(),
		Kind = kind,
		Message = Util.truncate(message, 160),
		Timestamp = os.time(),
		UserId = userId,
	}
end

local function pushActivity(item: any)
	if not framework then
		return
	end
	local remoteService = framework:TryGetService("RemoteService")
	if remoteService and type(remoteService.PushToPermission) == "function" then
		local ok, err = pcall(remoteService.PushToPermission, remoteService, Constants.Permissions.AdminPanel, Constants.Channels.Activity, item)
		if not ok then
			framework.Log:Warn("EventService", "Aktivitäts-Push fehlgeschlagen", { error = tostring(err) })
		end
	end
end

local function forwardToDiscord(eventName: string, payload: { [string]: any })
	if not framework or not DISCORD_EVENTS[eventName] then
		return
	end
	if eventName == Constants.Events.Detection then
		local detection = type(payload.detection) == "table" and payload.detection or {}
		if severityValue(detection.Severity) < Constants.Severity.Medium then
			return
		end
	end

	local syncManager = framework:TryGetService("SyncManager")
	if syncManager and type(syncManager.QueueEvent) == "function" then
		local ok, err = pcall(syncManager.QueueEvent, syncManager, eventName, Util.deepCopy(payload))
		if not ok then
			framework.Log:Warn("EventService", "Discord-Event konnte nicht eingereiht werden", { event = eventName, error = tostring(err) })
		end
	end
end

function EventService:Init(currentFramework: any)
	framework = currentFramework
end

function EventService:Start()
	framework.Log:Info("EventService", "Event-Bus bereit", { activityCapacity = 200 })
end

function EventService:Fire(eventName: string, payload: any): boolean
	if type(eventName) ~= "string" or eventName == "" or #eventName > 64 then
		if framework then
			framework.Log:Warn("EventService", "Ungültiger Eventname verworfen", { event = tostring(eventName) })
		end
		return false
	end
	if type(payload) ~= "table" then
		if framework then
			framework.Log:Warn("EventService", "Event-Payload muss eine Tabelle sein", { event = eventName })
		end
		return false
	end

	local signal = signals[eventName]
	if not signal then
		signal = Signal.new()
		signals[eventName] = signal
	end

	if eventName == Constants.Events.SecurityAlert and framework then
		framework.Log:Write("Security", "Warn", "EventService", tostring(payload.message or "Sicherheitswarnung"), payload)
	end

	if ACTIVITY_EVENTS[eventName] then
		local item = makeActivityItem(eventName, payload)
		if item then
			activity:Push(item)
			pushActivity(item)
		end
	end

	forwardToDiscord(eventName, payload)
	signal:Fire(payload)
	return true
end

function EventService:Connect(eventName: string, fn: (payload: any) -> ()): any
	if type(eventName) ~= "string" or eventName == "" or #eventName > 64 or type(fn) ~= "function" then
		if framework then
			framework.Log:Warn("EventService", "Ungültige Event-Verbindung verworfen", { event = tostring(eventName) })
		end
		return { Disconnect = function() end }
	end

	local signal = signals[eventName]
	if not signal then
		signal = Signal.new()
		signals[eventName] = signal
	end

	local listenerCount = 0
	for _ in pairs(signal._listeners) do
		listenerCount += 1
	end
	if listenerCount >= 128 then
		if framework then
			framework.Log:Warn("EventService", "Maximale Anzahl an Zuhörern erreicht", { event = eventName })
		end
		return { Disconnect = function() end }
	end

	local inner = signal:Connect(fn)
	local wrapper: any = {}
	function wrapper:Disconnect()
		inner:Disconnect()
		for index, candidate in connections do
			if candidate == wrapper then
				table.remove(connections, index)
				break
			end
		end
	end

	table.insert(connections, wrapper)
	return wrapper
end

function EventService:GetActivity(limit: number?): { any }
	local values = activity:ToArray(true)
	if type(limit) == "number" then
		local count = math.clamp(math.floor(limit), 0, 200)
		while #values > count do
			table.remove(values)
		end
	end
	return values
end

function EventService:GetRecentActivity(limit: number?): { any }
	return self:GetActivity(limit)
end

function EventService:Destroy()
	for _, connection in table.clone(connections) do
		local ok, err = pcall(connection.Disconnect, connection)
		if not ok and framework then
			framework.Log:Warn("EventService", "Verbindung konnte nicht getrennt werden", { error = tostring(err) })
		end
	end
	table.clear(connections)
	table.clear(signals)
	activity:Clear()
	framework = nil
end

return EventService
]=])
add("ServerScriptService/Headcraft/Core/Framework", "ModuleScript", 580685638, [=[
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local root = script.Parent.Parent
local sharedRoot = ReplicatedStorage:FindFirstChild("Headcraft")
local sharedInstance = sharedRoot and sharedRoot:FindFirstChild("Shared")
if not sharedInstance then
	error("Headcraft.Shared wurde nicht gefunden. Bitte das Rojo-Projekt synchronisieren.")
end
local shared: Instance = sharedInstance

local function requireShared(name: string): any
	local moduleScript: Instance? = shared
	for segment in string.gmatch(name, "[^/]+") do
		moduleScript = moduleScript and moduleScript:FindFirstChild(segment)
	end
	if not moduleScript or not moduleScript:IsA("ModuleScript") then
		error("Shared-Modul fehlt: " .. name)
	end
	return require(moduleScript)
end

local Constants = requireShared("Constants")
local Util = requireShared("Utilities/Util")
local LogModule = requireShared("Utilities/Log")

local configModule = root:FindFirstChild("Configuration")
if not configModule or not configModule:IsA("ModuleScript") then
	error("Server-Konfiguration fehlt: ServerScriptService.Headcraft.Configuration")
end

local ServerConfig = require(configModule)
local ClientConfig = requireShared("Configuration")
local Config = Util.deepMerge(ClientConfig, ServerConfig)

local maxEntries = 1000
if type(Config.Logging) == "table" and type(Config.Logging.MaxEntries) == "number" then
	maxEntries = math.clamp(math.floor(Config.Logging.MaxEntries), 1, 10000)
end

local Framework: any = {
	Version = Constants.Version,
	Started = false,
	Config = Config,
	Log = LogModule.new(maxEntries),
	_services = {},
	_status = {},
	_groups = {},
	_loader = nil,
}

function Framework:GetService(name: string): any
	if type(name) ~= "string" or name == "" then
		error("GetService erwartet einen nicht leeren Service-Namen.")
	end
	local service = self._services[name]
	if service == nil then
		error("Unbekannter Service: " .. name)
	end
	return service
end

function Framework:TryGetService(name: string): any?
	if type(name) ~= "string" or name == "" then
		return nil
	end
	return self._services[name]
end

function Framework:RegisterService(name: string, service: any, group: string?)
	if type(name) ~= "string" or name == "" or type(service) ~= "table" then
		error("RegisterService erwartet einen Namen und eine Service-Tabelle.")
	end
	self._services[name] = service
	if type(group) == "string" then
		self._groups[name] = group
	end
	if self._status[name] == nil then
		self._status[name] = "Ok"
	end
end

function Framework:SetServiceStatus(name: string, status: string)
	if type(name) ~= "string" or name == "" then
		return
	end
	local allowed = { Ok = true, Failed = true, Disabled = true }
	if allowed[status] ~= true then
		return
	end
	self._status[name] = status
end

function Framework:GetStatus(): { [string]: any }
	local result: { [string]: any } = {}
	for name, status in pairs(self._status) do
		result[name] = status
	end
	for name, service in pairs(self._services) do
		if self._groups[name] == "Backend" and type(service.GetStatus) == "function" then
			local ok, status = pcall(service.GetStatus, service)
			if ok and type(status) == "table" then
				result.Backend = Util.deepMerge(result.Backend or {}, status)
			end
		end
	end
	return result
end

function Framework:_notifyConfigChanged(path: string, value: any)
	local eventService = self:TryGetService("EventService")
	if eventService and type(eventService.Fire) == "function" then
		local ok, err = pcall(eventService.Fire, eventService, "ConfigChanged", { path = path, value = value })
		if not ok then
			self.Log:Warn("Framework", "ConfigChanged konnte nicht gefeuert werden", { error = tostring(err) })
		end
	end
end

local ALLOWED_THRESHOLDS = { Ban = true, TempBan = true, Kick = true, Warn = true, NotifyAdmin = true, Log = true }
local ALLOWED_ACTIONS = ALLOWED_THRESHOLDS
local ALLOWED_MODULES = {
	Speed = true, Fly = true, Noclip = true, Teleport = true, Jump = true, Humanoid = true,
	Physics = true, Remote = true, Tool = true, Character = true, Pattern = true, Instance = true,
}

function Framework:ApplyRemoteConfig(partial: any): boolean
	if type(partial) ~= "table" then
		return false
	end
	local changed = 0

	local function applyAntiCheat(values: any)
		if type(values) ~= "table" or type(Config.AntiCheat) ~= "table" then
			return
		end
		local target = Config.AntiCheat
		if type(values.Enabled) == "boolean" then
			target.Enabled = values.Enabled
			changed += 1
			self:_notifyConfigChanged("AntiCheat.Enabled", values.Enabled)
		end
		if values.DetectionMode == "Monitor" or values.DetectionMode == "Enforce" then
			target.DetectionMode = values.DetectionMode
			changed += 1
			self:_notifyConfigChanged("AntiCheat.DetectionMode", values.DetectionMode)
		end
		if type(values.AutomaticActions) == "boolean" then
			target.AutomaticActions = values.AutomaticActions
			changed += 1
			self:_notifyConfigChanged("AntiCheat.AutomaticActions", values.AutomaticActions)
		end
		if type(values.RiskDecayPerMinute) == "number" and values.RiskDecayPerMinute >= 0 and values.RiskDecayPerMinute <= 100 then
			target.RiskDecayPerMinute = values.RiskDecayPerMinute
			changed += 1
			self:_notifyConfigChanged("AntiCheat.RiskDecayPerMinute", values.RiskDecayPerMinute)
		end
		if type(values.Thresholds) == "table" and type(target.Thresholds) == "table" then
			for key, value in pairs(values.Thresholds) do
				if ALLOWED_THRESHOLDS[key] == true and type(value) == "number" and value >= 0 and value <= 100000 then
					target.Thresholds[key] = value
					changed += 1
					self:_notifyConfigChanged("AntiCheat.Thresholds." .. key, value)
				end
			end
		end
		if type(values.Actions) == "table" and type(target.Actions) == "table" then
			for key, action in pairs(values.Actions) do
				if ALLOWED_ACTIONS[key] == true and type(action) == "table" and type(target.Actions[key]) == "table" then
					local destination = target.Actions[key]
					if type(action.CooldownSeconds) == "number" and action.CooldownSeconds >= 5 and action.CooldownSeconds <= 3600 then
						destination.CooldownSeconds = action.CooldownSeconds
						changed += 1
						self:_notifyConfigChanged("AntiCheat.Actions." .. key .. ".CooldownSeconds", action.CooldownSeconds)
					end
					if type(action.DurationSeconds) == "number" and action.DurationSeconds >= 60 and action.DurationSeconds <= 2592000 then
						destination.DurationSeconds = action.DurationSeconds
						changed += 1
						self:_notifyConfigChanged("AntiCheat.Actions." .. key .. ".DurationSeconds", action.DurationSeconds)
					end
					if type(action.Enabled) == "boolean" then
						destination.Enabled = action.Enabled
						changed += 1
						self:_notifyConfigChanged("AntiCheat.Actions." .. key .. ".Enabled", action.Enabled)
					end
				end
			end
		end
		if type(values.Modules) == "table" and type(target.Modules) == "table" then
			for key, moduleConfig in pairs(values.Modules) do
				if ALLOWED_MODULES[key] == true and type(moduleConfig) == "table" and type(moduleConfig.Enabled) == "boolean" then
					if type(target.Modules[key]) ~= "table" then
						target.Modules[key] = {}
					end
					target.Modules[key].Enabled = moduleConfig.Enabled
					changed += 1
					self:_notifyConfigChanged("AntiCheat.Modules." .. key .. ".Enabled", moduleConfig.Enabled)
				end
			end
		end
	end

	local function applyAdmin(values: any)
		if type(values) ~= "table" or type(Config.Admin) ~= "table" then
			return
		end
		if type(values.Enabled) == "boolean" then
			Config.Admin.Enabled = values.Enabled
			changed += 1
			self:_notifyConfigChanged("Admin.Enabled", values.Enabled)
		end
		if type(values.Prefix) == "string" and #values.Prefix >= 1 and #values.Prefix <= 8 then
			Config.Admin.Prefix = values.Prefix
			changed += 1
			self:_notifyConfigChanged("Admin.Prefix", values.Prefix)
		end
	end

	local function applyInterface(values: any)
		if type(values) ~= "table" or type(Config.Interface) ~= "table" then
			return
		end
		if type(values.Enabled) == "boolean" then
			Config.Interface.Enabled = values.Enabled
			changed += 1
			self:_notifyConfigChanged("Interface.Enabled", values.Enabled)
		end
		if type(values.Theme) == "string" and #values.Theme >= 1 and #values.Theme <= 32 then
			Config.Interface.Theme = values.Theme
			changed += 1
			self:_notifyConfigChanged("Interface.Theme", values.Theme)
		end
	end

	applyAntiCheat(partial.antiCheat)
	applyAdmin(partial.admin)
	applyInterface(partial.interface)

	if changed > 0 then
		self.Log:Info("Framework", "Ferngesteuerte Konfiguration übernommen", { changes = changed })
	end
	return changed > 0
end

function Framework:Start()
	if self.Started then
		self.Log:Warn("Framework", "Start wurde mehrfach aufgerufen – zweiter Aufruf ignoriert.")
		return
	end
	self.Started = true
	local ok, loaderOrError = pcall(require, script.Parent.ModuleLoader)
	if not ok then
		self.Log:Error("Framework", "ModuleLoader konnte nicht geladen werden", { error = tostring(loaderOrError) })
		return
	end
	self._loader = loaderOrError
	local loadOk, loadError = pcall(loaderOrError.Load, loaderOrError, self)
	if not loadOk then
		self.Log:Error("Framework", "Service-Laden ist fehlgeschlagen", { error = tostring(loadError) })
	end
	self:_createDebugHook()
end

-- Debug-Schnittstelle für Studio-Werkzeuge und Tests. Liegt in ServerScriptService (wird nie repliziert),
-- daher können Clients sie weder sehen noch aufrufen. Plugins/Befehlsleiste haben einen eigenen
-- require-Cache und erreichen die laufende Instanz nur über diesen Weg.
function Framework:_createDebugHook()
	local hook = root:FindFirstChild("HeadcraftDebug")
	if hook then
		hook:Destroy()
	end
	local bindable = Instance.new("BindableFunction")
	bindable.Name = "HeadcraftDebug"
	bindable.OnInvoke = function(action: any, args: any)
		if action == "status" then
			return { started = self.Started, version = self.Version, services = self:GetStatus() }
		elseif action == "logs" then
			local category = type(args) == "table" and args.category or nil
			local limit = type(args) == "table" and tonumber(args.limit) or 100
			return self.Log:Get(category, limit)
		elseif action == "service" and type(args) == "table" and type(args.name) == "string" and type(args.method) == "string" then
			-- Ruft eine Service-Methode auf (nur für Tests in Studio)
			local RunService = game:GetService("RunService")
			if not RunService:IsStudio() then
				return { ok = false, error = "Nur in Studio verfügbar" }
			end
			local service = self:TryGetService(args.name)
			local method = service and service[args.method]
			if type(method) ~= "function" then
				return { ok = false, error = "Unbekannte Methode" }
			end
			local results = table.pack(pcall(method, service, table.unpack(args.args or {})))
			return { ok = results[1], results = { table.unpack(results, 2, results.n) } }
		end
		return { ok = false, error = "Unbekannte Debug-Aktion" }
	end
	bindable.Parent = root
end

function Framework:Destroy()
	if self._loader then
		local order = self._loader:GetOrder()
		for index = #order, 1, -1 do
			local service = self._services[order[index]]
			if service and type(service.Destroy) == "function" then
				local ok, err = pcall(service.Destroy, service)
				if not ok then
					self.Log:Warn("Framework", "Destroy eines Services ist fehlgeschlagen", { service = order[index], error = tostring(err) })
				end
			end
		end
	end
	table.clear(self._services)
	table.clear(self._status)
	table.clear(self._groups)
	self._loader = nil
	self.Started = false
end

return Framework
]=])
add("ServerScriptService/Headcraft/Core/ModuleLoader", "ModuleScript", 726650650, [=[
--!strict
local root = script.Parent.Parent
local FOLDERS = { "Core", "Backend", "Commands", "Moderation", "AntiCheat" }
local MAX_DEPENDENCIES = 32

local ModuleLoader = { _loaded = false, _order = {} }

local function fail(framework, name: string, message: string)
	framework:SetServiceStatus(name, "Failed")
	framework.Log:Error("ModuleLoader", message, { service = name })
end

local function isDisabled(framework, service: any, group: string): boolean
	if service.Disabled == true then
		return true
	end
	local servicesConfig = framework.Config and framework.Config.Services
	if type(servicesConfig) == "table" and servicesConfig[service.Name] == false then
		return true
	end
	if group == "AntiCheat" then
		local antiCheat = framework.Config and framework.Config.AntiCheat
		if type(antiCheat) == "table" and antiCheat.Enabled == false then
			return true
		end
	end
	return false
end

local function collectNodes(framework): { [string]: any }
	local nodes: { [string]: any } = {}

	for _, folderName in FOLDERS do
		local folder = root:FindFirstChild(folderName)
		if not folder or not folder:IsA("Folder") then
			framework.Log:Debug("ModuleLoader", "Ordner nicht vorhanden – wird übersprungen", { folder = folderName })
			continue
		end

		for _, child in folder:GetChildren() do
			if not child:IsA("ModuleScript") then
				continue
			end
			if folderName == "Core" and (child.Name == "Framework" or child.Name == "ModuleLoader") then
				continue
			end

			local ok, service = pcall(require, child)
			if not ok then
				fail(framework, child.Name, "Service konnte nicht geladen werden: " .. tostring(service))
				continue
			end
			if type(service) ~= "table" or type(service.Name) ~= "string" or service.Name == "" or type(service.Init) ~= "function" then
				framework.Log:Debug("ModuleLoader", "Kein Service – wird übersprungen", { module = child.Name })
				continue
			end
			if service.Name ~= child.Name then
				fail(framework, child.Name, "Service-Name entspricht nicht dem Dateinamen: " .. tostring(service.Name))
				continue
			end
			if nodes[service.Name] then
				fail(framework, service.Name, "Doppelter Service-Name")
				continue
			end

			local dependencies: { string } = {}
			if type(service.Dependencies) == "table" then
				for _, dependency in service.Dependencies do
					if type(dependency) == "string" and dependency ~= "" then
						if #dependencies >= MAX_DEPENDENCIES then
							framework.Log:Warn("ModuleLoader", "Zu viele Abhängigkeiten – weitere ignoriert", { service = service.Name })
							break
						end
						table.insert(dependencies, dependency)
					else
						framework.Log:Warn("ModuleLoader", "Ungültige Abhängigkeit ignoriert", { service = service.Name })
					end
				end
			end

			if isDisabled(framework, service, folderName) then
				framework:SetServiceStatus(service.Name, "Disabled")
				framework.Log:Info("ModuleLoader", "Service ist deaktiviert", { service = service.Name })
				continue
			end

			nodes[service.Name] = {
				name = service.Name,
				service = service,
				dependencies = dependencies,
				group = folderName,
			}
		end
	end

	return nodes
end

local function topologicalOrder(framework, nodes: { [string]: any }): { string }
	local visiting: { [string]: boolean } = {}
	local visited: { [string]: boolean } = {}
	local cycleNodes: { [string]: boolean } = {}
	local order: { string } = {}

	local function visit(name: string, stack: { string })
		if visited[name] then
			return
		end
		if visiting[name] then
			local cycle: { string } = {}
			local started = false
			for _, entry in stack do
				if entry == name then
					started = true
				end
				if started then
					table.insert(cycle, entry)
				end
			end
			table.insert(cycle, name)
			for _, entry in cycle do
				cycleNodes[entry] = true
			end
			framework.Log:Error("ModuleLoader", "Abhängigkeitszyklus erkannt: " .. table.concat(cycle, " -> "))
			return
		end

		visiting[name] = true
		table.insert(stack, name)

		local dependencies: { string } = {}
		for _, dependency in nodes[name].dependencies do
			if nodes[dependency] then
				table.insert(dependencies, dependency)
			else
				framework.Log:Debug("ModuleLoader", "Optionale Abhängigkeit nicht vorhanden", { service = name, dependency = dependency })
			end
		end
		table.sort(dependencies)
		for _, dependency in dependencies do
			visit(dependency, stack)
		end

		table.remove(stack)
		visiting[name] = nil
		visited[name] = true
		table.insert(order, name)
	end

	local names: { string } = {}
	for name in nodes do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		visit(name, {})
	end

	local result: { string } = {}
	for _, name in order do
		if not cycleNodes[name] then
			table.insert(result, name)
		end
	end
	for name in cycleNodes do
		fail(framework, name, "Service wurde wegen eines Abhängigkeitszyklus nicht gestartet")
	end
	return result
end

function ModuleLoader:Load(framework: any): { string }
	if self._loaded then
		framework.Log:Warn("ModuleLoader", "Load wurde mehrfach aufgerufen – zweiter Aufruf ignoriert.")
		return table.clone(self._order)
	end
	self._loaded = true

	local nodes = collectNodes(framework)
	local order = topologicalOrder(framework, nodes)
	self._order = order

	for _, name in order do
		local node = nodes[name]
		local ok, result = pcall(node.service.Init, node.service, framework)
		if not ok or result == false then
			local reason = if ok then "Init lieferte false" else tostring(result)
			fail(framework, name, "Init fehlgeschlagen: " .. reason)
		else
			framework:RegisterService(name, node.service, node.group)
			framework:SetServiceStatus(name, "Ok")
		end
	end

	for _, name in order do
		if framework:GetStatus()[name] == "Ok" then
			local node = nodes[name]
			if type(node.service.Start) == "function" then
				task.spawn(function()
					local ok, err = pcall(node.service.Start, node.service)
					if not ok then
						fail(framework, name, "Start fehlgeschlagen: " .. tostring(err))
					end
				end)
			end
		end
	end

	framework.Log:Info("ModuleLoader", "Services initialisiert", { count = #order })
	return table.clone(order)
end

function ModuleLoader:GetOrder(): { string }
	return table.clone(self._order)
end

return ModuleLoader
]=])
add("ServerScriptService/Headcraft/Core/PermissionService", "ModuleScript", 4204181958, [=[
--!nonstrict
-- PermissionService: Rangauflösung, Rechteprüfung und Verwaltung von Rollen.
-- Quellen (absteigende Priorität): Backend-Sync, DataStore (Headcraft_Ranks),
-- Configuration/Ranks.luau (UserIds und Gruppen-Ränge). Der Platzbesitzer ist
-- immer Owner. Individuelle Grants/Revokes überschreiben Rollenrechte,
-- dabei gilt: Revoke > Grant > Rolle.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Signal = require(Shared.Utilities.Signal)
local Maid = require(Shared.Utilities.Maid)
local Util = require(Shared.Utilities.Util)
local RanksConfig = require(script.Parent.Parent.Configuration.Ranks)

local STORE = "Headcraft_Ranks"
local KEY_ASSIGNMENTS = "Assignments"
local KEY_CUSTOM_ROLES = "CustomRoles"

local GROUP_CACHE_SECONDS = 60
local USER_CACHE_SECONDS = 30
local OWNER_CACHE_SECONDS = 60

local PermissionService = {
	Name = "PermissionService",
	Dependencies = {},
	Changed = Signal.new(),
}

local framework: any
local maid: any

-- Aufgelöste, konkrete Permissions (ohne Wildcards) für die Expansion.
local CONCRETE_PERMISSIONS: { string } = {}

local function buildConcretePermissions()
	local list = {}
	for _, value in pairs(Constants.Permissions) do
		if type(value) == "string" and value ~= "*" and string.sub(value, -2) ~= ".*" then
			table.insert(list, value)
		end
	end
	table.sort(list)
	return list
end

local function patternMatches(pattern: string, permission: string): boolean
	if pattern == "*" then
		return true
	end
	if pattern == permission then
		return true
	end
	if string.sub(pattern, -2) == ".*" then
		local prefix = string.sub(pattern, 1, #pattern - 1)
		return string.sub(permission, 1, #prefix) == prefix
	end
	return false
end

local function copyList(values: any): { string }
	local result = {}
	if type(values) ~= "table" then
		return result
	end
	for _, value in ipairs(values) do
		if type(value) == "string" then
			table.insert(result, value)
		end
	end
	return result
end

local function copyRole(role: any): any
	return {
		Name = role.Name,
		Priority = role.Priority,
		Inherits = copyList(role.Inherits),
		Permissions = copyList(role.Permissions),
		Color = role.Color,
	}
end

local function isValidPermission(value: any): boolean
	if type(value) ~= "string" or #value == 0 or #value > 100 then
		return false
	end
	if value == "*" then
		return true
	end
	return string.match(value, "^[%w_]+%.[%w_%.%*]+$") ~= nil
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		return value.UserId
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	return nil
end

function PermissionService:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()

	self._roles = {}
	self._roleIndex = {}
	self._customRoles = {}
	self._assignments = {}
	self._backendAssignments = {}
	self._groupCache = {}
	self._ownerCache = {}
	self._userCache = {}
	self._rolePermissionCache = {}
	self._version = 1
	self._loaded = false

	CONCRETE_PERMISSIONS = buildConcretePermissions()

	for name, role in pairs(Constants.DefaultRoles) do
		self._roles[name] = copyRole(role)
	end

	-- Optionale Start-Rollen aus der Serverkonfiguration.
	if type(RanksConfig.Roles) == "table" then
		for name, role in pairs(RanksConfig.Roles) do
			local normalized = self:_normalizeRole(role, { [name] = true })
			if normalized ~= nil then
				self._roles[normalized.Name] = normalized
				self._customRoles[normalized.Name] = true
			elseif framework ~= nil then
				framework.Log:Warn("PermissionService", "Ungültige Rolle in Ranks.luau verworfen: " .. tostring(name))
			end
		end
	end

	self:_rebuildRoleIndex()

	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		self._groupCache[player.UserId] = nil
		self._ownerCache[player.UserId] = nil
		self._userCache[player.UserId] = nil
	end))
end

function PermissionService:Start()
	self:_loadPersisted()
end

function PermissionService:_rebuildRoleIndex()
	local index = {}
	for name in pairs(self._roles) do
		index[string.lower(name)] = name
	end
	self._roleIndex = index
end

function PermissionService:_findRole(name: any): any?
	if type(name) ~= "string" or name == "" then
		return nil
	end
	local direct = self._roles[name]
	if direct ~= nil then
		return direct
	end
	local canonical = self._roleIndex[string.lower(name)]
	if canonical ~= nil then
		return self._roles[canonical]
	end
	return nil
end

function PermissionService:_normalizeRole(role: any, knownNames: { [string]: boolean }?, allowReserved: boolean?): (any?, string?)
	if type(role) ~= "table" then
		return nil, "Rolle muss eine Tabelle sein."
	end
	if type(role.Name) ~= "string" or #role.Name == 0 or #role.Name > 32 or not string.match(role.Name, "^[%a][%w_]*$") then
		return nil, "Ungültiger Rollenname."
	end
	local minPriority = allowReserved == true and 0 or 1
	local maxPriority = allowReserved == true and 100 or 99
	if type(role.Priority) ~= "number" or role.Priority % 1 ~= 0 or role.Priority < minPriority or role.Priority > maxPriority then
		return nil, string.format("Priorität muss eine ganze Zahl zwischen %d und %d sein.", minPriority, maxPriority)
	end

	local permissions = {}
	if type(role.Permissions) ~= "table" then
		return nil, "Permissions muss eine Liste sein."
	end
	for _, permission in ipairs(role.Permissions) do
		if not isValidPermission(permission) then
			return nil, "Ungültige Permission: " .. tostring(permission)
		end
		table.insert(permissions, permission)
	end

	local inherits = {}
	if type(role.Inherits) == "table" then
		for _, parent in ipairs(role.Inherits) do
			if type(parent) ~= "string" then
				return nil, "Ungültige Vererbung."
			end
			local exists = (knownNames ~= nil and knownNames[parent] == true)
				or self._roles[parent] ~= nil
				or self._roleIndex[string.lower(parent)] ~= nil
			if not exists and parent ~= role.Name then
				return nil, "Unbekannte geerbte Rolle: " .. parent
			end
			table.insert(inherits, parent)
		end
	end

	local color = role.Color
	if type(color) ~= "string" or not string.match(color, "^#%x%x%x%x%x%x$") then
		color = "#9CA3AF"
	end

	return {
		Name = role.Name,
		Priority = role.Priority,
		Inherits = inherits,
		Permissions = permissions,
		Color = color,
	}, nil
end

function PermissionService:_loadPersisted()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		self._loaded = true
		return
	end

	local rolesOk, rolesSuccess, storedRoles = pcall(function()
		return dataService:Get(STORE, KEY_CUSTOM_ROLES)
	end)
	if rolesOk and rolesSuccess and type(storedRoles) == "table" then
		for name, role in pairs(storedRoles) do
			local normalized = self:_normalizeRole(role, nil)
			if normalized ~= nil and normalized.Name == name then
				self._roles[normalized.Name] = normalized
				self._customRoles[normalized.Name] = true
			end
		end
		self:_rebuildRoleIndex()
	elseif not rolesOk and framework ~= nil then
		framework.Log:Warn("PermissionService", "Benutzerdefinierte Rollen konnten nicht geladen werden.")
	end

	local assignmentsOk, assignmentsSuccess, storedAssignments = pcall(function()
		return dataService:Get(STORE, KEY_ASSIGNMENTS)
	end)
	if assignmentsOk and assignmentsSuccess and type(storedAssignments) == "table" then
		for key, entry in pairs(storedAssignments) do
			local userId = tonumber(key)
			if userId ~= nil and userId % 1 == 0 and type(entry) == "table" then
				local rank = nil
				if type(entry.rank) == "string" and self:_findRole(entry.rank) ~= nil then
					rank = self:_findRole(entry.rank).Name
				end
				self._assignments[userId] = {
					rank = rank,
					grants = copyList(entry.grants),
					revokes = copyList(entry.revokes),
				}
			end
		end
	elseif not assignmentsOk and framework ~= nil then
		framework.Log:Warn("PermissionService", "Rangzuweisungen konnten nicht geladen werden.")
	end

	self._version += 1
	self._userCache = {}
	self._rolePermissionCache = {}
	self._loaded = true
end

function PermissionService:_saveAssignments()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		return
	end
	local payload = {}
	for userId, entry in pairs(self._assignments) do
		payload[tostring(userId)] = {
			rank = entry.rank,
			grants = copyList(entry.grants),
			revokes = copyList(entry.revokes),
		}
	end
	local success, result = pcall(function()
		return dataService:Set(STORE, KEY_ASSIGNMENTS, payload)
	end)
	if (not success or result ~= true) and framework ~= nil then
		framework.Log:Warn("PermissionService", "Rangzuweisungen konnten nicht gespeichert werden.")
	end
end

function PermissionService:_saveRoles()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		return
	end
	local payload = {}
	for name in pairs(self._customRoles) do
		local role = self._roles[name]
		if role ~= nil then
			payload[name] = copyRole(role)
		end
	end
	local success, result = pcall(function()
		return dataService:Set(STORE, KEY_CUSTOM_ROLES, payload)
	end)
	if (not success or result ~= true) and framework ~= nil then
		framework.Log:Warn("PermissionService", "Benutzerdefinierte Rollen konnten nicht gespeichert werden.")
	end
end

function PermissionService:_isPlaceOwner(userId: number): boolean
	local cached = self._ownerCache[userId]
	local now = os.clock()
	if cached ~= nil and cached.expires > now then
		return cached.value
	end

	local value = false
	if game.CreatorType == Enum.CreatorType.User then
		value = game.CreatorId == userId
	elseif game.CreatorType == Enum.CreatorType.Group then
		local player = Players:GetPlayerByUserId(userId)
		if player ~= nil then
			local success, rank = pcall(function()
				return player:GetRankInGroup(game.CreatorId)
			end)
			value = success and type(rank) == "number" and rank >= 255
		end
	end

	self._ownerCache[userId] = { value = value, expires = now + OWNER_CACHE_SECONDS }
	return value
end

function PermissionService:_getGroupRank(userId: number): string?
	local groups = RanksConfig.Groups
	if type(groups) ~= "table" or #groups == 0 then
		return nil
	end
	local player = Players:GetPlayerByUserId(userId)
	if player == nil then
		return nil
	end

	local cached = self._groupCache[userId]
	local now = os.clock()
	if cached ~= nil and cached.expires > now then
		return cached.rankName
	end

	local bestName = nil
	local bestPriority = -math.huge
	for _, entry in ipairs(groups) do
		if type(entry) == "table"
			and type(entry.GroupId) == "number"
			and type(entry.MinRank) == "number"
			and type(entry.Rank) == "string" then
			local success, rank = pcall(function()
				return player:GetRankInGroup(entry.GroupId)
			end)
			if success and type(rank) == "number" and rank >= entry.MinRank then
				local role = self:_findRole(entry.Rank)
				local priority = role ~= nil and role.Priority or 0
				if priority > bestPriority then
					bestPriority = priority
					bestName = role ~= nil and role.Name or entry.Rank
				end
			end
		end
	end

	self._groupCache[userId] = { expires = now + GROUP_CACHE_SECONDS, rankName = bestName }
	return bestName
end

function PermissionService:_resolveRankName(userId: number): string
	if self:_isPlaceOwner(userId) then
		return "Owner"
	end

	local backend = self._backendAssignments[userId]
	if backend ~= nil and type(backend.rank) == "string" and self:_findRole(backend.rank) ~= nil then
		return self:_findRole(backend.rank).Name
	end

	local localEntry = self._assignments[userId]
	if localEntry ~= nil and type(localEntry.rank) == "string" and self:_findRole(localEntry.rank) ~= nil then
		return self:_findRole(localEntry.rank).Name
	end

	local configured = nil
	if type(RanksConfig.UserIds) == "table" then
		configured = RanksConfig.UserIds[userId] or RanksConfig.UserIds[tostring(userId)]
	end
	if type(configured) == "string" and self:_findRole(configured) ~= nil then
		return self:_findRole(configured).Name
	end

	local groupRank = self:_getGroupRank(userId)
	if groupRank ~= nil then
		return groupRank
	end

	return "Player"
end

function PermissionService:_getOverrides(userId: number): ({ string }, { string })
	local grants = {}
	local revokes = {}
	local grantSeen = {}
	local revokeSeen = {}

	local function addGrant(value: string)
		if not grantSeen[value] then
			grantSeen[value] = true
			table.insert(grants, value)
		end
	end

	local function addRevoke(value: string)
		if not revokeSeen[value] then
			revokeSeen[value] = true
			table.insert(revokes, value)
		end
	end

	local localEntry = self._assignments[userId]
	if localEntry ~= nil then
		for _, value in ipairs(copyList(localEntry.grants)) do
			addGrant(value)
		end
		for _, value in ipairs(copyList(localEntry.revokes)) do
			addRevoke(value)
		end
	end

	local backend = self._backendAssignments[userId]
	if backend ~= nil then
		for _, value in ipairs(copyList(backend.grants)) do
			addGrant(value)
		end
		for _, value in ipairs(copyList(backend.revokes)) do
			addRevoke(value)
		end
	end

	return grants, revokes
end

function PermissionService:_getRolePermissionSet(roleName: string): { [string]: boolean }
	local cached = self._rolePermissionCache[roleName]
	if cached ~= nil then
		return cached
	end

	local result: { [string]: boolean } = {}
	local visited: { [string]: boolean } = {}

	local function collect(name: string)
		if visited[name] then
			return
		end
		visited[name] = true
		local role = self:_findRole(name)
		if role == nil then
			return
		end
		for _, permission in ipairs(copyList(role.Permissions)) do
			result[permission] = true
		end
		for _, parent in ipairs(copyList(role.Inherits)) do
			collect(parent)
		end
	end

	collect(roleName)
	self._rolePermissionCache[roleName] = result
	return result
end

function PermissionService:_getUserState(userId: number): any
	local cached = self._userCache[userId]
	local now = os.clock()
	if cached ~= nil and cached.version == self._version and cached.expires > now then
		return cached
	end

	local grants, revokes = self:_getOverrides(userId)
	local state = {
		version = self._version,
		expires = now + USER_CACHE_SECONDS,
		roleName = self:_resolveRankName(userId),
		grants = grants,
		revokes = revokes,
	}
	self._userCache[userId] = state
	return state
end

function PermissionService:Has(playerOrUserId: any, permission: string): boolean
	local userId = normalizeUserId(playerOrUserId)
	if userId == nil or type(permission) ~= "string" or permission == "" then
		return false
	end

	local state = self:_getUserState(userId)

	for _, pattern in ipairs(state.revokes) do
		if patternMatches(pattern, permission) then
			return false
		end
	end
	for _, pattern in ipairs(state.grants) do
		if patternMatches(pattern, permission) then
			return true
		end
	end

	local rolePermissions = self:_getRolePermissionSet(state.roleName)
	for pattern in pairs(rolePermissions) do
		if patternMatches(pattern, permission) then
			return true
		end
	end
	return false
end

function PermissionService:GetRank(playerOrUserId: any): any
	local userId = normalizeUserId(playerOrUserId)
	local roleName = "Player"
	if userId ~= nil then
		roleName = self:_getUserState(userId).roleName
	end
	local role = self:_findRole(roleName) or self._roles.Player
	return copyRole(role)
end

function PermissionService:GetPermissions(playerOrUserId: any): { string }
	local userId = normalizeUserId(playerOrUserId)
	if userId == nil then
		return {}
	end

	local state = self:_getUserState(userId)
	local patterns = {}
	local seen = {}

	local function addPattern(value: string)
		if not seen[value] then
			seen[value] = true
			table.insert(patterns, value)
		end
	end

	for pattern in pairs(self:_getRolePermissionSet(state.roleName)) do
		addPattern(pattern)
	end
	for _, pattern in ipairs(state.grants) do
		addPattern(pattern)
	end

	local result = {}
	local resultSeen = {}
	local function addConcrete(value: string)
		if resultSeen[value] then
			return
		end
		for _, revoke in ipairs(state.revokes) do
			if patternMatches(revoke, value) then
				return
			end
		end
		resultSeen[value] = true
		table.insert(result, value)
	end

	for _, pattern in ipairs(patterns) do
		if pattern == "*" then
			for _, concrete in ipairs(CONCRETE_PERMISSIONS) do
				addConcrete(concrete)
			end
		elseif string.sub(pattern, -2) == ".*" then
			local prefix = string.sub(pattern, 1, #pattern - 1)
			for _, concrete in ipairs(CONCRETE_PERMISSIONS) do
				if string.sub(concrete, 1, #prefix) == prefix then
					addConcrete(concrete)
				end
			end
		elseif pattern ~= "" then
			addConcrete(pattern)
		end
	end

	table.sort(result)
	return result
end

function PermissionService:CanTarget(executorId: any, targetId: any): boolean
	local sourceId = normalizeUserId(executorId)
	local destinationId = normalizeUserId(targetId)
	if sourceId == nil or destinationId == nil then
		return false
	end
	if sourceId == destinationId then
		return true
	end
	local executorRank = self:GetRank(sourceId)
	local targetRank = self:GetRank(destinationId)
	if executorRank.Priority >= 100 then
		return true
	end
	return executorRank.Priority > targetRank.Priority
end

function PermissionService:_notifyChanged(userId: number)
	self.Changed:Fire(userId)
	local player = Players:GetPlayerByUserId(userId)
	if player == nil then
		return
	end
	local remote = framework and framework:TryGetService("RemoteService")
	if remote == nil then
		return
	end
	remote:Push(player, Constants.Channels.PermissionsChanged, {
		permissions = self:GetPermissions(userId),
		rank = self:GetRank(userId).Name,
	})
end

function PermissionService:_fireRankChanged(userId: number, rankName: string, by: number?)
	local eventService = framework and framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.RankChanged, { userId = userId, rank = rankName, by = by })
	end
end

function PermissionService:SetRank(executorId: any, targetId: any, rankName: string): (boolean, string?)
	local sourceId = normalizeUserId(executorId)
	local destinationId = normalizeUserId(targetId)
	if sourceId == nil or destinationId == nil then
		return false, "Ungültige Spieler-ID."
	end
	if not self:Has(sourceId, Constants.Permissions.AdminManageRanks) then
		return false, "Dir fehlt die Berechtigung Admin.ManageRanks."
	end
	if sourceId == destinationId then
		return false, "Du kannst deinen eigenen Rang nicht ändern."
	end
	if self._backendAssignments[destinationId] ~= nil and self._backendAssignments[destinationId].rank ~= nil then
		return false, "Dieser Rang wird vom Backend verwaltet."
	end

	local role = self:_findRole(rankName)
	if role == nil then
		return false, "Unbekannter Rang."
	end

	local executorRank = self:GetRank(sourceId)
	if role.Priority >= executorRank.Priority then
		return false, "Du kannst keinen Rang vergeben, der mindestens so hoch ist wie dein eigener."
	end
	if not self:CanTarget(sourceId, destinationId) then
		return false, "Du kannst kein Mitglied mit gleicher oder höherer Priorität bearbeiten."
	end

	local entry = self._assignments[destinationId]
	if entry == nil then
		entry = { rank = nil, grants = {}, revokes = {} }
		self._assignments[destinationId] = entry
	end
	entry.rank = role.Name

	self._version += 1
	self:_saveAssignments()
	self:_fireRankChanged(destinationId, role.Name, sourceId)
	self:_notifyChanged(destinationId)
	return true
end

function PermissionService:RemoveRank(executorId: any, targetId: any): (boolean, string?)
	local sourceId = normalizeUserId(executorId)
	local destinationId = normalizeUserId(targetId)
	if sourceId == nil or destinationId == nil then
		return false, "Ungültige Spieler-ID."
	end
	if not self:Has(sourceId, Constants.Permissions.AdminManageRanks) then
		return false, "Dir fehlt die Berechtigung Admin.ManageRanks."
	end
	if sourceId == destinationId then
		return false, "Du kannst deinen eigenen Rang nicht entfernen."
	end
	if self._backendAssignments[destinationId] ~= nil and self._backendAssignments[destinationId].rank ~= nil then
		return false, "Dieser Rang wird vom Backend verwaltet."
	end

	local entry = self._assignments[destinationId]
	if entry == nil or entry.rank == nil then
		return false, "Dieser Spieler hat keinen zugewiesenen Rang."
	end
	if not self:CanTarget(sourceId, destinationId) then
		return false, "Du kannst kein Mitglied mit gleicher oder höherer Priorität bearbeiten."
	end

	entry.rank = nil
	self._version += 1
	self:_saveAssignments()
	self:_fireRankChanged(destinationId, self:_resolveRankName(destinationId), sourceId)
	self:_notifyChanged(destinationId)
	return true
end

function PermissionService:_updateOverrides(executorId: any, targetId: any, permission: string, isGrant: boolean): (boolean, string?)
	local sourceId = normalizeUserId(executorId)
	local destinationId = normalizeUserId(targetId)
	if sourceId == nil or destinationId == nil then
		return false, "Ungültige Spieler-ID."
	end
	if not self:Has(sourceId, Constants.Permissions.AdminManagePermissions) then
		return false, "Dir fehlt die Berechtigung Admin.ManagePermissions."
	end
	if not isValidPermission(permission) then
		return false, "Ungültige Permission."
	end
	if not self:CanTarget(sourceId, destinationId) then
		return false, "Du kannst kein Mitglied mit gleicher oder höherer Priorität bearbeiten."
	end
	if isGrant and not self:Has(sourceId, permission) then
		return false, "Du kannst keine Berechtigung vergeben, die du selbst nicht besitzt."
	end

	local entry = self._assignments[destinationId]
	if entry == nil then
		entry = { rank = nil, grants = {}, revokes = {} }
		self._assignments[destinationId] = entry
	end
	entry.grants = copyList(entry.grants)
	entry.revokes = copyList(entry.revokes)

	local function removeFrom(list: { string }, value: string)
		for index = #list, 1, -1 do
			if list[index] == value then
				table.remove(list, index)
			end
		end
	end

	if isGrant then
		removeFrom(entry.revokes, permission)
		if not table.find(entry.grants, permission) then
			table.insert(entry.grants, permission)
		end
	else
		removeFrom(entry.grants, permission)
		if not table.find(entry.revokes, permission) then
			table.insert(entry.revokes, permission)
		end
	end

	self._version += 1
	self:_saveAssignments()
	self:_notifyChanged(destinationId)
	return true
end

function PermissionService:Grant(executorId: any, targetId: any, permission: string): (boolean, string?)
	return self:_updateOverrides(executorId, targetId, permission, true)
end

function PermissionService:Revoke(executorId: any, targetId: any, permission: string): (boolean, string?)
	return self:_updateOverrides(executorId, targetId, permission, false)
end

function PermissionService:GetRoles(): { any }
	local result = {}
	for _, role in pairs(self._roles) do
		table.insert(result, copyRole(role))
	end
	table.sort(result, function(left, right)
		if left.Priority ~= right.Priority then
			return left.Priority > right.Priority
		end
		return left.Name < right.Name
	end)
	return result
end

function PermissionService:CreateRole(executorId: any, role: any): (boolean, string?)
	local sourceId = normalizeUserId(executorId)
	if sourceId == nil then
		return false, "Ungültige Spieler-ID."
	end
	if not self:Has(sourceId, Constants.Permissions.AdminManagePermissions) then
		return false, "Dir fehlt die Berechtigung Admin.ManagePermissions."
	end

	local knownNames = {}
	for name in pairs(self._roles) do
		knownNames[name] = true
	end
	if type(role) == "table" and type(role.Name) == "string" then
		knownNames[role.Name] = true
	end

	local normalized, err = self:_normalizeRole(role, knownNames)
	if normalized == nil then
		return false, err or "Ungültige Rolle."
	end
	if self._roles[normalized.Name] ~= nil then
		return false, "Eine Rolle mit diesem Namen existiert bereits."
	end

	local executorRank = self:GetRank(sourceId)
	if normalized.Priority >= executorRank.Priority then
		return false, "Du kannst keine Rolle mit gleicher oder höherer Priorität erstellen."
	end

	self._roles[normalized.Name] = normalized
	self._customRoles[normalized.Name] = true
	self._version += 1
	self._rolePermissionCache = {}
	self:_rebuildRoleIndex()
	self:_saveRoles()
	return true
end

function PermissionService:DeleteRole(executorId: any, name: string): (boolean, string?)
	local sourceId = normalizeUserId(executorId)
	if sourceId == nil then
		return false, "Ungültige Spieler-ID."
	end
	if not self:Has(sourceId, Constants.Permissions.AdminManagePermissions) then
		return false, "Dir fehlt die Berechtigung Admin.ManagePermissions."
	end
	if type(name) ~= "string" then
		return false, "Ungültiger Rollenname."
	end
	if Constants.DefaultRoles[name] ~= nil then
		return false, "Standardrollen können nicht gelöscht werden."
	end
	local role = self:_findRole(name)
	if role == nil then
		return false, "Unbekannte Rolle."
	end
	local executorRank = self:GetRank(sourceId)
	if role.Priority >= executorRank.Priority then
		return false, "Du kannst keine Rolle mit gleicher oder höherer Priorität löschen."
	end

	for _, entry in pairs(self._assignments) do
		if entry.rank == role.Name then
			return false, "Die Rolle wird noch verwendet."
		end
	end
	for _, entry in pairs(self._backendAssignments) do
		if entry.rank == role.Name then
			return false, "Die Rolle wird noch verwendet."
		end
	end

	self._roles[role.Name] = nil
	self._customRoles[role.Name] = nil
	self._version += 1
	self._rolePermissionCache = {}
	self:_rebuildRoleIndex()
	self:_saveRoles()
	return true
end

function PermissionService:GetAssignments(): { any }
	local byUser: { [number]: any } = {}

	for userId, entry in pairs(self._assignments) do
		byUser[userId] = {
			userId = userId,
			rank = entry.rank,
			grants = copyList(entry.grants),
			revokes = copyList(entry.revokes),
			source = "Local",
		}
	end

	for userId, entry in pairs(self._backendAssignments) do
		local merged = byUser[userId]
		if merged == nil then
			merged = { userId = userId, rank = nil, grants = {}, revokes = {}, source = "Backend" }
			byUser[userId] = merged
		end
		if type(entry.rank) == "string" then
			merged.rank = entry.rank
			merged.source = "Backend"
		end
		for _, permission in ipairs(copyList(entry.grants)) do
			if not table.find(merged.grants, permission) then
				table.insert(merged.grants, permission)
			end
		end
		for _, permission in ipairs(copyList(entry.revokes)) do
			if not table.find(merged.revokes, permission) then
				table.insert(merged.revokes, permission)
			end
		end
	end

	local result = {}
	for _, entry in pairs(byUser) do
		if entry.rank ~= nil or #entry.grants > 0 or #entry.revokes > 0 then
			table.insert(result, entry)
		end
	end
	table.sort(result, function(left, right)
		return left.userId < right.userId
	end)
	return result
end

-- Merge der Backend-Antwort von GET /permissions. Rollen werden übernommen,
-- Rangzuweisungen aus dem Backend haben Vorrang vor DataStore und Konfiguration.
function PermissionService:ApplyBackendSync(payload: any): (boolean, string?)
	if type(payload) ~= "table" then
		return false, "Ungültige Synchronisationsdaten."
	end

	local affected: { [number]: boolean } = {}
	local changed = false

	if type(payload.roles) == "table" then
		local knownNames = {}
		for name in pairs(self._roles) do
			knownNames[name] = true
		end
		for _, role in ipairs(payload.roles) do
			if type(role) == "table" and type(role.Name) == "string" then
				knownNames[role.Name] = true
			end
		end
		for _, role in ipairs(payload.roles) do
			local normalized, err = self:_normalizeRole(role, knownNames, true)
			if normalized ~= nil then
				self._roles[normalized.Name] = normalized
				self._customRoles[normalized.Name] = true
				changed = true
			elseif framework ~= nil then
				framework.Log:Warn("PermissionService", "Backend-Rolle verworfen: " .. tostring(err))
			end
		end
	end

	if type(payload.assignments) == "table" then
		for _, assignment in ipairs(payload.assignments) do
			if type(assignment) == "table" then
				local userId = tonumber(assignment.userId)
				if userId ~= nil and userId % 1 == 0 and userId > 0 then
					local rank = nil
					if type(assignment.rank) == "string" then
						local role = self:_findRole(assignment.rank)
						if role ~= nil then
							rank = role.Name
						end
					end
					self._backendAssignments[userId] = {
						rank = rank,
						grants = copyList(assignment.grants),
						revokes = copyList(assignment.revokes),
					}
					affected[userId] = true
					changed = true
				end
			end
		end
	end

	if changed then
		self._version += 1
		self._rolePermissionCache = {}
		self:_rebuildRoleIndex()
		if type(payload.roles) == "table" then
			self:_saveRoles()
		end
		for userId in pairs(affected) do
			self:_notifyChanged(userId)
		end
	end

	return true
end

PermissionService.SyncFromBackend = PermissionService.ApplyBackendSync

function PermissionService:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	self._userCache = {}
	self._groupCache = {}
	self._ownerCache = {}
	self._rolePermissionCache = {}
	self.Changed:DisconnectAll()
end

return PermissionService
]=])
add("ServerScriptService/Headcraft/Core/PlayerService", "ModuleScript", 4096325515, [=[
--!nonstrict
-- PlayerService: Sitzungsdaten, Join/Leave-Lebenszyklus, Bancheck und
-- Spielerauswahl für Commands und UI. Kein Loop pro Spieler.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Maid = require(Shared.Utilities.Maid)
local Util = require(Shared.Utilities.Util)

local PlayerService = {
	Name = "PlayerService",
	Dependencies = {},
}

local framework: any
local maid: any

local function normalizeExecutorId(executor: any): number?
	if typeof(executor) == "Instance" and executor:IsA("Player") then
		return executor.UserId
	end
	if type(executor) == "number" and executor % 1 == 0 and executor > 0 then
		return executor
	end
	return nil
end

local function copySession(session: any): any
	return {
		userId = session.userId,
		name = session.name,
		displayName = session.displayName,
		joinedAt = session.joinedAt,
		accountAge = session.accountAge,
		ping = session.ping,
		frozen = session.frozen,
		muted = session.muted,
	}
end

function PlayerService:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	self._sessions = {}
end

function PlayerService:Start()
	maid:Give(Players.PlayerAdded:Connect(function(player: Player)
		self:_onPlayerAdded(player)
	end))
	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		self:_onPlayerRemoving(player)
	end))

	-- Spieler, die vor dem Start des Services bereits verbunden waren.
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			self:_onPlayerAdded(player)
		end)
	end
end

function PlayerService:_isBanned(player: Player): any?
	local banService = framework and framework:TryGetService("BanService")
	if banService == nil or type(banService.CheckBan) ~= "function" then
		return nil
	end
	local success, record = pcall(function()
		return banService:CheckBan(player.UserId)
	end)
	if success and type(record) == "table" then
		return record
	end
	return nil
end

function PlayerService:_onPlayerAdded(player: Player)
	if self._sessions[player.UserId] ~= nil then
		return
	end

	local record = self:_isBanned(player)
	if record ~= nil then
		local reason = type(record.Reason) == "string" and record.Reason ~= "" and record.Reason or "Kein Grund angegeben."
		if framework ~= nil then
			framework.Log:Write("Security", "Warn", "PlayerService", "Gebannter Spieler abgewiesen.", {
				userId = player.UserId,
				name = player.Name,
				reason = reason,
			})
		end
		if player.Parent ~= nil then
			player:Kick("Du bist von diesem Server gebannt.\nGrund: " .. Util.truncate(reason, 200))
		end
		return
	end
	self._sessions[player.UserId] = {
		userId = player.UserId,
		name = player.Name,
		displayName = player.DisplayName,
		joinedAt = os.time(),
		accountAge = player.AccountAge,
		ping = 0,
		frozen = false,
		muted = false,
	}

	local eventService = framework and framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.PlayerJoined, { userId = player.UserId, name = player.Name })
	end
end

function PlayerService:_onPlayerRemoving(player: Player)
	local session = self._sessions[player.UserId]
	if session == nil then
		return
	end
	self._sessions[player.UserId] = nil

	local sessionSeconds = math.max(0, os.time() - (tonumber(session.joinedAt) or os.time()))
	local eventService = framework and framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.PlayerLeft, {
			userId = player.UserId,
			name = player.Name,
			sessionSeconds = sessionSeconds,
		})
	end
end

function PlayerService:_isMuted(userId: number): boolean
	local muteService = framework and framework:TryGetService("MuteService")
	if muteService == nil or type(muteService.IsMuted) ~= "function" then
		return false
	end
	local success, muted = pcall(function()
		return muteService:IsMuted(userId)
	end)
	return success and muted == true
end

function PlayerService:GetSession(userId: number): any?
	if type(userId) ~= "number" then
		return nil
	end
	local session = self._sessions[userId]
	if session == nil then
		return nil
	end
	local player = Players:GetPlayerByUserId(userId)
	if player ~= nil then
		local success, ping = pcall(function()
			return player:GetNetworkPing()
		end)
		if success and type(ping) == "number" then
			session.ping = math.floor(ping * 1000 + 0.5)
		end
		session.muted = self:_isMuted(userId)
	end
	return copySession(session)
end

function PlayerService:GetSessions(): { any }
	local result = {}
	for _, session in pairs(self._sessions) do
		table.insert(result, self:GetSession(session.userId) or copySession(session))
	end
	table.sort(result, function(left, right)
		return (left.joinedAt or 0) < (right.joinedAt or 0)
	end)
	return result
end

function PlayerService:SetFrozen(userId: number, frozen: boolean): boolean
	local session = self._sessions[userId]
	if session == nil then
		return false
	end
	session.frozen = frozen == true
	local player = Players:GetPlayerByUserId(userId)
	local remote = framework and framework:TryGetService("RemoteService")
	if player ~= nil and remote ~= nil then
		remote:Push(player, Constants.Channels.Freeze, { frozen = session.frozen })
	end
	return true
end

function PlayerService:IsFrozen(userId: number): boolean
	local session = self._sessions[userId]
	return session ~= nil and session.frozen == true
end

function PlayerService:_hasAdminPanel(userId: number): boolean
	local permissionService = framework and framework:TryGetService("PermissionService")
	if permissionService == nil then
		return false
	end
	local success, allowed = pcall(function()
		return permissionService:Has(userId, Constants.Permissions.AdminPanel)
	end)
	return success and allowed == true
end

function PlayerService:_addUnique(list: { Player }, seen: { [number]: boolean }, player: Player?)
	if player == nil or seen[player.UserId] then
		return
	end
	seen[player.UserId] = true
	table.insert(list, player)
end

function PlayerService:_resolveToken(token: string, executorId: number?, list: { Player }, seen: { [number]: boolean })
	local trimmed = string.gsub(token, "^%s*(.-)%s*$", "%1")
	if trimmed == "" then
		return
	end
	local lower = string.lower(trimmed)

	if lower == "me" then
		if executorId ~= nil then
			self:_addUnique(list, seen, Players:GetPlayerByUserId(executorId))
		end
		return
	elseif lower == "all" then
		for _, player in ipairs(Players:GetPlayers()) do
			self:_addUnique(list, seen, player)
		end
		return
	elseif lower == "others" then
		for _, player in ipairs(Players:GetPlayers()) do
			if player.UserId ~= executorId then
				self:_addUnique(list, seen, player)
			end
		end
		return
	elseif lower == "random" then
		local candidates = {}
		for _, player in ipairs(Players:GetPlayers()) do
			if player.UserId ~= executorId then
				table.insert(candidates, player)
			end
		end
		if #candidates == 0 then
			for _, player in ipairs(Players:GetPlayers()) do
				table.insert(candidates, player)
			end
		end
		if #candidates > 0 then
			self:_addUnique(list, seen, candidates[math.random(1, #candidates)])
		end
		return
	elseif lower == "admins" or lower == "nonadmins" then
		local wantAdmins = lower == "admins"
		for _, player in ipairs(Players:GetPlayers()) do
			if self:_hasAdminPanel(player.UserId) == wantAdmins then
				self:_addUnique(list, seen, player)
			end
		end
		return
	end

	if string.sub(trimmed, 1, 1) == "@" then
		local partial = string.lower(string.sub(trimmed, 2))
		if partial == "" then
			return
		end
		for _, player in ipairs(Players:GetPlayers()) do
			if string.sub(string.lower(player.DisplayName), 1, #partial) == partial then
				self:_addUnique(list, seen, player)
			end
		end
		return
	end

	local asNumber = tonumber(trimmed)
	if asNumber ~= nil and asNumber % 1 == 0 and asNumber > 0 then
		local player = Players:GetPlayerByUserId(asNumber)
		if player ~= nil then
			self:_addUnique(list, seen, player)
			return
		end
		for _, candidate in ipairs(Players:GetPlayers()) do
			if candidate.UserId == asNumber then
				self:_addUnique(list, seen, candidate)
				return
			end
		end
	end

	local partial = lower
	for _, player in ipairs(Players:GetPlayers()) do
		if string.sub(string.lower(player.Name), 1, #partial) == partial
			or string.sub(string.lower(player.DisplayName), 1, #partial) == partial then
			self:_addUnique(list, seen, player)
		end
	end
end

function PlayerService:FindPlayers(query: string, executor: any): { Player }
	local list: { Player } = {}
	local seen: { [number]: boolean } = {}
	if type(query) ~= "string" or query == "" then
		return list
	end
	local executorId = normalizeExecutorId(executor)

	local tokens = string.split(query, ",")
	if #tokens > 1 then
		for _, token in ipairs(tokens) do
			self:_resolveToken(token, executorId, list, seen)
		end
		return list
	end

	self:_resolveToken(query, executorId, list, seen)
	return list
end

function PlayerService:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	self._sessions = {}
end

return PlayerService
]=])
add("ServerScriptService/Headcraft/Core/RemoteService", "ModuleScript", 2160340442, [=[
--!nonstrict
-- RemoteService: einzige Schnittstelle zwischen Client und Server.
-- Jeder Eingang wird typgeprüft, größenbegrenzt, ratenbegrenzt und – falls
-- gefordert – serverseitig gegen eine Permission geprüft. Alles, was vom
-- Client kommt, gilt als nicht vertrauenswürdig.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local RateLimiter = require(Shared.Utilities.RateLimiter)
local Maid = require(Shared.Utilities.Maid)

local RemoteService = {
	Name = "RemoteService",
	Dependencies = {},
}

-- Grenzen für Client-Eingaben laut Vertrag (§3).
local INPUT_LIMITS = {
	maxString = 500,
	maxEntries = 50,
	maxDepth = 3,
}

-- Grenzen für Server-Pushes (etwas großzügiger, aber weiterhin begrenzt).
local PUSH_LIMITS = {
	maxString = 4000,
	maxEntries = 200,
	maxDepth = 6,
	maxBytes = 60000,
}

-- Ratenbegrenzung pro Spieler.
local RATE_LIMITS = {
	Command = { limit = 10, window = 10 },
	Request = { limit = 30, window = 10 },
	Autocomplete = { limit = 20, window = 5 },
	ClientReport = { limit = 20, window = 10 },
}

local ALLOWED_CHANNELS: { [string]: boolean } = {}
for _, channel in pairs(Constants.Channels) do
	ALLOWED_CHANNELS[channel] = true
end

local framework: any
local maid: any

local function validateValue(value: any, depth: number, limits: any): (boolean, string?)
	local valueType = type(value)
	if valueType == "nil" then
		return true
	elseif valueType == "string" then
		if #value > limits.maxString then
			return false, "Text überschreitet das Größenlimit."
		end
	elseif valueType == "number" or valueType == "boolean" then
		return true
	elseif valueType == "table" then
		if depth >= limits.maxDepth then
			return false, "Tabelle ist zu tief verschachtelt."
		end
		local count = 0
		for key, child in pairs(value) do
			count += 1
			if count > limits.maxEntries then
				return false, "Tabelle enthält zu viele Einträge."
			end
			local keyType = type(key)
			if keyType ~= "string" and keyType ~= "number" then
				return false, "Ungültiger Tabellenschlüssel."
			end
			local ok, err = validateValue(child, depth + 1, limits)
			if not ok then
				return false, err
			end
		end
	else
		return false, "Nicht unterstützter Datentyp."
	end
	return true
end

function RemoteService:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()

	self._requests = {}
	self._commandHandler = nil
	self._autocompleteHandler = nil
	self._clientReportHandler = nil

	self._limiters = {}
	for name, settings in pairs(RATE_LIMITS) do
		self._limiters[name] = RateLimiter.new(settings.limit, settings.window)
	end

	local headcraft = ReplicatedStorage:FindFirstChild("Headcraft")
	if headcraft == nil then
		headcraft = Instance.new("Folder")
		headcraft.Name = "Headcraft"
		headcraft.Parent = ReplicatedStorage
	end

	local remotes = headcraft:FindFirstChild("Remotes")
	if remotes == nil then
		remotes = Instance.new("Folder")
		remotes.Name = "Remotes"
		remotes.Parent = headcraft
	end
	self._remotes = remotes

	local function ensure(className: string, name: string)
		local instance = remotes:FindFirstChild(name)
		if instance ~= nil and not instance:IsA(className) then
			instance:Destroy()
			instance = nil
		end
		if instance == nil then
			instance = Instance.new(className)
			instance.Name = name
			instance.Parent = remotes
		end
		return instance
	end

	self._commandRemote = ensure("RemoteFunction", Constants.RemoteNames.Command)
	self._requestRemote = ensure("RemoteFunction", Constants.RemoteNames.Request)
	self._autocompleteRemote = ensure("RemoteFunction", Constants.RemoteNames.Autocomplete)
	self._pushRemote = ensure("RemoteEvent", Constants.RemoteNames.Push)
	self._clientReportRemote = ensure("RemoteEvent", Constants.RemoteNames.ClientReport)

	self:_bindRemotes()

	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		for _, limiter in pairs(self._limiters) do
			limiter:Reset(player.UserId)
		end
	end))
end

function RemoteService:_bindRemotes()
	local self_ = self

	self._requestRemote.OnServerInvoke = function(player: Player, action: any, args: any)
		return self_:_handleRequest(player, action, args)
	end

	self._commandRemote.OnServerInvoke = function(player: Player, text: any)
		return self_:_handleCommand(player, text)
	end

	self._autocompleteRemote.OnServerInvoke = function(player: Player, text: any)
		return self_:_handleAutocomplete(player, text)
	end

	maid:Give(self._clientReportRemote.OnServerEvent:Connect(function(player: Player, kind: any, data: any)
		self_:_handleClientReport(player, kind, data)
	end))
end

function RemoteService:_reportAbuse(player: Player, kind: string, detail: string?)
	if framework == nil then
		return
	end
	local eventService = framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.SecurityAlert, {
			userId = player.UserId,
			kind = "RemoteAbuse",
			message = "Client hat das Limit für " .. kind .. " überschritten.",
			data = { remote = kind, detail = detail },
		})
	end
	local detectionManager = framework:TryGetService("DetectionManager")
	if detectionManager ~= nil and type(detectionManager.Report) == "function" then
		pcall(function()
			detectionManager:Report(player.UserId, "Remote", "Low", 0.3, {
				Remote = kind,
				Detail = detail or "Rate-Limit",
			})
		end)
	end
end

function RemoteService:_checkRate(kind: string, player: Player): boolean
	local limiter = self._limiters[kind]
	if limiter == nil then
		return true
	end
	if not limiter:Check(player.UserId) then
		self:_reportAbuse(player, kind, "Rate-Limit")
		return false
	end
	return true
end

function RemoteService:OnRequest(action: string, permission: string?, handler: (Player, any) -> any): boolean
	if type(action) ~= "string" or #action == 0 or #action > 64 or not string.match(action, "^[%w_]+$") then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Ungültiger Aktionsname für OnRequest abgelehnt.")
		end
		return false
	end
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnRequest benötigt eine Handler-Funktion.")
		end
		return false
	end
	if permission ~= nil and (type(permission) ~= "string" or #permission == 0) then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Ungültige Permission für OnRequest abgelehnt.")
		end
		return false
	end
	if self._requests[action] ~= nil and framework ~= nil then
		framework.Log:Warn("RemoteService", "Aktion " .. action .. " wird überschrieben.")
	end
	self._requests[action] = { permission = permission, handler = handler }
	return true
end

function RemoteService:OnCommand(handler: (Player, string) -> any)
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnCommand benötigt eine Handler-Funktion.")
		end
		return false
	end
	self._commandHandler = handler
	return true
end

function RemoteService:OnAutocomplete(handler: (Player, string) -> any)
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnAutocomplete benötigt eine Handler-Funktion.")
		end
		return false
	end
	self._autocompleteHandler = handler
	return true
end

function RemoteService:OnClientReport(handler: (Player, string, any) -> ())
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnClientReport benötigt eine Handler-Funktion.")
		end
		return false
	end
	self._clientReportHandler = handler
	return true
end

function RemoteService:_handleRequest(player: Player, action: any, args: any)
	if not self:_checkRate("Request", player) then
		return { ok = false, error = "Zu viele Anfragen. Bitte warte einen Moment." }
	end
	if type(action) ~= "string" or #action == 0 or #action > 64 then
		return { ok = false, error = "Ungültige Aktion." }
	end
	if args ~= nil then
		if type(args) ~= "table" then
			self:_reportAbuse(player, "Request", "Ungültiges Argumentformat")
			return { ok = false, error = "Ungültige Argumente." }
		end
		local ok, err = validateValue(args, 0, INPUT_LIMITS)
		if not ok then
			self:_reportAbuse(player, "Request", err)
			return { ok = false, error = err or "Ungültige Argumente." }
		end
	end

	local entry = self._requests[action]
	if entry == nil then
		return { ok = false, error = "Unbekannte Aktion." }
	end

	if entry.permission ~= nil then
		local permissionService = framework and framework:TryGetService("PermissionService")
		if permissionService == nil then
			return { ok = false, error = "Das Berechtigungssystem ist nicht verfügbar." }
		end
		local allowed = false
		local success, result = pcall(function()
			return permissionService:Has(player, entry.permission)
		end)
		if success then
			allowed = result == true
		end
		if not allowed then
			if framework ~= nil then
				framework.Log:Write("Security", "Warn", "RemoteService", "Permission verweigert: " .. action, {
					userId = player.UserId,
					permission = entry.permission,
				})
			end
			return { ok = false, error = "Keine Berechtigung." }
		end
	end

	local success, result = pcall(entry.handler, player, args)
	if not success then
		if framework ~= nil then
			framework.Log:Error("RemoteService", "Handler für " .. action .. " fehlgeschlagen: " .. tostring(result))
		end
		return { ok = false, error = "Anfrage fehlgeschlagen." }
	end

	-- Handler dürfen einen bereits geformten Fehler zurückgeben.
	if type(result) == "table" and result.ok == false and type(result.error) == "string" then
		return result
	end

	local encoded, encodeErr = pcall(function()
		return HttpService:JSONEncode({ data = result })
	end)
	if not encoded then
		if framework ~= nil then
			framework.Log:Error("RemoteService", "Antwort für " .. action .. " ist nicht serialisierbar: " .. tostring(encodeErr))
		end
		return { ok = false, error = "Antwort konnte nicht übertragen werden." }
	end

	return { ok = true, data = result }
end

function RemoteService:_handleCommand(player: Player, text: any)
	if not self:_checkRate("Command", player) then
		return { success = false, message = "Zu viele Befehle. Bitte warte einen Moment." }
	end
	if type(text) ~= "string" or #text == 0 or #text > INPUT_LIMITS.maxString then
		self:_reportAbuse(player, "Command", "Ungültiger Befehlstext")
		return { success = false, message = "Der Befehl ist ungültig oder zu lang." }
	end
	local handler = self._commandHandler
	if handler == nil then
		return { success = false, message = "Das Befehlssystem ist noch nicht bereit." }
	end

	local success, result = pcall(handler, player, text)
	if not success then
		if framework ~= nil then
			framework.Log:Error("RemoteService", "Command-Handler fehlgeschlagen: " .. tostring(result))
		end
		return { success = false, message = "Der Befehl konnte nicht ausgeführt werden." }
	end
	if type(result) ~= "table" or type(result.success) ~= "boolean" or type(result.message) ~= "string" then
		return { success = false, message = "Ungültige Antwort des Befehlssystems." }
	end
	return result
end

function RemoteService:_handleAutocomplete(player: Player, text: any)
	if not self:_checkRate("Autocomplete", player) then
		return { suggestions = {} }
	end
	if type(text) ~= "string" or #text > INPUT_LIMITS.maxString then
		return { suggestions = {} }
	end
	local handler = self._autocompleteHandler
	if handler == nil then
		return { suggestions = {} }
	end

	local success, result = pcall(handler, player, text)
	if not success then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Autocomplete-Handler fehlgeschlagen: " .. tostring(result))
		end
		return { suggestions = {} }
	end
	if type(result) ~= "table" or type(result.suggestions) ~= "table" then
		return { suggestions = {} }
	end

	local suggestions = {}
	for _, item in ipairs(result.suggestions) do
		if #suggestions >= 50 then
			break
		end
		if type(item) == "table" and type(item.text) == "string" and type(item.display) == "string" then
			if #item.text <= 200 and #item.display <= 200 then
				local description = nil
				if type(item.description) == "string" then
					description = string.sub(item.description, 1, 200)
				end
				table.insert(suggestions, { text = item.text, display = item.display, description = description })
			end
		end
	end
	return { suggestions = suggestions }
end

function RemoteService:_handleClientReport(player: Player, kind: any, data: any)
	if not self:_checkRate("ClientReport", player) then
		return
	end
	if type(kind) ~= "string" or #kind == 0 or #kind > 64 then
		self:_reportAbuse(player, "ClientReport", "Ungültiger Meldungstyp")
		return
	end
	if type(data) ~= "table" then
		self:_reportAbuse(player, "ClientReport", "Ungültige Meldedaten")
		return
	end
	local ok, err = validateValue(data, 0, INPUT_LIMITS)
	if not ok then
		self:_reportAbuse(player, "ClientReport", err)
		return
	end
	local handler = self._clientReportHandler
	if handler == nil then
		return
	end
	local success, handlerErr = pcall(handler, player, kind, data)
	if not success and framework ~= nil then
		framework.Log:Warn("RemoteService", "ClientReport-Handler fehlgeschlagen: " .. tostring(handlerErr))
	end
end

function RemoteService:_validatePushPayload(channel: string, payload: any): boolean
	if not ALLOWED_CHANNELS[channel] then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Unbekannter Push-Kanal abgelehnt: " .. tostring(channel))
		end
		return false
	end
	if type(payload) ~= "table" then
		return false
	end
	local ok, err = validateValue(payload, 0, PUSH_LIMITS)
	if not ok then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Push-Payload für " .. channel .. " abgelehnt: " .. tostring(err))
		end
		return false
	end
	local encoded, json = pcall(function()
		return HttpService:JSONEncode(payload)
	end)
	if not encoded or type(json) ~= "string" or #json > PUSH_LIMITS.maxBytes then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Push-Payload für " .. channel .. " ist zu groß.")
		end
		return false
	end
	return true
end

function RemoteService:Push(player: Player, channel: string, payload: any)
	if player == nil or not player:IsA("Player") then
		return
	end
	if player.Parent == nil then
		return
	end
	if type(channel) ~= "string" or not self:_validatePushPayload(channel, payload) then
		return
	end
	self._pushRemote:FireClient(player, channel, payload)
end

function RemoteService:PushToPermission(permission: string, channel: string, payload: any)
	if type(permission) ~= "string" or #permission == 0 then
		return
	end
	if type(channel) ~= "string" or not self:_validatePushPayload(channel, payload) then
		return
	end
	local permissionService = framework and framework:TryGetService("PermissionService")
	if permissionService == nil then
		return
	end
	for _, player in ipairs(Players:GetPlayers()) do
		local allowed = false
		local success, result = pcall(function()
			return permissionService:Has(player, permission)
		end)
		if success then
			allowed = result == true
		end
		if allowed then
			self._pushRemote:FireClient(player, channel, payload)
		end
	end
end

function RemoteService:PushAll(channel: string, payload: any)
	if type(channel) ~= "string" or not self:_validatePushPayload(channel, payload) then
		return
	end
	for _, player in ipairs(Players:GetPlayers()) do
		self._pushRemote:FireClient(player, channel, payload)
	end
end

function RemoteService:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	if self._requestRemote ~= nil then
		self._requestRemote.OnServerInvoke = nil
	end
	if self._commandRemote ~= nil then
		self._commandRemote.OnServerInvoke = nil
	end
	if self._autocompleteRemote ~= nil then
		self._autocompleteRemote.OnServerInvoke = nil
	end
	self._requests = {}
	self._commandHandler = nil
	self._autocompleteHandler = nil
	self._clientReportHandler = nil
end

return RemoteService
]=])
add("ServerScriptService/Headcraft/Moderation/BanService", "ModuleScript", 3081704107, [=[
--!nonstrict
-- BanService: persistente Bans über DataService und zusätzlich über die
-- Roblox-Ban-API. CheckBan wird von PlayerService beim Join verwendet.
-- Alle Aktionen erzeugen einen ModerationRecord, landen in der History und
-- feuern das ModerationAction-Event.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)

local BanService = {
	Name = "BanService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_Bans"
local MAX_ACTIVE_CACHE = 500
local MAX_REASON = 500
local MAX_API_REASON = 200
local MAX_DURATION = 315360000 -- 10 Jahre; gröbere Werte sind Eingabefehler.

local framework: any
local activeRing = Ring.new(MAX_ACTIVE_CACHE)
local activeByUser: { [number]: any } = {}

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("ban-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

-- Offline-Ziele dürfen zusätzlich als Name übergeben werden (Auflösung serverseitig).
local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeModeratorId(value: any): number?
	if value == 0 then
		return 0
	end
	return normalizeUserId(value)
end

local ALLOWED_SOURCE = {
	Command = true, AntiCheat = true, Backend = true, UI = true,
}

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function makeRecord(recordType: string, userId: number, moderatorId: number,
	reason: any, expiresAt: number?, source: any): any
	local text = type(reason) == "string" and reason or "Kein Grund angegeben."
	if text == "" then
		text = "Kein Grund angegeben."
	end
	return {
		Id = newId(),
		Type = recordType,
		UserId = userId,
		ModeratorId = moderatorId,
		Reason = Util.truncate(text, MAX_REASON),
		Timestamp = os.time(),
		ExpiresAt = expiresAt,
		Source = normalizeSource(source),
	}
end

local function copyRecord(record: any): any
	if type(record) ~= "table" then
		return nil
	end
	return Util.deepCopy(record)
end

local function isValidStoredRecord(record: any, userId: number): boolean
	return type(record) == "table"
		and (record.Type == "Ban" or record.Type == "TempBan")
		and type(record.UserId) == "number" and record.UserId == userId
		and type(record.Timestamp) == "number"
end

local function isExpired(record: any): boolean
	return type(record.ExpiresAt) == "number" and record.ExpiresAt <= os.time()
end

local function publish(record: any)
	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "BanService",
			string.format("%s gegen UserId %d: %s", tostring(record.Type), record.UserId, tostring(record.Reason)),
			{ userId = record.UserId, moderatorId = record.ModeratorId, source = record.Source })
	end
end

local function canTarget(moderatorId: number, userId: number, permission: string): (boolean, string?)
	if moderatorId == 0 then
		return true -- Systemaktion (Backend/AntiCheat) läuft ohne Spieler-Kontext.
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local okPermission, allowed = pcall(function()
		return permissionService:Has(moderatorId, permission)
	end)
	if not okPermission or allowed ~= true then
		return false, "Dir fehlt die Berechtigung " .. permission .. "."
	end
	local okTarget, canHit = pcall(function()
		return permissionService:CanTarget(moderatorId, userId)
	end)
	if not okTarget or canHit ~= true then
		return false, "Du darfst dieses Ziel nicht bearbeiten."
	end
	return true
end

local function addHistory(record: any)
	local history = getService("HistoryService")
	if history ~= nil and type(history.Add) == "function" then
		pcall(function()
			history:Add(record)
		end)
	end
end

local function notifyPlayer(userId: number, record: any)
	local player = Players:GetPlayerByUserId(userId)
	if player == nil or player.Parent == nil then
		return
	end
	if record.Type == "Unban" then
		return
	end
	local reason = Util.truncate(record.Reason, 200)
	local message = record.Type == "TempBan"
		and ("Du bist temporär gebannt.\nGrund: " .. reason)
		or ("Du bist von diesem Server gebannt.\nGrund: " .. reason)
	pcall(function()
		player:Kick(message)
	end)
end

local function callRobloxBan(userId: number, duration: number?, reason: string): (boolean, string?)
	if type(Players.BanAsync) ~= "function" then
		return true, "Die Roblox-Ban-API ist auf dieser Experience nicht verfügbar."
	end
	local params = {
		UserIds = { userId },
		ApplyToUniverse = true,
		Duration = (type(duration) == "number" and duration > 0) and math.floor(duration) or -1, -- -1 = permanent (Roblox Ban API)
		DisplayReason = Util.truncate(reason, MAX_API_REASON),
		PrivateReason = Util.truncate(reason, MAX_API_REASON),
		ExcludeAltAccounts = false,
	}
	local ok, err = pcall(function()
		return Players:BanAsync(params)
	end)
	if not ok then
		return false, tostring(err)
	end
	return true, nil
end

local function callRobloxUnban(userId: number): (boolean, string?)
	if type(Players.UnbanAsync) ~= "function" then
		return true, "Die Roblox-Ban-API ist auf dieser Experience nicht verfügbar."
	end
	local ok, err = pcall(function()
		return Players:UnbanAsync({ UserIds = { userId }, ApplyToUniverse = true })
	end)
	if not ok then
		return false, tostring(err)
	end
	return true, nil
end

function BanService:Init(currentFramework: any)
	framework = currentFramework
	activeRing = Ring.new(MAX_ACTIVE_CACHE)
	activeByUser = {}
end

function BanService:Start()
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("BanService", "Ban-Speicher bereit", { store = STORE, cache = MAX_ACTIVE_CACHE })
	end
end

-- Gibt den aktiven Ban zurück. Abgelaufene TempBans gelten als nicht aktiv.
function BanService:CheckBan(userId: number): any?
	local id = normalizeUserId(userId)
	if id == nil then
		return nil
	end

	local cached = activeByUser[id]
	if cached ~= nil then
		if isExpired(cached) then
			activeByUser[id] = nil
			return nil
		end
		return copyRecord(cached)
	end

	local dataService = getService("DataService")
	if dataService == nil then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("BanService", "DataService fehlt – Bancheck übersprungen", { userId = id })
		end
		return nil
	end

	local ok, okFetched, stored = pcall(function()
		return dataService:Get(STORE, tostring(id))
	end)
	-- DataService:Get liefert (erfolgreich, wert)
	ok = ok and okFetched == true
	if not ok then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("BanService", "Bancheck fehlgeschlagen", { userId = id, error = tostring(stored) })
		end
		return nil
	end
	if not isValidStoredRecord(stored, id) or isExpired(stored) then
		return nil
	end

	activeByUser[id] = stored
	activeRing:Push(stored)
	return copyRecord(stored)
end

-- Alle in dieser Session bekannten, noch aktiven Bans (neueste zuerst).
function BanService:GetActiveBans(): { any }
	local result = {}
	local seen = {}
	for _, record in ipairs(activeRing:ToArray(true)) do
		local id = type(record.UserId) == "number" and record.UserId or nil
		if id ~= nil and not seen[id] and isValidStoredRecord(record, id) and not isExpired(record) then
			seen[id] = true
			local copy = copyRecord(record)
			if copy ~= nil then
				table.insert(result, copy)
			end
		end
		if #result >= MAX_ACTIVE_CACHE then
			break
		end
	end
	return result
end

-- Bekannte Ban-Einträge eines Users aus dem Session-Cache (neueste zuerst).
function BanService:GetBans(userId: number): { any }
	local id = normalizeUserId(userId)
	if id == nil then
		return {}
	end
	local record = activeByUser[id]
	if record == nil or isExpired(record) then
		return {}
	end
	local copy = copyRecord(record)
	return copy ~= nil and { copy } or {}
end

function BanService:Ban(moderatorId: any, userId: any, reason: any,
	durationSeconds: number?, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end

	local duration: number? = nil
	if durationSeconds ~= nil then
		if type(durationSeconds) ~= "number" or durationSeconds ~= durationSeconds
			or durationSeconds <= 0 or durationSeconds > MAX_DURATION then
			return false, "Ungültige Ban-Dauer."
		end
		duration = math.floor(durationSeconds)
	end

	if modId == targetId then
		return false, "Du kannst dich nicht selbst bannen."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.PlayerBan)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local now = os.time()
	local expiresAt = duration ~= nil and now + duration or nil
	local record = makeRecord(duration ~= nil and "TempBan" or "Ban", targetId, modId, reason, expiresAt, source)

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end
	local saved = false
	pcall(function()
		saved = dataService:Set(STORE, tostring(targetId), record)
	end)
	if saved ~= true then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Error("BanService", "Ban konnte nicht gespeichert werden", { userId = targetId })
		end
		return false, "Der Ban konnte nicht gespeichert werden."
	end

	activeByUser[targetId] = record
	activeRing:Push(record)

	local apiOk, apiError = callRobloxBan(targetId, duration, record.Reason)
	if not apiOk and framework ~= nil and framework.Log ~= nil then
		framework.Log:Warn("BanService", "Roblox-Ban-API abgelehnt – lokaler Ban bleibt aktiv", {
			userId = targetId, error = apiError,
		})
	end

	addHistory(record)
	publish(record)
	notifyPlayer(targetId, record)

	local label = duration ~= nil and ("Temporär gebannt (" .. Util.formatDuration(duration) .. ")") or "Permanent gebannt"
	return true, label .. ": UserId " .. tostring(targetId) .. "."
end

function BanService:Unban(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.PlayerBan)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end
	-- Nicht gebannt: trotzdem bei Roblox aufheben (Ban kann im Creator Hub gesetzt worden sein),
	-- aber ehrlich melden, dass Headcraft keinen aktiven Ban kannte.
	if self:CheckBan(targetId) == nil then
		local apiOk = callRobloxUnban(targetId)
		return false, "Spieler " .. tostring(targetId) .. " ist nicht gebannt"
			.. (apiOk and " (ein eventueller Roblox-Ban wurde trotzdem aufgehoben)." or ".")
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end
	local removed = false
	pcall(function()
		removed = dataService:Remove(STORE, tostring(targetId))
	end)
	if removed ~= true then
		return false, "Der Ban konnte nicht entfernt werden."
	end

	activeByUser[targetId] = nil

	local apiOk, apiError = callRobloxUnban(targetId)
	if not apiOk and framework ~= nil and framework.Log ~= nil then
		framework.Log:Warn("BanService", "Roblox-Unban-API abgelehnt", { userId = targetId, error = apiError })
	end

	local record = makeRecord("Unban", targetId, modId, reason, nil, source)
	addHistory(record)
	publish(record)
	return true, "Ban für UserId " .. tostring(targetId) .. " aufgehoben."
end

function BanService:Destroy()
	activeRing:Clear()
	table.clear(activeByUser)
	framework = nil
end

return BanService
]=])
add("ServerScriptService/Headcraft/Moderation/HistoryService", "ModuleScript", 175408684, [=[
--!nonstrict
-- HistoryService: zentraler, begrenzter Verlauf aller Moderationsaktionen.
-- Registriert zusätzlich die Request-Aktionen GetPlayerProfile und
-- GetModeration für die Admin-Oberfläche. Client-Argumente werden hier
-- erneut geprüft, auch wenn RemoteService schon validiert und Rechte prüft.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)

local HistoryService = {
	Name = "HistoryService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_History"
local KEY_RECENT = "Recent"
local CAPACITY = 1000
local DISK_CAPACITY = 500
local DEFAULT_LIMIT = 100
local MAX_LIMIT = 500
local MAX_REASON = 500

local framework: any
local ring = Ring.new(CAPACITY)

local ALLOWED_TYPES = {
	Ban = true, TempBan = true, Unban = true,
	Warn = true, Kick = true, Mute = true, Unmute = true,
}
local ALLOWED_SOURCE = { Command = true, AntiCheat = true, Backend = true, UI = true }
local ALLOWED_KINDS = { Bans = true, Warnings = true, Mutes = true, History = true }

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("history-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function sanitizeRecord(record: any): any?
	if type(record) ~= "table" or not ALLOWED_TYPES[record.Type] then
		return nil
	end
	local userId = normalizeUserId(record.UserId)
	local moderatorId = record.ModeratorId
	if userId == nil then
		return nil
	end
	if type(moderatorId) ~= "number" or moderatorId < 0 or moderatorId % 1 ~= 0 then
		moderatorId = 0
	end
	local timestamp = type(record.Timestamp) == "number" and record.Timestamp or os.time()
	local expiresAt = type(record.ExpiresAt) == "number" and record.ExpiresAt or nil
	local reason = type(record.Reason) == "string" and record.Reason or "Kein Grund angegeben."
	return {
		Id = type(record.Id) == "string" and record.Id or newId(),
		Type = record.Type,
		UserId = userId,
		ModeratorId = moderatorId,
		Reason = Util.truncate(reason, MAX_REASON),
		Timestamp = timestamp,
		ExpiresAt = expiresAt,
		Source = normalizeSource(record.Source),
	}
end

local function clampLimit(limit: any): number
	if type(limit) ~= "number" or limit ~= limit then
		return DEFAULT_LIMIT
	end
	return math.clamp(math.floor(limit), 1, MAX_LIMIT)
end

function HistoryService:Init(currentFramework: any)
	framework = currentFramework
	ring = Ring.new(CAPACITY)
end

function HistoryService:Start()
	local dataService = getService("DataService")
	if dataService ~= nil then
		local ok, okFetched, stored = pcall(function()
			return dataService:Get(STORE, KEY_RECENT)
		end)
		-- DataService:Get liefert (erfolgreich, wert)
		ok = ok and okFetched == true
		if ok and type(stored) == "table" then
			local starting = math.max(0, #stored - CAPACITY + 1)
			for index = starting, #stored do
				local record = sanitizeRecord(stored[index])
				if record ~= nil then
					ring:Push(record)
				end
			end
		end
	end

	local remote = getService("RemoteService")
	if remote == nil then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("HistoryService", "RemoteService fehlt – Moderations-Requests sind deaktiviert.")
		end
		return
	end

	remote:OnRequest("GetPlayerProfile", Constants.Permissions.AdminPanel, function(player: Player, args: any)
		return self:_getPlayerProfile(player, args)
	end)
	remote:OnRequest("GetModeration", Constants.Permissions.ModerationViewHistory, function(player: Player, args: any)
		return self:_getModeration(player, args)
	end)

	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("HistoryService", "Moderations-Requests registriert", { store = STORE, capacity = CAPACITY })
	end
end

function HistoryService:Add(record: any): boolean
	local clean = sanitizeRecord(record)
	if clean == nil then
		return false
	end
	ring:Push(clean)

	local dataService = getService("DataService")
	if dataService ~= nil then
		pcall(function()
			dataService:Update(STORE, KEY_RECENT, function(old: any)
				local list = type(old) == "table" and old or {}
				local result = {}
				for _, entry in ipairs(list) do
					local existing = sanitizeRecord(entry)
					if existing ~= nil then
						table.insert(result, existing)
					end
				end
				table.insert(result, clean)
				while #result > DISK_CAPACITY do
					table.remove(result, 1)
				end
				return result
			end)
		end)
	end
	return true
end

function HistoryService:Get(userId: any, limit: any): { any }
	local id = normalizeUserId(userId)
	if id == nil then
		return {}
	end
	local max = clampLimit(limit)
	local result = {}
	for _, entry in ipairs(ring:ToArray(true)) do
		if entry.UserId == id then
			table.insert(result, Util.deepCopy(entry))
			if #result >= max then
				break
			end
		end
	end
	return result
end

function HistoryService:GetRecent(limit: any): { any }
	local max = clampLimit(limit)
	local result = {}
	for _, entry in ipairs(ring:ToArray(true)) do
		table.insert(result, Util.deepCopy(entry))
		if #result >= max then
			break
		end
	end
	return result
end

function HistoryService:Clear(moderatorId: any): boolean
	local modId = normalizeUserId(moderatorId)
	if moderatorId ~= 0 and modId == nil then
		return false
	end
	if modId ~= nil and modId > 0 then
		local permissionService = getService("PermissionService")
		if permissionService == nil then
			return false
		end
		local ok, allowed = pcall(function()
			return permissionService:Has(modId, Constants.Permissions.LogsManage)
		end)
		if not ok or allowed ~= true then
			return false
		end
	end

	ring:Clear()
	local dataService = getService("DataService")
	if dataService ~= nil then
		pcall(function()
			dataService:Remove(STORE, KEY_RECENT)
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "HistoryService", "Moderationsverlauf wurde geleert.", {
			moderatorId = modId or 0,
		})
	end
	return true
end

local function errorResult(message: string): any
	return { ok = false, error = message }
end

function HistoryService:_getPlayerProfile(_player: Player, args: any): any
	if type(args) ~= "table" then
		return errorResult("Ungültige Argumente.")
	end
	local userId = resolveUserId(args.userId)
	if userId == nil then
		return errorResult("Ungültige UserId.")
	end

	local session = nil
	local playerService = getService("PlayerService")
	if playerService ~= nil and type(playerService.GetSession) == "function" then
		local ok, value = pcall(function()
			return playerService:GetSession(userId)
		end)
		if ok and type(value) == "table" then
			session = value
		end
	end
	if session == nil then
		local player = Players:GetPlayerByUserId(userId)
		local name = player ~= nil and player.Name or nil
		if name == nil then
			local okName, value = pcall(function()
				return Players:GetNameFromUserIdAsync(userId)
			end)
			if okName and type(value) == "string" then
				name = value
			end
		end
		session = {
			userId = userId,
			name = name or ("UserId " .. tostring(userId)),
			displayName = player ~= nil and player.DisplayName or name or "Unbekannt",
			joinedAt = nil,
			accountAge = player ~= nil and player.AccountAge or nil,
			ping = nil,
			frozen = false,
			muted = false,
		}
	end

	local muteService = getService("MuteService")
	if muteService ~= nil and type(muteService.IsMuted) == "function" then
		local okMuted, value = pcall(function()
			return muteService:IsMuted(userId)
		end)
		if okMuted then
			session.muted = value == true
		end
	end

	local rank = "Player"
	local permissionService = getService("PermissionService")
	if permissionService ~= nil then
		local okRank, value = pcall(function()
			return permissionService:GetRank(userId)
		end)
		if okRank and type(value) == "table" and type(value.Name) == "string" then
			rank = value.Name
		end
	end
	session.rank = rank

	local warnings = {}
	local warnService = getService("WarnService")
	if warnService ~= nil and type(warnService.GetWarnings) == "function" then
		local okWarnings, value = pcall(function()
			return warnService:GetWarnings(userId)
		end)
		if okWarnings and type(value) == "table" then
			warnings = value
		end
	end

	local bans = {}
	local banService = getService("BanService")
	if banService ~= nil and type(banService.CheckBan) == "function" then
		local okBan, value = pcall(function()
			return banService:CheckBan(userId)
		end)
		if okBan and type(value) == "table" then
			table.insert(bans, value)
		end
	end

	local detections = {}
	local detectionManager = getService("DetectionManager")
	if detectionManager ~= nil and type(detectionManager.GetRecent) == "function" then
		local okDetections, value = pcall(function()
			return detectionManager:GetRecent(50, userId)
		end)
		if okDetections and type(value) == "table" then
			for _, detection in ipairs(value) do
				if type(detection) == "table" and detection.UserId == userId then
					table.insert(detections, detection)
					if #detections >= 50 then
						break
					end
				end
			end
		end
	end

	local riskScore = 0
	local riskManager = getService("RiskManager")
	if riskManager ~= nil and type(riskManager.Get) == "function" then
		local okRisk, value = pcall(function()
			return riskManager:Get(userId)
		end)
		if okRisk and type(value) == "number" then
			riskScore = value
		end
	end

	return {
		session = session,
		rank = rank,
		warnings = warnings,
		bans = bans,
		history = self:Get(userId, 50),
		detections = detections,
		riskScore = riskScore,
		muted = session.muted == true,
	}
end

function HistoryService:_getModeration(_player: Player, args: any): any
	if type(args) ~= "table" or type(args.kind) ~= "string" or not ALLOWED_KINDS[args.kind] then
		return errorResult("Unbekannte Moderationskategorie.")
	end
	local kind = args.kind
	local source = {}

	if kind == "Bans" then
		local banService = getService("BanService")
		if banService ~= nil and type(banService.GetActiveBans) == "function" then
			local ok, value = pcall(function()
				return banService:GetActiveBans()
			end)
			if ok and type(value) == "table" then
				source = value
			end
		end
	elseif kind == "Warnings" then
		local warnService = getService("WarnService")
		if warnService ~= nil and type(warnService.GetAllWarnings) == "function" then
			local ok, value = pcall(function()
				return warnService:GetAllWarnings()
			end)
			if ok and type(value) == "table" then
				source = value
			end
		end
	elseif kind == "Mutes" then
		local muteService = getService("MuteService")
		if muteService ~= nil and type(muteService.GetMutes) == "function" then
			local ok, value = pcall(function()
				return muteService:GetMutes()
			end)
			if ok and type(value) == "table" then
				source = value
			end
		end
	else
		source = self:GetRecent(200)
	end

	local records = {}
	for _, entry in ipairs(source) do
		if type(entry) == "table" then
			table.insert(records, Util.deepCopy(entry))
			if #records >= MAX_LIMIT then
				break
			end
		end
	end
	table.sort(records, function(left, right)
		return (tonumber(left.Timestamp) or 0) > (tonumber(right.Timestamp) or 0)
	end)
	return { kind = kind, records = records }
end

function HistoryService:Destroy()
	ring:Clear()
	framework = nil
end

return HistoryService
]=])
add("ServerScriptService/Headcraft/Moderation/KickService", "ModuleScript", 3602739397, [=[
--!nonstrict
-- KickService: Kickt einen online Spieler mit serverseitiger Rechte- und
-- Zielprüfung. Der ModerationRecord wird vor dem Kick erzeugt, damit die
-- History den Grund auch bei sofortigem Verlassen des Spielers enthält.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local KickService = {
	Name = "KickService",
	Dependencies = { "EventService" },
}

local MAX_REASON = 500
local MAX_KICK_MESSAGE = 200

local framework: any

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("kick-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeModeratorId(value: any): number?
	if value == 0 then
		return 0
	end
	return normalizeUserId(value)
end

local ALLOWED_SOURCE = { Command = true, AntiCheat = true, Backend = true, UI = true }

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function canTarget(moderatorId: number, userId: number): (boolean, string?)
	if moderatorId == 0 then
		return true
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local okPermission, allowed = pcall(function()
		return permissionService:Has(moderatorId, Constants.Permissions.PlayerKick)
	end)
	if not okPermission or allowed ~= true then
		return false, "Dir fehlt die Berechtigung " .. Constants.Permissions.PlayerKick .. "."
	end
	local okTarget, canHit = pcall(function()
		return permissionService:CanTarget(moderatorId, userId)
	end)
	if not okTarget or canHit ~= true then
		return false, "Du darfst dieses Ziel nicht bearbeiten."
	end
	return true
end

local function addHistory(record: any)
	local history = getService("HistoryService")
	if history ~= nil and type(history.Add) == "function" then
		pcall(function()
			history:Add(record)
		end)
	end
end

function KickService:Init(currentFramework: any)
	framework = currentFramework
end

function KickService:Start()
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("KickService", "Kick-Service bereit")
	end
end

function KickService:Kick(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end

	local allowed, denyReason = canTarget(modId, targetId)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local player = Players:GetPlayerByUserId(targetId)
	if player == nil or player.Parent == nil then
		return false, "Der Spieler ist nicht mehr auf dem Server."
	end

	local text = type(reason) == "string" and reason or "Kein Grund angegeben."
	if text == "" then
		text = "Kein Grund angegeben."
	end
	local record = {
		Id = newId(),
		Type = "Kick",
		UserId = targetId,
		ModeratorId = modId,
		Reason = Util.truncate(text, MAX_REASON),
		Timestamp = os.time(),
		ExpiresAt = nil,
		Source = normalizeSource(source),
	}

	addHistory(record)

	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "KickService",
			string.format("Kick gegen %s (UserId %d): %s", player.Name, targetId, record.Reason),
			{ userId = targetId, moderatorId = modId, source = record.Source })
	end

	local prefix = modId == 0 and "Du wurdest vom System gekickt." or "Du wurdest von einem Administrator gekickt."
	pcall(function()
		player:Kick(Util.truncate(prefix .. "\nGrund: " .. record.Reason, MAX_KICK_MESSAGE))
	end)
	return true, "Spieler " .. player.Name .. " wurde gekickt."
end

function KickService:Destroy()
	framework = nil
end

return KickService
]=])
add("ServerScriptService/Headcraft/Moderation/MuteService", "ModuleScript", 482225618, [=[
--!nonstrict
-- MuteService: Stummschaltung über TextChatService.ShouldDeliverCallback.
-- Der Callback wird auf allen bestehenden und später erstellten TextChannels
-- installiert. Bei Legacy-Chat bleibt nur ein serverseitiger Beobachtungs-
-- Pfad (Legacy-ChatService stellt keinen Zustell-Hook bereit).
-- Aktive Mutes werden im DataStore gespeichert, damit sie einen Serverwechsel
-- überstehen.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Maid = require(Shared.Utilities.Maid)
local Util = require(Shared.Utilities.Util)

local MuteService = {
	Name = "MuteService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_Settings"
local KEY_MUTES = "Mutes"
local MAX_MUTES = 200
local MAX_REASON = 500
local MAX_DURATION = 315360000 -- 10 Jahre.
local LEGACY_NOTICE_COOLDOWN = 5

local framework: any
local maid: any
local muted: { [number]: number } = {} -- UserId → Ablaufzeit (math.huge = permanent)
local installedChannels: { [any]: boolean } = {}
local previousCallbacks: { [any]: any } = {}
local chatConnections: { [number]: any } = {}
local lastLegacyNotice: { [number]: number } = {}

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("mute-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeModeratorId(value: any): number?
	if value == 0 then
		return 0
	end
	return normalizeUserId(value)
end

local ALLOWED_SOURCE = { Command = true, AntiCheat = true, Backend = true, UI = true }

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function makeRecord(recordType: string, userId: number, moderatorId: number,
	reason: any, expiresAt: number?, source: any): any
	local text = type(reason) == "string" and reason or "Kein Grund angegeben."
	if text == "" then
		text = "Kein Grund angegeben."
	end
	return {
		Id = newId(),
		Type = recordType,
		UserId = userId,
		ModeratorId = moderatorId,
		Reason = Util.truncate(text, MAX_REASON),
		Timestamp = os.time(),
		ExpiresAt = expiresAt,
		Source = normalizeSource(source),
	}
end

local function isValidRecord(record: any, userId: number): boolean
	return type(record) == "table"
		and (record.Type == "Mute" or record.Type == "Unmute")
		and type(record.UserId) == "number" and record.UserId == userId
		and type(record.Timestamp) == "number"
end

local function isActive(record: any): boolean
	if type(record) ~= "table" or record.Type ~= "Mute" then
		return false
	end
	return type(record.ExpiresAt) ~= "number" or record.ExpiresAt > os.time()
end

local function currentPrefix(): string
	local config = framework ~= nil and framework.Config or nil
	local admin = type(config) == "table" and config.Admin or nil
	local prefix = type(admin) == "table" and admin.Prefix or nil
	if type(prefix) ~= "string" or prefix == "" then
		return ";"
	end
	return prefix
end

local function hasAdminPanel(userId: number): boolean
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false
	end
	local ok, allowed = pcall(function()
		return permissionService:Has(userId, Constants.Permissions.AdminPanel)
	end)
	return ok and allowed == true
end

local function canTarget(moderatorId: number, userId: number): (boolean, string?)
	if moderatorId == 0 then
		return true
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local okPermission, allowed = pcall(function()
		return permissionService:Has(moderatorId, Constants.Permissions.ModerationMute)
	end)
	if not okPermission or allowed ~= true then
		return false, "Dir fehlt die Berechtigung " .. Constants.Permissions.ModerationMute .. "."
	end
	local okTarget, canHit = pcall(function()
		return permissionService:CanTarget(moderatorId, userId)
	end)
	if not okTarget or canHit ~= true then
		return false, "Du darfst dieses Ziel nicht bearbeiten."
	end
	return true
end

local function publish(record: any)
	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "MuteService",
			string.format("%s gegen UserId %d: %s", tostring(record.Type), record.UserId, tostring(record.Reason)),
			{ userId = record.UserId, moderatorId = record.ModeratorId, source = record.Source })
	end
end

local function addHistory(record: any)
	local history = getService("HistoryService")
	if history ~= nil and type(history.Add) == "function" then
		pcall(function()
			history:Add(record)
		end)
	end
end

local function notifyTarget(userId: number, title: string, message: string)
	local player = Players:GetPlayerByUserId(userId)
	local remote = getService("RemoteService")
	if player ~= nil and player.Parent ~= nil and remote ~= nil then
		pcall(function()
			remote:Push(player, Constants.Channels.Toast, {
				kind = "warning", title = title, message = Util.truncate(message, 300),
			})
		end)
	end
end

-- Teilt dem betroffenen Spieler den Mute-Zustand mit, damit sein Client die Chat-Oberfläche
-- ab- bzw. wieder einschaltet. Rein kosmetisch: Die Zustellung blockiert der Server unabhängig davon
-- über ShouldDeliverCallback, ein manipulierter Client kann also trotzdem nicht chatten.
local function pushMuteState(userId: number)
	local player = Players:GetPlayerByUserId(userId)
	local remote = getService("RemoteService")
	if player == nil or player.Parent == nil or remote == nil then
		return
	end
	local expires = muted[userId]
	local active = expires ~= nil and expires > os.time()
	pcall(function()
		remote:Push(player, Constants.Channels.Mute, {
			muted = active,
			-- Restlaufzeit statt Zeitstempel: Client-Uhren sind nicht verlässlich. -1 = dauerhaft.
			remainingSeconds = active and (expires == math.huge and -1 or math.max(0, expires - os.time())) or 0,
		})
	end)
end

-- Plant das automatische Aufheben eines zeitlich begrenzten Mutes. Greift nur, wenn der Mute in der
-- Zwischenzeit nicht verlängert, ersetzt oder aufgehoben wurde (Vergleich der Ablaufzeit).
local function scheduleExpiry(userId: number, expiresAt: number)
	if expiresAt == math.huge then
		return
	end
	task.delay(math.max(0, expiresAt - os.time()) + 0.5, function()
		if muted[userId] == expiresAt then
			muted[userId] = nil
			pushMuteState(userId)
			notifyTarget(userId, "Stummschaltung abgelaufen", "Du kannst wieder am Chat teilnehmen.")
		end
	end)
end

local function field(message: any, name: string): any
	if message == nil then
		return nil
	end
	local ok, value = pcall(function()
		if name == "UserId" then
			-- TextChatMessage trägt den Absender in TextSource (TextSource.UserId), nicht direkt.
			local source = message.TextSource
			return source and source.UserId or nil
		elseif name == "Text" then
			return message.Text
		end
		return nil
	end)
	if ok then
		return value
	end
	return nil
end

function MuteService:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	muted = {}
	installedChannels = {}
	previousCallbacks = {}
	chatConnections = {}
	lastLegacyNotice = {}
end

function MuteService:Start()
	local dataService = getService("DataService")
	if dataService ~= nil then
		local ok, okFetched, stored = pcall(function()
			return dataService:Get(STORE, KEY_MUTES)
		end)
		-- DataService:Get liefert (erfolgreich, wert)
		ok = ok and okFetched == true
		if ok and type(stored) == "table" then
			for _, record in ipairs(stored) do
				if type(record) == "table" and type(record.UserId) == "number" and isActive(record) then
					muted[record.UserId] = type(record.ExpiresAt) == "number" and record.ExpiresAt or math.huge
					scheduleExpiry(record.UserId, muted[record.UserId])
				end
			end
		end
	end

	-- Gemutete Spieler bekommen beim Betreten (und bereits anwesende sofort) den Zustand gepusht.
	-- Kurze Verzögerung, damit der Client seinen Push-Empfänger verbunden hat.
	maid:Give(Players.PlayerAdded:Connect(function(player: Player)
		if self:IsMuted(player.UserId) then
			task.delay(3, pushMuteState, player.UserId)
		end
	end))
	for _, player in ipairs(Players:GetPlayers()) do
		if self:IsMuted(player.UserId) then
			task.delay(3, pushMuteState, player.UserId)
		end
	end

	-- TextChannels legt TextChatService beim Serverstart selbst an – kurz darauf warten, sonst würde
	-- fälschlich der Legacy-Modus gewählt. Bei LegacyChatService existiert der Ordner nie.
	local success, channels = pcall(function()
		if TextChatService.ChatVersion == Enum.ChatVersion.LegacyChatService then
			return nil
		end
		return TextChatService:WaitForChild("TextChannels", 10)
	end)
	if success and typeof(channels) == "Instance" then
		maid:Give(channels.ChildAdded:Connect(function(child: Instance)
			self:_installChannel(child)
		end))
		maid:Give(channels.ChildRemoved:Connect(function(child: Instance)
			installedChannels[child] = nil
			previousCallbacks[child] = nil
		end))
		for _, child in ipairs(channels:GetChildren()) do
			self:_installChannel(child)
		end
	end

	local legacy = not success or typeof(channels) ~= "Instance"
	if not legacy then
		local okVersion, version = pcall(function()
			return TextChatService.ChatVersion
		end)
		if okVersion and Enum.ChatVersion ~= nil and version == Enum.ChatVersion.LegacyChatService then
			legacy = true
		end
	end
	if legacy then
		self:_startLegacyFallback()
	end

	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("MuteService", "Chat-Filter installiert", { legacyFallback = legacy })
	end
end

function MuteService:_installChannel(channel: Instance)
	if typeof(channel) ~= "Instance" or not channel:IsA("TextChannel") then
		return
	end
	if installedChannels[channel] then
		return
	end

	local previous = nil
	local okRead, value = pcall(function()
		return channel.ShouldDeliverCallback
	end)
	if okRead and type(value) == "function" then
		previous = value
	end

	local selfRef = self
	local callback = function(textChatMessage: any, targetTextChannel: any): boolean
		if previous ~= nil then
			local okPrevious, previousResult = pcall(previous, textChatMessage, targetTextChannel)
			if okPrevious and previousResult == false then
				return false
			end
		end
		return selfRef:_shouldDeliver(textChatMessage)
	end

	local okSet, err = pcall(function()
		channel.ShouldDeliverCallback = callback
	end)
	if not okSet then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("MuteService", "ShouldDeliverCallback konnte nicht gesetzt werden", {
				channel = channel.Name, error = tostring(err),
			})
		end
		return
	end

	installedChannels[channel] = true
	previousCallbacks[channel] = previous or false
end

function MuteService:_shouldDeliver(textChatMessage: any): boolean
	local userId = field(textChatMessage, "UserId")
	if type(userId) ~= "number" or userId <= 0 then
		return true
	end
	if self:IsMuted(userId) then
		return false
	end

	local text = field(textChatMessage, "Text")
	if type(text) ~= "string" then
		return true
	end
	local trimmed = string.gsub(text, "^%s+", "")
	local prefix = currentPrefix()
	local isCommand = string.sub(text, 1, #prefix) == prefix
		or string.sub(trimmed, 1, #prefix) == prefix
	if isCommand and hasAdminPanel(userId) then
		return false
	end
	return true
end

function MuteService:_startLegacyFallback()
	maid:Give(Players.PlayerAdded:Connect(function(player: Player)
		self:_watchPlayer(player)
	end))
	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		local connection = chatConnections[player.UserId]
		if connection ~= nil then
			connection:Disconnect()
			chatConnections[player.UserId] = nil
		end
		lastLegacyNotice[player.UserId] = nil
	end))
	for _, player in ipairs(Players:GetPlayers()) do
		self:_watchPlayer(player)
	end
end

function MuteService:_watchPlayer(player: Player)
	if chatConnections[player.UserId] ~= nil then
		return
	end
	chatConnections[player.UserId] = player.Chatted:Connect(function(message: string)
		self:_observeLegacyChat(player.UserId, message)
	end)
end

function MuteService:_observeLegacyChat(userId: number, message: string)
	if type(message) ~= "string" then
		return
	end
	local hidden = self:IsMuted(userId)
	if not hidden then
		local trimmed = string.gsub(message, "^%s+", "")
		local prefix = currentPrefix()
		if (string.sub(message, 1, #prefix) == prefix or string.sub(trimmed, 1, #prefix) == prefix)
			and hasAdminPanel(userId) then
			hidden = true
		end
	end
	if not hidden then
		return
	end
	local now = os.clock()
	if (lastLegacyNotice[userId] or 0) + LEGACY_NOTICE_COOLDOWN > now then
		return
	end
	lastLegacyNotice[userId] = now

	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Warn", "MuteService",
			"Legacy-Chat: Nachricht eines stummen/admins MIT Admin.Panel konnte nicht serverseitig unterdrückt werden.",
			{ userId = userId, message = Util.truncate(message, 120) })
	end
	local remote = getService("RemoteService")
	if remote ~= nil then
		pcall(function()
			remote:PushToPermission(Constants.Permissions.AdminPanel, Constants.Channels.Toast, {
				kind = "warning",
				title = "Legacy-Chat",
				message = "UserId " .. tostring(userId) .. " hat eine Nachricht gesendet, die nicht zur Steuerung zugestellt werden konnte.",
			})
		end)
	end
end

function MuteService:IsMuted(userId: number): boolean
	local id = normalizeUserId(userId)
	if id == nil then
		return false
	end
	local expires = muted[id]
	if expires == nil then
		return false
	end
	if expires <= os.time() then
		muted[id] = nil
		return false
	end
	return true
end

function MuteService:GetMutes(): { any }
	local dataService = getService("DataService")
	if dataService == nil then
		return {}
	end
	local ok, okFetched, stored = pcall(function()
		return dataService:Get(STORE, KEY_MUTES)
	end)
	-- DataService:Get liefert (erfolgreich, wert)
	ok = ok and okFetched == true
	if not ok or type(stored) ~= "table" then
		return {}
	end
	local result = {}
	for _, record in ipairs(stored) do
		if isValidRecord(record, record.UserId) and isActive(record) then
			table.insert(result, Util.deepCopy(record))
		end
		if #result >= MAX_MUTES then
			break
		end
	end
	return result
end

function MuteService:Mute(moderatorId: any, userId: any, durationSeconds: any,
	reason: any, source: any): (boolean, string)
	-- Ohne Dauerangabe gilt der erste Text als Grund („mute <Ziel> <Grund>“).
	if type(durationSeconds) == "string" and reason == nil then
		reason = durationSeconds
		durationSeconds = nil
	end
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end

	local duration: number? = nil
	if durationSeconds ~= nil then
		if type(durationSeconds) ~= "number" or durationSeconds ~= durationSeconds
			or durationSeconds <= 0 or durationSeconds > MAX_DURATION then
			return false, "Ungültige Mute-Dauer."
		end
		duration = math.floor(durationSeconds)
	end

	local allowed, denyReason = canTarget(modId, targetId)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end

	local now = os.time()
	local expiresAt = duration ~= nil and now + duration or nil
	local record = makeRecord("Mute", targetId, modId, reason, expiresAt, source)
	local ok, err = pcall(function()
		local updated, updateError = dataService:Update(STORE, KEY_MUTES, function(old: any)
			local list = type(old) == "table" and old or {}
			local clean = {}
			for _, entry in ipairs(list) do
				if isValidRecord(entry, entry.UserId) and entry.UserId ~= targetId and isActive(entry) then
					table.insert(clean, Util.deepCopy(entry))
				end
			end
			table.insert(clean, record)
			while #clean > MAX_MUTES do
				table.remove(clean, 1)
			end
			return clean
		end)
		if not updated then
			error(updateError, 0)
		end
	end)
	if not ok then
		return false, "Mute konnte nicht gespeichert werden: " .. tostring(err)
	end

	muted[targetId] = expiresAt or math.huge
	scheduleExpiry(targetId, muted[targetId])
	addHistory(record)
	publish(record)
	pushMuteState(targetId)
	local label = duration ~= nil and (" für " .. Util.formatDuration(duration)) or " dauerhaft"
	notifyTarget(targetId, "Stummschaltung", "Du wurdest" .. label .. " stummgeschaltet. Grund: " .. record.Reason)
	return true, "Spieler " .. tostring(targetId) .. label .. " stummgeschaltet."
end

function MuteService:Unmute(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end
	if not self:IsMuted(targetId) then
		return false, "Spieler " .. tostring(targetId) .. " ist nicht stummgeschaltet."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end
	local ok, err = pcall(function()
		local updated, updateError = dataService:Update(STORE, KEY_MUTES, function(old: any)
			local list = type(old) == "table" and old or {}
			local clean = {}
			for _, entry in ipairs(list) do
				if isValidRecord(entry, entry.UserId) and entry.UserId ~= targetId and isActive(entry) then
					table.insert(clean, Util.deepCopy(entry))
				end
			end
			return clean
		end)
		if not updated then
			error(updateError, 0)
		end
	end)
	if not ok then
		return false, "Unmute konnte nicht gespeichert werden: " .. tostring(err)
	end

	muted[targetId] = nil
	local record = makeRecord("Unmute", targetId, modId, reason, nil, source)
	addHistory(record)
	publish(record)
	pushMuteState(targetId)
	notifyTarget(targetId, "Stummschaltung aufgehoben", "Du kannst wieder am Chat teilnehmen.")
	return true, "Stummschaltung für UserId " .. tostring(targetId) .. " aufgehoben."
end

function MuteService:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	for channel, previous in pairs(previousCallbacks) do
		pcall(function()
			if previous == false then
				channel.ShouldDeliverCallback = nil
			else
				channel.ShouldDeliverCallback = previous
			end
		end)
	end
	table.clear(installedChannels)
	table.clear(previousCallbacks)
	table.clear(chatConnections)
	table.clear(lastLegacyNotice)
	table.clear(muted)
	framework = nil
end

return MuteService
]=])
add("ServerScriptService/Headcraft/Moderation/WarnService", "ModuleScript", 2694308662, [=[
--!nonstrict
-- WarnService: Verwarnungen pro UserId im DataStore, mit History-Eintrag
-- und ModerationAction-Event. Offline-Ziele (UserId oder Name) sind erlaubt.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local WarnService = {
	Name = "WarnService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_Warnings"
local MAX_WARNINGS_PER_USER = 200
local MAX_KNOWN_USERS = 1000
local MAX_REASON = 500

local framework: any
local knownUsers: { [number]: boolean } = {}

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("warn-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeModeratorId(value: any): number?
	if value == 0 then
		return 0
	end
	return normalizeUserId(value)
end

local ALLOWED_SOURCE = { Command = true, AntiCheat = true, Backend = true, UI = true }

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function makeRecord(recordType: string, userId: number, moderatorId: number,
	reason: any, source: any): any
	local text = type(reason) == "string" and reason or "Kein Grund angegeben."
	if text == "" then
		text = "Kein Grund angegeben."
	end
	return {
		Id = newId(),
		Type = recordType,
		UserId = userId,
		ModeratorId = moderatorId,
		Reason = Util.truncate(text, MAX_REASON),
		Timestamp = os.time(),
		ExpiresAt = nil,
		Source = normalizeSource(source),
	}
end

local function isValidRecord(record: any, userId: number): boolean
	return type(record) == "table"
		and record.Type == "Warn"
		and type(record.UserId) == "number" and record.UserId == userId
		and type(record.Timestamp) == "number"
		and type(record.Reason) == "string"
end

local function publish(record: any)
	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "WarnService",
			string.format("Verwarnung gegen UserId %d: %s", record.UserId, record.Reason),
			{ userId = record.UserId, moderatorId = record.ModeratorId, source = record.Source })
	end
end

local function canTarget(moderatorId: number, userId: number, permission: string): (boolean, string?)
	if moderatorId == 0 then
		return true
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local okPermission, allowed = pcall(function()
		return permissionService:Has(moderatorId, permission)
	end)
	if not okPermission or allowed ~= true then
		return false, "Dir fehlt die Berechtigung " .. permission .. "."
	end
	local okTarget, canHit = pcall(function()
		return permissionService:CanTarget(moderatorId, userId)
	end)
	if not okTarget or canHit ~= true then
		return false, "Du darfst dieses Ziel nicht bearbeiten."
	end
	return true
end

local function addHistory(record: any)
	local history = getService("HistoryService")
	if history ~= nil and type(history.Add) == "function" then
		pcall(function()
			history:Add(record)
		end)
	end
end

local function rememberUser(userId: number)
	if knownUsers[userId] then
		return
	end
	local count = 0
	for _ in pairs(knownUsers) do
		count += 1
	end
	if count >= MAX_KNOWN_USERS then
		return
	end
	knownUsers[userId] = true
end

local function notifyPlayer(userId: number, reason: string)
	local player = Players:GetPlayerByUserId(userId)
	local remote = getService("RemoteService")
	if player ~= nil and player.Parent ~= nil and remote ~= nil then
		pcall(function()
			remote:Push(player, Constants.Channels.Toast, {
				kind = "warning",
				title = "Verwarnung",
				message = Util.truncate(reason, 300),
			})
		end)
	end
end

function WarnService:Init(currentFramework: any)
	framework = currentFramework
	knownUsers = {}
end

function WarnService:Start()
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("WarnService", "Warnungsspeicher bereit", { store = STORE })
	end
end

function WarnService:Warn(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.ModerationWarn)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end

	local record = makeRecord("Warn", targetId, modId, reason, source)
	local ok, err = pcall(function()
		return dataService:Update(STORE, tostring(targetId), function(old: any)
			local list = type(old) == "table" and old or {}
			local clean = {}
			for _, entry in ipairs(list) do
				if isValidRecord(entry, targetId) then
					table.insert(clean, Util.deepCopy(entry))
				end
			end
			table.insert(clean, record)
			while #clean > MAX_WARNINGS_PER_USER do
				table.remove(clean, 1)
			end
			return clean
		end)
	end)
	if not ok then
		return false, "Verwarnung konnte nicht gespeichert werden: " .. tostring(err)
	end

	rememberUser(targetId)
	addHistory(record)
	publish(record)
	notifyPlayer(targetId, record.Reason)
	return true, "Verwarnung gespeichert für UserId " .. tostring(targetId) .. "."
end

function WarnService:GetWarnings(userId: any): { any }
	local targetId = normalizeUserId(userId)
	if targetId == nil then
		return {}
	end
	local dataService = getService("DataService")
	if dataService == nil then
		return {}
	end
	local ok, okFetched, stored = pcall(function()
		return dataService:Get(STORE, tostring(targetId))
	end)
	-- DataService:Get liefert (erfolgreich, wert)
	ok = ok and okFetched == true
	if not ok or type(stored) ~= "table" then
		return {}
	end
	local result = {}
	for _, entry in ipairs(stored) do
		if isValidRecord(entry, targetId) then
			table.insert(result, Util.deepCopy(entry))
		end
		if #result >= MAX_WARNINGS_PER_USER then
			break
		end
	end
	return result
end

-- Verwarnte UserIds dieser Session (für GetModeration "Warnings").
function WarnService:GetWarnedUsers(): { number }
	local result = {}
	for userId in pairs(knownUsers) do
		table.insert(result, userId)
	end
	table.sort(result)
	return result
end

-- Aggregierte Warnungen aller in dieser Session bekannten Nutzer.
function WarnService:GetAllWarnings(): { any }
	local result = {}
	for _, userId in ipairs(self:GetWarnedUsers()) do
		for _, record in ipairs(self:GetWarnings(userId)) do
			table.insert(result, record)
			if #result >= 500 then
				return result
			end
		end
	end
	table.sort(result, function(left, right)
		return (tonumber(left.Timestamp) or 0) > (tonumber(right.Timestamp) or 0)
	end)
	return result
end

function WarnService:ClearWarnings(moderatorId: any, userId: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.ModerationWarn)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end
	local removed = false
	pcall(function()
		removed = dataService:Remove(STORE, tostring(targetId))
	end)
	if removed ~= true then
		return false, "Die Verwarnungen konnten nicht gelöscht werden."
	end
	knownUsers[targetId] = nil

	local record = makeRecord("Warn", targetId, modId, "Verwarnungen wurden zurückgesetzt.", source)
	addHistory(record)
	publish(record)
	return true, "Verwarnungen für UserId " .. tostring(targetId) .. " gelöscht."
end

function WarnService:Destroy()
	table.clear(knownUsers)
	framework = nil
end

return WarnService
]=])
add("StarterPlayer/StarterPlayerScripts/HeadcraftClient", "LocalScript", 4267600822, [=[
--!nonstrict
-- Einstiegspunkt des Clients. Baut nie GUI in StarterGui auf, sondern erst zur
-- Laufzeit in PlayerGui — und auch die Admin-Oberfläche nur für berechtigte Spieler.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)
local SharedConfig = require(ReplicatedStorage.Headcraft.Shared.Configuration)
local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)
local CommandClient = require(ReplicatedStorage.Headcraft.Client.CommandClient)
local Notifications = require(ReplicatedStorage.Headcraft.Client.Notifications)
local AdminUI = require(ReplicatedStorage.Headcraft.Client.AdminUI)
local ChatControl = require(ReplicatedStorage.Headcraft.Client.ChatControl)
local Console = require(ReplicatedStorage.Headcraft.Client.Console)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local maid = Maid.new()

local function permissionSet(value: any): { [string]: boolean }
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

local function hasPanelPermission(value: any): boolean
	local set = permissionSet(value)
	return set["Admin.Panel"] == true or set["*"] == true
end

local function start()
	-- Interface.Enabled steuert nur die Admin-Oberfläche; Mute, Freeze und Benachrichtigungen laufen immer.
	local interfaceEnabled = not (SharedConfig.Interface and SharedConfig.Interface.Enabled == false)

	local remotes = CommandClient.WaitForRemotes(4, 3)
	if not remotes then
		warn("[Headcraft] Remotes nicht erreichbar — Client bleibt im Benachrichtigungsmodus.")
		return
	end
	local client = CommandClient.new(remotes)
	if not client then
		warn("[Headcraft] Ein Remote fehlt — Client bleibt im Benachrichtigungsmodus.")
		return
	end
	maid:Give(client)

	local notifications = Notifications.new(client, playerGui)
	maid:Give(notifications)

	-- Mute: Chat-Fenster und Eingabezeile aus, solange der Server den Spieler als gemutet meldet.
	local chatControl = ChatControl.new()
	maid:Give(chatControl)
	maid:Give(client:OnPush(Constants.Channels.Mute, function(payload)
		if type(payload) ~= "table" or type(payload.muted) ~= "boolean" then
			return
		end
		chatControl:SetMuted(payload.muted)
	end))

	local bootstrap = {
		isAdmin = false,
		permissions = {},
		rank = "Player",
		prefix = SharedConfig.Admin and SharedConfig.Admin.Prefix or ";",
		version = Constants.Version,
	}
	-- Der Server registriert seine Request-Aktionen erst in Service:Start(); ein früh startender Client
	-- kann daher kurz eine Ablehnung erhalten. Mehrere Versuche mit wachsender Pause.
	local ok, data = false, nil
	for attempt = 1, 6 do
		ok, data = client:Request("GetBootstrap", nil, 6)
		if ok then
			break
		end
		task.wait(math.min(0.5 * attempt, 2))
	end
	if ok and type(data) == "table" then
		bootstrap.isAdmin = data.isAdmin == true
		bootstrap.permissions = type(data.permissions) == "table" and data.permissions or {}
		bootstrap.rank = type(data.rank) == "string" and data.rank or bootstrap.rank
		bootstrap.prefix = type(data.prefix) == "string" and data.prefix or bootstrap.prefix
		bootstrap.version = type(data.version) == "string" and data.version or bootstrap.version
	else
		notifications:Toast("warning", "Headcraft", "Serverdaten nicht verfügbar — nur Benachrichtigungen sind aktiv.")
	end

	-- Konsole (F3): für jeden mit mindestens einer Permission. Welche Commands er sieht und ausführen
	-- darf, entscheidet der Server (Autocomplete und Ausführung filtern serverseitig).
	local console: any = nil
	local function ensureConsole(permissions: any)
		local hasAny = next(permissionSet(permissions)) ~= nil
		if hasAny and not console then
			console = Console.new(client, {
				prefix = bootstrap.prefix,
				toggleKey = SharedConfig.Interface and SharedConfig.Interface.ConsoleKey or "F3",
			})
			maid:Give(function()
				if console then
					console:Destroy()
					console = nil
				end
			end)
		elseif not hasAny and console then
			console:Destroy()
			console = nil
		end
	end

	local admin: any = nil
	local function ensureAdmin(permissions: any, rank: string?)
		ensureConsole(permissions)
		if not interfaceEnabled then
			return
		end
		if hasPanelPermission(permissions) then
			if not admin then
				admin = AdminUI.new(client, {
					isAdmin = true,
					permissions = permissions,
					rank = rank or bootstrap.rank,
					prefix = bootstrap.prefix,
					version = bootstrap.version,
				})
				admin:SetNotify(function(kind, title, message)
					notifications:Toast(kind, title, message)
				end)
				-- Geschlossen starten, damit das Panel nicht bei jedem Join über dem Spiel liegt.
				admin:SetVisible(false)
				local panelKey = SharedConfig.Interface and SharedConfig.Interface.ToggleKey or "F2"
				local consoleKey = SharedConfig.Interface and SharedConfig.Interface.ConsoleKey or "F3"
				notifications:Toast("info", "Headcraft", string.format("Admin-Panel: %s · Konsole: %s", panelKey, consoleKey))
				maid:Give(function()
					if admin then
						admin:Destroy()
					end
				end)
			else
				admin:RefreshPermissions(permissions, rank)
			end
		elseif admin then
			admin:RefreshPermissions(permissions, rank)
		end
	end

	-- Immer aufrufen: ensureAdmin baut Konsole/Panel nur bei passenden Permissions (z. B. TrialModerator
	-- hat Commands, aber kein Admin.Panel → nur Konsole).
	ensureAdmin(bootstrap.permissions, bootstrap.rank)

	maid:Give(client:OnPush(Constants.Channels.PermissionsChanged, function(payload)
		if type(payload) ~= "table" then
			return
		end
		ensureAdmin(payload.permissions, payload.rank)
	end))

	-- Zuschauermodus: CameraSubject folgt dem Ziel, nil stellt den eigenen Charakter wieder her.
	maid:Give(client:OnPush(Constants.Channels.Spectate, function(payload)
		local targetUserId = type(payload) == "table" and payload.targetUserId or nil
		if type(targetUserId) ~= "number" then
			targetUserId = nil
		end
		local ownHumanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		local subject: Humanoid? = ownHumanoid
		if targetUserId then
			local target = Players:GetPlayerByUserId(math.floor(targetUserId))
			local character = target and target.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				subject = humanoid
			end
		end
		local camera = workspace.CurrentCamera
		if camera then
			camera.CameraSubject = subject
		end
	end))

	-- ClientReport liefert nur kleines, unverbindliches Indizmaterial an den Server.
	maid:Give(client:OnPush(Constants.Channels.Detection, function(payload)
		if type(payload) ~= "table" or payload.UserId ~= player.UserId then
			return
		end
		local category = type(payload.Category) == "string" and string.sub(payload.Category, 1, 60) or "Unbekannt"
		local severity = type(payload.Severity) == "string" and string.sub(payload.Severity, 1, 20) or "Unbekannt"
		client:Report("DetectionSeen", { category = category, severity = severity })
	end))

	maid:Give(player.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			maid:Clean()
		end
	end))
end

task.spawn(function()
	local ok, err = pcall(start)
	if not ok then
		warn("[Headcraft] Clientstart fehlgeschlagen:", tostring(err))
	end
end)

script.Destroying:Connect(function()
	maid:Clean()
end)
]=])

-- ===================================================================================== Installation
local HttpService = game:GetService("HttpService")
local report = { "Headcraft Installer " .. VERSION }
local function note(fmt, ...) table.insert(report, string.format(fmt, ...)) end

local function fnv1a(s)
	local h = 0x811C9DC5
	for i = 1, #s do
		h = bit32.bxor(h, string.byte(s, i))
		-- h * 0x01000193 mod 2^32 = h * 0x193 + (h << 24); h * 0x193 < 2^41 bleibt als double exakt
		h = (h * 0x193 + bit32.lshift(h, 24)) % 4294967296
	end
	return h
end

local function cmpVersion(a, b)
	local function parts(v) local t = {} for n in string.gmatch(v or "0.0.0", "%d+") do table.insert(t, tonumber(n)) end return t end
	local pa, pb = parts(a), parts(b)
	for i = 1, 3 do
		local x, y = pa[i] or 0, pb[i] or 0
		if x ~= y then return x < y and -1 or 1 end
	end
	return 0
end

-- 1) Roblox-Umgebung prüfen
local RunService = game:GetService("RunService")
if RunService:IsRunning() then error("Headcraft Installer: Bitte im Edit-Modus ausführen, nicht während eines Playtests.") end
note("Place: %s (PlaceId %d)", game.Name, game.PlaceId)

-- 2) Integrität der übertragenen Dateien
local files = staging:GetChildren()
if #files ~= FILE_COUNT then
	error(string.format("Headcraft Installer: %d von %d Dateien übertragen – Installation abgebrochen.", #files, FILE_COUNT))
end
for _, v in ipairs(files) do
	if fnv1a(v.Value) ~= v:GetAttribute("Hash") then
		error("Headcraft Installer: Prüfsumme falsch für " .. v.Name .. " – Installation abgebrochen.")
	end
end
note("Integrität: %d Dateien geprüft (FNV-1a)", #files)

-- 3) Vorhandene Installation erkennen
local ROOTS = { "ServerScriptService", "ReplicatedStorage", "StarterPlayer" }
local function rootOf(service)
	if service == "StarterPlayer" then
		return game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts"), "HeadcraftClient"
	end
	return game:GetService(service), "Headcraft"
end
local installedVersion
do
	local sss = game:GetService("ServerScriptService"):FindFirstChild("Headcraft")
	installedVersion = sss and sss:GetAttribute("HeadcraftVersion")
end
local force = _G.HEADCRAFT_INSTALL_FORCE == true
if installedVersion then
	local c = cmpVersion(installedVersion, VERSION)
	if c == 0 and not force then
		note("Version %s ist bereits installiert – keine Änderungen (setze _G.HEADCRAFT_INSTALL_FORCE = true zum Reparieren).", VERSION)
		staging:Destroy()
		print(table.concat(report, "\n"))
		return report
	elseif c > 0 and not force then
		error(string.format("Headcraft Installer: Installierte Version %s ist neuer als %s. Abbruch (Downgrade nur mit _G.HEADCRAFT_INSTALL_FORCE).", installedVersion, VERSION))
	end
	note("Update: %s → %s", installedVersion, VERSION)
else
	note("Neuinstallation")
end

-- 4) Neuen Baum außerhalb des DataModels bauen
local built = {}       -- service -> top-level Instance
local byPath = {}
local function ensure(path, className)
	if byPath[path] then
		local inst = byPath[path]
		if className and inst.ClassName ~= className then
			-- Ordner wird zu ModuleScript (init.luau): ersetzen, Kinder übernehmen
			local repl = Instance.new(className)
			repl.Name = inst.Name
			for _, ch in ipairs(inst:GetChildren()) do ch.Parent = repl end
			repl.Parent = inst.Parent
			inst:Destroy()
			byPath[path] = repl
			local service = string.match(path, "^[^/]+")
			if built[service] == inst then built[service] = repl end
			return repl
		end
		return inst
	end
	local segments = string.split(path, "/")
	local service = segments[1]
	local inst = Instance.new(className or "Folder")
	inst.Name = segments[#segments]
	if #segments == 2 then
		built[service] = inst
	else
		inst.Parent = ensure(table.concat(segments, "/", 1, #segments - 1), nil)
	end
	byPath[path] = inst
	return inst
end
-- Ordner/Module sortiert nach Tiefe anlegen, damit init.luau-Module vor ihren Kindern existieren
table.sort(files, function(a, b)
	local da, db = select(2, string.gsub(a.Name, "/", "")), select(2, string.gsub(b.Name, "/", ""))
	if da ~= db then return da < db end
	return a.Name < b.Name
end)
for _, v in ipairs(files) do
	local path = v.Name
	if string.sub(path, 1, #"StarterPlayer/") == "StarterPlayer/" then
		-- StarterPlayer/StarterPlayerScripts/X → Top-Level X in StarterPlayerScripts
		if built["StarterPlayer"] then error("Headcraft Installer: Nur ein Client-Skript in StarterPlayerScripts erlaubt: " .. path) end
		local inst = Instance.new(v:GetAttribute("ClassName"))
		inst.Name = string.match(path, "[^/]+$")
		inst.Source = v.Value
		built["StarterPlayer"] = inst
		byPath[path] = inst
	else
		local inst = ensure(path, v:GetAttribute("ClassName"))
		inst.Source = v.Value
	end
end
built["ServerScriptService"]:SetAttribute("HeadcraftVersion", VERSION)
built["ServerScriptService"]:SetAttribute("HeadcraftInstalledAt", os.time())
-- Remotes-Ordner wird zur Laufzeit von RemoteService erstellt; der Installer legt ihn vorab an,
-- damit Clients sofort WaitForChild nutzen können.
do
	local remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	for _, spec in ipairs({ { "Command", "RemoteFunction" }, { "Request", "RemoteFunction" }, { "Autocomplete", "RemoteFunction" },
		{ "Push", "RemoteEvent" }, { "ClientReport", "RemoteEvent" } }) do
		local r = Instance.new(spec[2]); r.Name = spec[1]; r.Parent = remotes
	end
	remotes.Parent = built["ReplicatedStorage"]
end

-- 5) Kundendateien (Konfiguration) aus vorhandener Installation übernehmen
local function findOld(path)
	local segments = string.split(path, "/")
	local svc = game:GetService(segments[1])
	local cur = svc
	for i = 2, #segments do
		cur = cur and cur:FindFirstChild(segments[i])
	end
	return cur
end
local preserved = 0
if installedVersion then
	for _, path in ipairs(PRESERVE) do
		local old, new = findOld(path), byPath[path]
		if old and new and old:IsA("LuaSourceContainer") then
			new.Source = old.Source
			preserved += 1
		end
	end
end
note("Konfiguration übernommen: %d Datei(en)", preserved)

-- 6) Backup + Austausch mit Rollback
local backupRoot = ServerStorage:FindFirstChild("HeadcraftBackups") or Instance.new("Folder")
backupRoot.Name = "HeadcraftBackups"
backupRoot.Parent = ServerStorage
local backup = Instance.new("Folder")
backup.Name = string.format("%s_%s", installedVersion or "none", os.date("!%Y%m%d_%H%M%S"))
local moved = {}
local ok, err = pcall(function()
	for _, service in ipairs(ROOTS) do
		local parent, name = rootOf(service)
		local old = parent:FindFirstChild(name)
		if old then
			local holder = Instance.new("Folder"); holder.Name = service; holder.Parent = backup
			old.Parent = holder
			table.insert(moved, { inst = old, parent = parent })
		end
	end
	if #moved > 0 then backup.Parent = backupRoot end
	for _, service in ipairs(ROOTS) do
		local parent = rootOf(service)
		built[service].Parent = parent
	end
end)
if not ok then
	for _, service in ipairs(ROOTS) do if built[service] then built[service]:Destroy() end end
	for _, m in ipairs(moved) do m.inst.Parent = m.parent end
	backup:Destroy()
	error("Headcraft Installer: Fehler beim Einsetzen, Rollback ausgeführt: " .. tostring(err))
end
if #moved > 0 then note("Backup: ServerStorage.HeadcraftBackups.%s", backup.Name) end
-- alte Backups begrenzen (max. 3)
local backups = backupRoot:GetChildren()
table.sort(backups, function(a, b) return a.Name > b.Name end)
for i = 4, #backups do backups[i]:Destroy() end

-- 7) Prüfen + Bericht
local missing = 0
for path in pairs(byPath) do
	if not findOld(path) then missing += 1; note("FEHLT: %s", path) end
end
note("Installierte Instanzen: %d, fehlend: %d", #files, missing)
note("HttpService.HttpEnabled = %s%s", tostring(HttpService.HttpEnabled),
	HttpService.HttpEnabled and "" or "  → Game Settings › Security › Allow HTTP Requests aktivieren, sonst läuft Headcraft offline.")
note("API-Key: im Creator Hub unter Secrets als 'headcraft_api_key' hinterlegen (nie in ein Skript schreiben).")
note("Anti-Cheat startet im Monitor-Modus, automatische Sanktionen sind aus.")
note("Fertig. Starte einen Playtest und öffne das Admin-Panel mit F2.")
staging:Destroy()
_G.HEADCRAFT_INSTALL_FORCE = nil
print(table.concat(report, "\n"))
return report
