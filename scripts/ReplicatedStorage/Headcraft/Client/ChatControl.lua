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
