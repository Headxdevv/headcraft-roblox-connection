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
