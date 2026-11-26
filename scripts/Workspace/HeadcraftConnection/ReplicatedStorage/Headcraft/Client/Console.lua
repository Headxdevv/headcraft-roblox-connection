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
