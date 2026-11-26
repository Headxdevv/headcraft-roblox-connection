--!strict
-- Credentials und Verbindungsprüfung für das Headcraft-Backend.
--   • API-Key: Roblox Secrets Store (HttpService:GetSecret(Credentials.SecretName)). Das Secret-Objekt wird
--     direkt als Header-Wert genutzt; sein Inhalt ist für Luau nicht lesbar und wird nie geloggt.
--     Nur in Studio: optional Credentials.FallbackApiKey (nie in veröffentlichten Places verwenden).
--   • Signing Secret (optional, nur nötig bei config.security.requireSignature = true): Credentials.SigningSecret.
--     Ein Roblox-Secret kann dafür nicht genutzt werden, weil HMAC den Klartext braucht – der Wert liegt daher
--     ausschließlich in der Server-Konfiguration (ServerScriptService, wird nie repliziert).
--   • Verbindungsprüfung: POST /auth/verify. Es gibt keinen Session-Token; jeder Request authentifiziert sich selbst.

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Authentication = {
	Name = "Authentication",
	Dependencies = { "APIClient" },
}

local REJECTED_RETRY_SECONDS = 300 -- falscher/widerrufener Key: selten erneut prüfen statt das Backend zu fluten
local MAX_RETRY_SECONDS = 120

local framework: any
local credentials: { [string]: any } = {}
local apiKey: any = nil
local serverId = ""
local connected = false
local state = "Idle"
local lastSuccess = 0
local lastError: string? = nil
local failures = 0
local retryAt = 0
local running = true
local verifying = false
local missingLogged = false

local function httpEnabled(): boolean
	local ok, enabled = pcall(function()
		return HttpService.HttpEnabled
	end)
	return ok and enabled == true
end

local function resolveApiKey(): any
	if apiKey ~= nil then
		return apiKey
	end
	local secretName = type(credentials.SecretName) == "string" and credentials.SecretName or "headcraft_api_key"
	local ok, secret = pcall(function()
		return HttpService:GetSecret(secretName)
	end)
	if ok and secret ~= nil then
		apiKey = secret
		return apiKey
	end
	if RunService:IsStudio() and type(credentials.FallbackApiKey) == "string"
		and string.match(credentials.FallbackApiKey, "^hcr_%x+_%x+$") then
		apiKey = credentials.FallbackApiKey
		if framework then
			framework.Log:Warn("Authentication", "Studio-Fallback-API-Key aktiv – vor dem Veröffentlichen entfernen und den Secrets Store nutzen.")
		end
		return apiKey
	end
	if framework and not missingLogged then
		missingLogged = true
		framework.Log:Error("Authentication", "Kein API-Key im Secrets Store – Backend deaktiviert, das Spiel läuft weiter.", { secretName = secretName })
	end
	return nil
end

function Authentication:Init(currentFramework: any)
	framework = currentFramework
	local config = type(currentFramework.Config) == "table" and currentFramework.Config or {}
	credentials = type(config.Credentials) == "table" and config.Credentials or {}
	serverId = game.JobId ~= "" and game.JobId or ("studio-" .. HttpService:GenerateGUID(false))
end

function Authentication:Start()
	if not httpEnabled() then
		state = "HttpDisabled"
		lastError = "HTTP Requests sind in diesem Experience deaktiviert"
		if framework then
			framework.Log:Error("Authentication", "HttpService.HttpEnabled ist false – Backend bleibt aus.")
			framework:SetServiceStatus(self.Name, "Disabled")
		end
		return
	end
	if resolveApiKey() == nil then
		state = "NoCredentials"
		lastError = "Kein API-Key vorhanden"
		if framework then
			framework:SetServiceStatus(self.Name, "Disabled")
		end
		return
	end
	while running do
		if not connected and os.clock() >= retryAt and not verifying then
			self:Verify()
		end
		task.wait(connected and 30 or math.clamp(retryAt - os.clock(), 1, 30))
	end
end

-- Für APIClient (nicht yieldend): Secret-Objekt bzw. Studio-Fallback-String
function Authentication:GetApiKey(): any
	return resolveApiKey()
end

function Authentication:GetSigningSecret(): string?
	local secret = credentials.SigningSecret
	if type(secret) == "string" and string.match(secret, "^hcs_%x+$") then
		return secret
	end
	return nil
end

function Authentication:GetServerId(): string
	return serverId
end

function Authentication:IsConnected(): boolean
	return connected
end

-- Prüft Credentials, Timestamp, Nonce, Signatur und Projektstatus beim Backend.
function Authentication:Verify(): boolean
	local client = framework and framework:TryGetService("APIClient")
	if not client then
		state = "Failed"
		lastError = "APIClient ist nicht verfügbar"
		retryAt = os.clock() + 10
		return false
	end
	verifying = true
	state = "Verifying"
	local ok, data, status, code = client:Request("POST", "/auth/verify", {
		serverId = serverId,
		placeId = tostring(game.PlaceId),
		universeId = tostring(game.GameId),
		isStudio = RunService:IsStudio(),
		frameworkVersion = framework and framework.Version or "1.0.0",
	})
	verifying = false

	if ok then
		connected = true
		state = "Connected"
		failures = 0
		lastSuccess = os.time()
		lastError = nil
		if framework then
			framework:SetServiceStatus(self.Name, "Ok")
			framework.Log:Info("Authentication", "Backend-Verbindung bestätigt", { status = status, serverId = serverId })
			local eventService = framework:TryGetService("EventService")
			if eventService then
				eventService:Fire("BackendConnected", { serverId = serverId })
			end
		end
		return true
	end

	connected = false
	failures += 1
	lastError = tostring(data)
	if status == 401 or status == 403 then
		state = "Rejected"
		retryAt = os.clock() + REJECTED_RETRY_SECONDS
	else
		state = "Failed"
		retryAt = os.clock() + math.min(MAX_RETRY_SECONDS, 2 ^ math.min(failures, 7))
	end
	if framework then
		framework.Log:Warn("Authentication", "Backend-Verbindung fehlgeschlagen", {
			status = status, code = code, reason = lastError, retryIn = math.floor(retryAt - os.clock()),
		})
	end
	return false
end

-- Wird vom APIClient bei 401/403 gemeldet (Key widerrufen/rotiert, Projekt pausiert).
function Authentication:ReportRejected(code: string?, message: string?)
	if not connected and state == "Rejected" then
		return
	end
	connected = false
	state = "Rejected"
	lastError = string.format("%s: %s", tostring(code), tostring(message))
	retryAt = os.clock() + REJECTED_RETRY_SECONDS
	if framework then
		framework.Log:Error("Authentication", "Backend lehnt die Zugangsdaten ab", { code = code })
	end
end

function Authentication:GetAuthStatus(): { [string]: any }
	return {
		state = state,
		connected = connected,
		serverId = serverId,
		lastSuccess = lastSuccess,
		lastError = lastError,
		failures = failures,
		signing = self:GetSigningSecret() ~= nil,
	}
end

function Authentication:Destroy()
	running = false
	apiKey = nil
	connected = false
	state = "Destroyed"
	framework = nil
end

return Authentication
