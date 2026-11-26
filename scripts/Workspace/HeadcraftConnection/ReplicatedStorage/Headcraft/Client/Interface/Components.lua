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
