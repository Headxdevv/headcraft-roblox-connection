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
