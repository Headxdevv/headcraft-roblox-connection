-- UI-Prüfsonde (Client während eines Playtests): sammelt sichtbare Texte der aktuell geöffneten
-- Admin-Seite und markiert Fehlertexte (Fehlerfarbe, "Ungültig", "Fehler", rohe Tabellen-Ausgaben).
task.wait(1.5)
local gui = game:GetService("Players").LocalPlayer.PlayerGui:FindFirstChild("HeadcraftAdminUI")
if not gui then
	return "FEHLER: HeadcraftAdminUI fehlt"
end
local page = gui:FindFirstChild("Page", true)
local ERROR_COLOR = Color3.fromRGB(248, 81, 73)
local function isErrorColor(c: Color3): boolean
	return math.abs(c.R - ERROR_COLOR.R) < 0.03 and math.abs(c.G - ERROR_COLOR.G) < 0.03 and math.abs(c.B - ERROR_COLOR.B) < 0.03
end
local function visible(g: Instance?): boolean
	while g and g ~= gui do
		if g:IsA("GuiObject") and not g.Visible then
			return false
		end
		g = g.Parent
	end
	return true
end
local errors, texts = {}, {}
for _, d in ipairs(page:GetDescendants()) do
	if (d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox")) and d.Text ~= "" and visible(d) then
		local t = d.Text
		if isErrorColor(d.TextColor3) or string.find(t, "Ungültig") or string.find(t, "Fehler")
			or string.find(t, "table: 0x") or string.find(t, "nil") then
			table.insert(errors, t)
		end
		if #texts < 16 then
			table.insert(texts, t)
		end
	end
end
local footer = gui:FindFirstChild("Footer", true):FindFirstChildWhichIsA("TextLabel", true).Text
return "FEHLER: " .. (#errors > 0 and table.concat(errors, " | ") or "keine")
	.. "\nFußzeile: " .. footer .. "\nTexte: " .. table.concat(texts, " · ")
