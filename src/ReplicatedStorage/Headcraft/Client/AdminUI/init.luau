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
