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

return "Teil 1/9 übertragen"
