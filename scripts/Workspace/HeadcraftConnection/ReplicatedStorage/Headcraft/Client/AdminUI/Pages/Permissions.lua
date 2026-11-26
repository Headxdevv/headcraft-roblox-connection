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
