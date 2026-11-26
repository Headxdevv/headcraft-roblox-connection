--!strict
-- Technische HTTP-Schicht zum Headcraft-Backend (hc-api, /api/roblox/v1).
-- Zuständig nur für URL, Header-Authentifizierung, Signatur, JSON, Retry, Circuit-Breaker und lokales
-- Rate-Limit – keine fachlichen Entscheidungen.
--
-- Authentifizierung je Request (siehe docs/BACKENDS_AND_HMAC_SCHEMA.md §3.3):
--   X-Project-Id, X-Api-Key, X-Timestamp (Unix-Sekunden), X-Nonce (≥ 12 Zeichen, pro Versuch neu),
--   optional X-Signature (HMAC-SHA256), Idempotency-Key für Schreibzugriffe (über Retries stabil).
-- Der API-Key kommt als Roblox-Secret-Objekt aus Authentication und wird nie gelesen oder geloggt.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RateLimiter = require(ReplicatedStorage.Headcraft.Shared.Utilities.RateLimiter)
local Crypto = require(script.Parent.Crypto)

local APIClient = {
	Name = "APIClient",
	Dependencies = {},
}

local framework: any
local rateLimiter: any = RateLimiter.new(400, 60) -- Roblox erlaubt 500 HTTP-Requests pro Minute und Server

local baseURL = "https://api.headcraft.cloud/roblox/v1"
local signaturePathPrefix = "/api/roblox/v1" -- Pfad, den hc-api intern sieht (für X-Signature)
local consecutiveFailures = 0
local circuitOpenUntil = 0
local probePending = false
local inFlight = 0
local lastSuccess = 0
local lastError: string? = nil
local lastErrorCode: string? = nil
local lastLatencyMs = 0
local totalRequests = 0
local running = true

local ALLOWED_METHODS: { [string]: boolean } = { GET = true, POST = true, PATCH = true, PUT = true, DELETE = true }
local WRITE_METHODS: { [string]: boolean } = { POST = true, PATCH = true, PUT = true, DELETE = true }
local RETRYABLE_STATUS: { [number]: boolean } = { [408] = true, [429] = true, [500] = true, [502] = true, [503] = true, [504] = true }
local CIRCUIT_FAILURES = 5
local CIRCUIT_OPEN_SECONDS = 60

local function clampNumber(value: any, fallback: number, minimum: number, maximum: number): number
	local number = tonumber(value)
	if number == nil or number ~= number or math.abs(number) == math.huge then
		return fallback
	end
	return math.clamp(number, minimum, maximum)
end

local function truncate(value: any, limit: number): string
	local text = value == nil and "" or tostring(value)
	if #text <= limit then
		return text
	end
	return string.sub(text, 1, math.max(0, limit - 1)) .. "…"
end

local function httpEnabled(): boolean
	local ok, enabled = pcall(function()
		return HttpService.HttpEnabled
	end)
	return ok and enabled == true
end

local function newNonce(): string
	return (string.gsub(HttpService:GenerateGUID(false), "-", ""))
end

local function validPath(path: any): boolean
	return type(path) == "string" and path ~= "" and #path <= 512 and string.sub(path, 1, 1) == "/"
		and not string.find(path, "%c") and not string.find(path, "..", 1, true)
end

-- RequestAsync in eigenem Thread mit hartem Timeout: Ein hängender Endpunkt blockiert nie den Server.
local function requestWithTimeout(options: any, timeout: number): (boolean, any)
	local thread = coroutine.running()
	local settled = false
	local function finish(ok: boolean, value: any)
		if settled then
			return
		end
		settled = true
		if coroutine.status(thread) == "suspended" then
			task.spawn(thread, ok, value)
		end
	end
	task.spawn(function()
		local ok, response = pcall(function()
			return HttpService:RequestAsync(options)
		end)
		finish(ok, response)
	end)
	task.delay(timeout, function()
		finish(false, "Timeout nach " .. tostring(timeout) .. " Sekunden")
	end)
	return coroutine.yield()
end

local function decodeBody(body: any): any
	if type(body) ~= "string" or body == "" then
		return {}
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(body)
	end)
	return ok and decoded or nil
end

local function headerValue(headers: any, name: string): string?
	if type(headers) ~= "table" then
		return nil
	end
	for key, value in pairs(headers) do
		if type(key) == "string" and string.lower(key) == name then
			return tostring(value)
		end
	end
	return nil
end

local function backoffSeconds(attempt: number): number
	return math.clamp(math.min(8, 0.5 * (2 ^ math.max(0, attempt - 1))) + math.random() * 0.25, 0.1, 8)
end

local function recordFailure(path: string, reason: string, code: string?)
	consecutiveFailures += 1
	lastError = truncate(reason, 300)
	lastErrorCode = code
	if framework then
		framework.Log:Warn("APIClient", "Backend-Anfrage fehlgeschlagen", { path = path, reason = lastError, code = code })
	end
	if consecutiveFailures >= CIRCUIT_FAILURES and circuitOpenUntil <= os.clock() then
		circuitOpenUntil = os.clock() + CIRCUIT_OPEN_SECONDS
		probePending = false
		if framework then
			framework.Log:Error("APIClient", "Circuit-Breaker geöffnet", { seconds = CIRCUIT_OPEN_SECONDS, failures = consecutiveFailures })
		end
	end
end

local function recordSuccess()
	consecutiveFailures = 0
	circuitOpenUntil = 0
	probePending = false
	lastSuccess = os.time()
	lastError = nil
	lastErrorCode = nil
end

local function circuitState(): string
	if circuitOpenUntil <= os.clock() then
		return "closed"
	end
	if probePending then
		return "open"
	end
	probePending = true
	return "half"
end

function APIClient:Init(currentFramework: any)
	framework = currentFramework
	local backend = type(currentFramework.Config) == "table" and type(currentFramework.Config.Backend) == "table"
		and currentFramework.Config.Backend or {}
	-- Altes Format: BaseURL ".../roblox" + Version "v1"; neues Format: BaseURL bereits inkl. "/v1".
	local base = type(backend.BaseURL) == "string" and backend.BaseURL or baseURL
	base = string.gsub(base, "/+$", "")
	if type(backend.Version) == "string" and backend.Version ~= "" and not string.find(base, "/v%d+$") then
		base ..= "/" .. string.gsub(backend.Version, "^/+", "")
	end
	baseURL = base
	if type(backend.SignaturePathPrefix) == "string" and string.sub(backend.SignaturePathPrefix, 1, 1) == "/" then
		signaturePathPrefix = string.gsub(backend.SignaturePathPrefix, "/+$", "")
	end
end

function APIClient:Start()
	if not httpEnabled() then
		if framework then
			framework.Log:Error("APIClient", "HttpService.HttpEnabled ist false – Backend bleibt deaktiviert, das Spiel läuft weiter.")
			framework:SetServiceStatus(self.Name, "Disabled")
		end
		return
	end
	if framework then
		framework.Log:Info("APIClient", "HTTP-Schicht bereit", { base = baseURL })
	end
end

function APIClient:GetBaseURL(): string
	return baseURL
end

-- Pfad eines projektbezogenen Endpunkts, z. B. ProjectPath("/servers/heartbeat").
function APIClient:ProjectPath(suffix: string): string
	local projectId = framework and framework.Config and framework.Config.ProjectId or ""
	return "/projects/" .. HttpService:UrlEncode(tostring(projectId)) .. suffix
end

-- method: GET/POST/PATCH/PUT/DELETE · path: relativ zur Basis-URL (".../roblox/v1"), darf "?query" enthalten
-- body: Tabelle oder nil · options: { noAuth?, timeoutOverride?, idempotencyKey?, maxRetries? }
-- Rückgabe: ok, data (dekodierte Antwort oder Fehlertext), statusCode, errorCode (Backend-Fehlercode)
function APIClient:Request(method: any, path: any, body: any?, optionsAny: any?): (boolean, any, number, string?)
	if not running then
		return false, "APIClient wurde beendet", 0, "STOPPED"
	end
	if not httpEnabled() then
		return false, "HTTP Requests sind in diesem Experience deaktiviert", 0, "HTTP_DISABLED"
	end
	local options: any = type(optionsAny) == "table" and optionsAny or {}
	local httpMethod = type(method) == "string" and string.upper(method) or ""
	if not ALLOWED_METHODS[httpMethod] then
		return false, "HTTP-Methode nicht erlaubt: " .. httpMethod, 0, "INVALID_METHOD"
	end
	if not validPath(path) then
		return false, "Ungültiger API-Pfad", 0, "INVALID_PATH"
	end
	if body ~= nil and type(body) ~= "table" then
		return false, "Request-Body muss eine Tabelle sein", 0, "INVALID_BODY"
	end

	if not rateLimiter:Check("global") then
		return false, "Lokales Rate-Limit (400/min) erreicht", 429, "LOCAL_RATE_LIMIT"
	end
	local circuit = circuitState()
	if circuit == "open" or (circuit == "half" and inFlight > 0) then
		return false, "Circuit-Breaker ist offen", 503, "CIRCUIT_OPEN"
	end

	-- Credentials (nicht-yieldend; das Secret-Objekt verlässt diese Funktion nur als Header-Wert)
	local apiKey: any = nil
	local signingSecret: string? = nil
	local projectId = tostring(framework and framework.Config and framework.Config.ProjectId or "")
	if options.noAuth ~= true then
		local authentication = framework and framework:TryGetService("Authentication")
		if authentication and type(authentication.GetApiKey) == "function" then
			local ok, value = pcall(authentication.GetApiKey, authentication)
			apiKey = ok and value or nil
		end
		if authentication and type(authentication.GetSigningSecret) == "function" then
			local ok, value = pcall(authentication.GetSigningSecret, authentication)
			signingSecret = ok and type(value) == "string" and value or nil
		end
		if apiKey == nil then
			return false, "Kein API-Key verfügbar", 401, "NO_CREDENTIALS"
		end
		if not string.match(projectId, "^prj_%x+$") then
			return false, "ServerConfig.ProjectId ist nicht gesetzt", 0, "NO_PROJECT_ID"
		end
	end

	local bodyText = body ~= nil and Crypto.canonicalJson(body) or ""
	local idempotencyKey: string? = nil
	if WRITE_METHODS[httpMethod] then
		idempotencyKey = type(options.idempotencyKey) == "string" and options.idempotencyKey or HttpService:GenerateGUID(false)
	end
	local cleanPath = signaturePathPrefix .. (string.split(path, "?")[1])

	local backend = type(framework and framework.Config and framework.Config.Backend) == "table" and framework.Config.Backend or {}
	local timeout = clampNumber(options.timeoutOverride or backend.TimeoutSeconds, 10, 1, 30)
	local maxRetries = math.floor(clampNumber(options.maxRetries or backend.MaxRetries, 3, 0, 5))

	local attempt = 0
	while attempt <= maxRetries do
		attempt += 1
		-- Timestamp und Nonce pro Versuch neu (Replay-Schutz: dieselbe Nonce wird mit 409 abgelehnt)
		local timestamp = tostring(math.floor(workspace:GetServerTimeNow()))
		local nonce = newNonce()
		local headers: { [string]: any } = {}
		if bodyText ~= "" then
			headers["Content-Type"] = "application/json"
		end
		if options.noAuth ~= true then
			headers["X-Project-Id"] = projectId
			headers["X-Api-Key"] = apiKey
			headers["X-Timestamp"] = timestamp
			headers["X-Nonce"] = nonce
			if signingSecret then
				headers["X-Signature"] = Crypto.signRequest(signingSecret, timestamp, nonce, httpMethod, cleanPath, bodyText)
			end
		end
		if idempotencyKey then
			headers["Idempotency-Key"] = idempotencyKey
		end

		local startedAt = os.clock()
		inFlight += 1
		local ok, response = requestWithTimeout({
			Url = baseURL .. path,
			Method = httpMethod,
			Headers = headers,
			Body = bodyText ~= "" and bodyText or nil,
		}, timeout)
		inFlight -= 1
		lastLatencyMs = math.floor((os.clock() - startedAt) * 1000 + 0.5)
		totalRequests += 1

		if not ok or type(response) ~= "table" then
			recordFailure(path, tostring(response), "NETWORK")
			if attempt > maxRetries then
				return false, tostring(response), 0, "NETWORK"
			end
			task.wait(backoffSeconds(attempt))
			continue
		end

		local status = math.floor(clampNumber(response.StatusCode, 0, 0, 599))
		local data = decodeBody(response.Body)
		if response.Success == true and status >= 200 and status < 300 then
			if data == nil then
				recordFailure(path, "Antwort ist kein gültiges JSON", "INVALID_RESPONSE")
				return false, "Antwort ist kein gültiges JSON", status, "INVALID_RESPONSE"
			end
			recordSuccess()
			return true, data, status, nil
		end

		-- Fehler-Envelope: { ok = false, error = { code, message, retryable }, requestId }
		local errorInfo = type(data) == "table" and type(data.error) == "table" and data.error or {}
		local code = type(errorInfo.code) == "string" and errorInfo.code or ("HTTP_" .. status)
		local message = type(errorInfo.message) == "string" and errorInfo.message or truncate(response.StatusMessage, 120)
		local reason = string.format("HTTP %d %s: %s", status, code, message)
		recordFailure(path, reason, code)

		-- 409 NONCE_REPLAY: mit neuer Nonce sofort erneut versuchen (passiert nur bei Uhr-/Retry-Kollisionen)
		local retryable = RETRYABLE_STATUS[status] == true or errorInfo.retryable == true or code == "NONCE_REPLAY"
		if not retryable or attempt > maxRetries then
			if (status == 401 or status == 403) and framework then
				local authentication = framework:TryGetService("Authentication")
				if authentication and type(authentication.ReportRejected) == "function" then
					pcall(authentication.ReportRejected, authentication, code, message)
				end
			end
			return false, reason, status, code
		end
		local retryAfter = tonumber(headerValue(response.Headers, "retry-after"))
		task.wait(retryAfter and math.clamp(retryAfter, 0, 60) or backoffSeconds(attempt))
	end
	return false, "Anfrage fehlgeschlagen", 0, "EXHAUSTED"
end

function APIClient:GetDiagnostics(): { [string]: any }
	return {
		circuitOpen = circuitOpenUntil > os.clock(),
		consecutiveFailures = consecutiveFailures,
		lastSuccess = lastSuccess,
		lastError = lastError,
		lastErrorCode = lastErrorCode,
		latencyMs = lastLatencyMs,
		totalRequests = totalRequests,
		baseURL = baseURL,
	}
end

function APIClient:IsCircuitOpen(): boolean
	return circuitOpenUntil > os.clock()
end

function APIClient:Destroy()
	running = false
	framework = nil
end

return APIClient
