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
							Description = (type(item.Premium) == "string"
								and (item.PremiumUnlocked == true and "[Premium] " or "[Premium, gesperrt] ") or "")
								.. tostring(item.Description or item.description or "-"),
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
