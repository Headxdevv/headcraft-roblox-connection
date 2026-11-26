--!strict
-- Kryptographie für das Headcraft-Backend (nur Server, liegt in ServerScriptService):
--   • SHA-256 und HMAC-SHA256 in reinem Luau (Roblox bietet kein natives HMAC)
--   • canonicalJson(): exakt das Kanonisierungsschema des Backends (@hc/shared → canonicalizeJson):
--       - Objekte: Keys alphabetisch sortiert, keine Leerzeichen
--       - Arrays: Elemente in Reihenfolge
--       - Primitive wie JSON.stringify
--     Der Request-Body wird als genau dieser Text gesendet. Der Server parst ihn, kanonisiert erneut und
--     erhält denselben Text – deshalb ist die Signatur auch hinter dem JSON-umschreibenden Proxy stabil.
-- Kein Service (keine Init-Funktion): Der ModuleLoader überspringt dieses Modul.

local Crypto = {}

local MOD = 4294967296 -- 2^32

local K = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local band, bor, bxor, bnot, rrotate, rshift = bit32.band, bit32.bor, bit32.bxor, bit32.bnot, bit32.rrotate, bit32.rshift

-- Liefert den SHA-256-Digest als 32-Byte-Binärstring.
local function sha256Raw(message: string): string
	local length = #message
	local padding = 64 - ((length + 9) % 64)
	if padding == 64 then
		padding = 0
	end
	local bitLength = length * 8
	local padded = message .. "\128" .. string.rep("\0", padding)
		.. string.pack(">I4I4", math.floor(bitLength / MOD), bitLength % MOD)

	local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
	local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
	local w = table.create(64, 0)

	for chunk = 1, #padded, 64 do
		for i = 1, 16 do
			w[i] = string.unpack(">I4", padded, chunk + (i - 1) * 4)
		end
		for i = 17, 64 do
			local v15, v2 = w[i - 15], w[i - 2]
			local s0 = bxor(rrotate(v15, 7), rrotate(v15, 18), rshift(v15, 3))
			local s1 = bxor(rrotate(v2, 17), rrotate(v2, 19), rshift(v2, 10))
			w[i] = (w[i - 16] + s0 + w[i - 7] + s1) % MOD
		end

		local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
		for i = 1, 64 do
			local S1 = bxor(rrotate(e, 6), rrotate(e, 11), rrotate(e, 25))
			local ch = bxor(band(e, f), band(bnot(e), g))
			local temp1 = (h + S1 + ch + K[i] + w[i]) % MOD
			local S0 = bxor(rrotate(a, 2), rrotate(a, 13), rrotate(a, 22))
			local maj = bxor(band(a, b), band(a, c), band(b, c))
			local temp2 = (S0 + maj) % MOD
			h, g, f, e = g, f, e, (d + temp1) % MOD
			d, c, b, a = c, b, a, (temp1 + temp2) % MOD
		end

		h0, h1, h2, h3 = (h0 + a) % MOD, (h1 + b) % MOD, (h2 + c) % MOD, (h3 + d) % MOD
		h4, h5, h6, h7 = (h4 + e) % MOD, (h5 + f) % MOD, (h6 + g) % MOD, (h7 + h) % MOD
	end

	return string.pack(">I4I4I4I4I4I4I4I4", h0, h1, h2, h3, h4, h5, h6, h7)
end

local function toHex(raw: string): string
	return (string.gsub(raw, ".", function(char)
		return string.format("%02x", string.byte(char))
	end))
end

function Crypto.sha256Hex(message: string): string
	return toHex(sha256Raw(message))
end

function Crypto.hmacSha256Hex(key: string, message: string): string
	if #key > 64 then
		key = sha256Raw(key)
	end
	key ..= string.rep("\0", 64 - #key)
	local inner = string.gsub(key, ".", function(char)
		return string.char(bxor(string.byte(char), 0x36))
	end)
	local outer = string.gsub(key, ".", function(char)
		return string.char(bxor(string.byte(char), 0x5c))
	end)
	return toHex(sha256Raw(outer .. sha256Raw(inner .. message)))
end

-- ---------------------------------------------------------------------------------- kanonisches JSON

local ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

-- Wie JSON.stringify: nur ", \ und Steuerzeichen < 0x20 werden escaped, Unicode bleibt roh (UTF-8).
local function encodeString(value: string): string
	if utf8.len(value) == nil then
		-- Ungültiges UTF-8 würde der Server beim Parsen ersetzen → Signatur passt nicht mehr. Nur ASCII behalten.
		value = string.gsub(value, "[\128-\255]", "?")
	end
	return '"' .. string.gsub(value, '[%c"\\]', function(char)
		local escaped = ESCAPES[char]
		if escaped then
			return escaped
		end
		local byte = string.byte(char)
		if byte < 0x20 then
			return string.format("\\u%04x", byte)
		end
		return char -- 0x7F (DEL) lässt JSON.stringify unverändert
	end) .. '"'
end

-- Zahlen so ausgeben, wie JSON.stringify denselben Wert ausgeben würde (der Server parst unseren Text
-- und kanonisiert ihn erneut – beide Texte müssen identisch sein).
local function encodeNumber(value: number): string
	if value ~= value or value == math.huge or value == -math.huge then
		return "null" -- JSON.stringify(NaN/Infinity) = null
	end
	if value == math.floor(value) and math.abs(value) < 1e15 then
		return string.format("%d", value)
	end
	if math.abs(value) >= 1e15 then
		return string.format("%d", math.floor(value))
	end
	-- Nachkommazahlen auf 6 Stellen runden, Nullen am Ende entfernen (0.9 → "0.9", nie Exponentschreibweise)
	local text = string.format("%.6f", value)
	text = string.gsub(text, "0+$", "")
	text = string.gsub(text, "%.$", "")
	if text == "-0" then
		text = "0"
	end
	return text
end

local function isArray(value: { [any]: any }): boolean
	local count = 0
	for key in value do
		if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
			return false
		end
		count += 1
	end
	return count == #value
end

local function encode(value: any, depth: number): string
	if depth > 32 then
		error("canonicalJson: zu tief verschachtelt")
	end
	local kind = type(value)
	if kind == "nil" then
		return "null"
	elseif kind == "boolean" then
		return value and "true" or "false"
	elseif kind == "number" then
		return encodeNumber(value)
	elseif kind == "string" then
		return encodeString(value)
	elseif kind == "table" then
		-- Leere Tabellen werden (wie HttpService:JSONEncode) als [] ausgegeben.
		if next(value) == nil or isArray(value) then
			local parts = table.create(#value)
			for index = 1, #value do
				parts[index] = encode(value[index], depth + 1)
			end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local keys = {}
		for key in value do
			table.insert(keys, tostring(key))
		end
		table.sort(keys)
		local parts = table.create(#keys)
		for index, key in ipairs(keys) do
			local item = value[key]
			if item == nil then
				item = value[tonumber(key)]
			end
			parts[index] = encodeString(key) .. ":" .. encode(item, depth + 1)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	error("canonicalJson: nicht unterstützter Typ " .. kind)
end

-- Body-Text für Requests und Signatur. nil bzw. leere Tabelle → "" (wie das Backend für leere Bodies).
function Crypto.canonicalJson(value: any): string
	if value == nil or (type(value) == "table" and next(value) == nil) or value == "" then
		return ""
	end
	return encode(value, 0)
end

-- X-Signature = hex(HMAC-SHA256(signingSecret, "${timestamp}.${nonce}.${METHOD}.${cleanPath}.${sha256(body)}"))
function Crypto.signRequest(signingSecret: string, timestamp: string, nonce: string, method: string, cleanPath: string, body: string): string
	local payload = table.concat({ timestamp, nonce, string.upper(method), cleanPath, Crypto.sha256Hex(body) }, ".")
	return Crypto.hmacSha256Hex(signingSecret, payload)
end

return Crypto
