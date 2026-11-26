-- Gegenstück zu tests/crypto_reference.py (Edit-DataModel). Ausgabe muss zeilengleich sein.
local Crypto = require(game:GetService("ServerScriptService").Headcraft.Backend.Crypto)
local body = {
	serverId = "srv-1", userId = "42", category = "speedhack", confidence = 0.9,
	metadata = { b = 1, a = { 1, 2, 'äö\n"x"' }, speed = 87.25 },
}
local secret = "hcs_" .. string.rep("ab", 32)
local canonical = Crypto.canonicalJson(body)
return table.concat({
	"sha_empty " .. Crypto.sha256Hex(""),
	"sha_abc " .. Crypto.sha256Hex("abc"),
	"sha_long " .. Crypto.sha256Hex(string.rep("a", 1000)),
	"hmac_fox " .. Crypto.hmacSha256Hex("key", "The quick brown fox jumps over the lazy dog"),
	"hmac_longkey " .. Crypto.hmacSha256Hex(string.rep("k", 100), "data"),
	"canonical " .. canonical,
	"signature " .. Crypto.signRequest(secret, "1795706400", "9f8e7d6c5b4a3210fedcba", "POST",
		"/api/roblox/v1/projects/prj_0123456789ab/detections", canonical),
}, "\n")
