--!strict
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local sharedRoot = ReplicatedStorage:FindFirstChild("Headcraft")
local sharedInstance = sharedRoot and sharedRoot:FindFirstChild("Shared")
if not sharedInstance then
	error("Headcraft.Shared wurde nicht gefunden.")
end
local sharedFolder: Instance = sharedInstance

local function requireShared(name: string): any
	local moduleScript: Instance? = sharedFolder
	for segment in string.gmatch(name, "[^/]+") do
		moduleScript = moduleScript and moduleScript:FindFirstChild(segment)
	end
	if not moduleScript or not moduleScript:IsA("ModuleScript") then
		error("Shared-Modul fehlt: " .. name)
	end
	return require(moduleScript)
end

local Util = requireShared("Utilities/Util")

local DataService = {
	Name = "DataService",
	Dependencies = {},
}

local framework: any
local stores: { [string]: any } = {}
local cache: { [string]: { value: any } } = {}
local memory: { [string]: { [string]: any } } = {}
local memoryMode = false

local MAX_NAME_LENGTH = 64
local MAX_KEY_LENGTH = 64
local MAX_ATTEMPTS = 3
local MAX_TABLE_ENTRIES = 5000
local MAX_DEPTH = 8

local function enableMemoryMode(reason: any)
	if memoryMode then
		return
	end
	memoryMode = true
	if framework then
		framework.Log:Warn("DataService", "DataStore nicht verfügbar – In-Memory-Fallback ist aktiv", { reason = tostring(reason) })
	end
end

local function normalizeKey(storeName: any, key: any): (boolean, any)
	if type(storeName) ~= "string" or storeName == "" or #storeName > MAX_NAME_LENGTH then
		return false, "Ungültiger Store-Name"
	end
	if type(key) == "number" and key >= 0 and key % 1 == 0 then
		key = tostring(key)
	end
	if type(key) ~= "string" or key == "" or #key > MAX_KEY_LENGTH then
		return false, "Ungültiger Schlüssel"
	end
	return true, key
end

local function cacheKey(storeName: string, key: string): string
	return storeName .. "\0" .. key
end

local function ensureBucket(storeName: string): { [string]: any }
	local bucket = memory[storeName]
	if not bucket then
		bucket = {}
		memory[storeName] = bucket
	end
	return bucket
end

local function memoryGet(storeName: string, key: string): any
	local bucket = memory[storeName]
	if not bucket then
		return nil
	end
	return bucket[key]
end

local function memorySet(storeName: string, key: string, value: any)
	ensureBucket(storeName)[key] = value
end

local function validateValue(value: any, depth: number?, seen: { [any]: boolean }): (boolean, string?)
	depth = depth or 0
	if depth > MAX_DEPTH then
		return false, "Wert ist zu tief verschachtelt"
	end
	local kind = type(value)
	if kind == "nil" or kind == "boolean" then
		return true
	end
	if kind == "number" then
		if value ~= value or math.abs(value) == math.huge then
			return false, "Ungültige Zahl im Wert"
		end
		return true
	end
	if kind == "string" then
		if #value > 1000000 then
			return false, "String im Wert ist zu lang"
		end
		return true
	end
	if kind ~= "table" then
		return false, "Nicht unterstützter Wertstyp: " .. kind
	end
	if seen[value] then
		return false, "Zyklische Tabelle im Wert"
	end
	seen[value] = true
	local count = 0
	for key, child in value do
		count += 1
		if count > MAX_TABLE_ENTRIES then
			seen[value] = nil
			return false, "Tabelle im Wert ist zu groß"
		end
		if type(key) ~= "string" and type(key) ~= "number" then
			seen[value] = nil
			return false, "Ungültiger Tabellenschlüssel im Wert"
		end
		local ok, err = validateValue(child, depth + 1, seen)
		if not ok then
			seen[value] = nil
			return false, err
		end
	end
	seen[value] = nil
	return true
end

local function getStore(storeName: string): any?
	if memoryMode then
		return nil
	end
	local store = stores[storeName]
	if store then
		return store
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(storeName)
	end)
	if not ok then
		enableMemoryMode(result)
		return nil
	end
	stores[storeName] = result
	return result
end

local function hasBudget(kind: string): boolean
	if memoryMode then
		return true
	end
	local requestType = if kind == "Get"
		then Enum.DataStoreRequestType.GetAsync
		else Enum.DataStoreRequestType.SetIncrementAsync
	local ok, budget = pcall(function()
		return DataStoreService:GetRequestBudgetForRequestType(requestType)
	end)
	if not ok then
		return true
	end
	return type(budget) ~= "number" or budget > 0
end

local function callWithRetry(label: string, storeName: string, kind: string, operation: () -> any, stop: (() -> boolean)?): (boolean, any, boolean)
	local lastError: any = "Unbekannter DataStore-Fehler"
	local sawApiError = false

	for attempt = 1, MAX_ATTEMPTS do
		if not hasBudget(kind) then
			lastError = "DataStore-Budget erschöpft"
			task.wait(math.min(0.5 * attempt, 2))
			continue
		end

		local packed: { any } = table.pack(pcall(operation))
		if packed[1] == true then
			return true, packed[2], false
		end

		sawApiError = true
		lastError = packed[2]
		if stop and stop() then
			return false, packed[2], false
		end
		if attempt < MAX_ATTEMPTS then
			task.wait(math.min(0.25 * (2 ^ (attempt - 1)) + math.random() * 0.1, 2))
		end
	end

	if framework then
		framework.Log:Error("DataService", label .. " fehlgeschlagen", { store = storeName, error = tostring(lastError) })
	end
	return false, lastError, sawApiError
end

function DataService:Init(currentFramework: any)
	framework = currentFramework
end

function DataService:Get(storeName: string, key: string): (boolean, any)
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false, normalized
	end
	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)

	local cached = cache[identifier]
	if cached ~= nil then
		return true, Util.deepCopy(cached.value)
	end
	if memoryMode then
		return true, Util.deepCopy(memoryGet(name, normalizedKey))
	end

	local store = getStore(name)
	if not store then
		return true, Util.deepCopy(memoryGet(name, normalizedKey))
	end

	local ok, value, apiFailed = callWithRetry("Get", name, "Get", function()
		return store:GetAsync(normalizedKey)
	end)
	if not ok then
		if apiFailed then
			enableMemoryMode(value)
			return true, Util.deepCopy(memoryGet(name, normalizedKey))
		end
		return false, value
	end

	cache[identifier] = { value = Util.deepCopy(value) }
	return true, Util.deepCopy(value)
end

function DataService:Set(storeName: string, key: string, value: any): boolean
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false
	end
	if value == nil then
		return false
	end
	local valueOk, valueError = validateValue(value, 0, {})
	if not valueOk then
		if framework then
			framework.Log:Warn("DataService", "Wert wurde nicht gespeichert", { reason = valueError })
		end
		return false
	end

	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)
	local storedValue = Util.deepCopy(value)

	if memoryMode then
		memorySet(name, normalizedKey, storedValue)
		cache[identifier] = { value = Util.deepCopy(storedValue) }
		return true
	end

	local store = getStore(name)
	if not store then
		memorySet(name, normalizedKey, storedValue)
		cache[identifier] = { value = Util.deepCopy(storedValue) }
		return true
	end

	local ok, result, apiFailed = callWithRetry("Set", name, "Set", function()
		store:SetAsync(normalizedKey, storedValue)
	end)
	if not ok then
		if apiFailed then
			enableMemoryMode(result)
			memorySet(name, normalizedKey, storedValue)
			cache[identifier] = { value = Util.deepCopy(storedValue) }
			return true
		end
		return false
	end

	cache[identifier] = { value = Util.deepCopy(storedValue) }
	return true
end

function DataService:Update(storeName: string, key: string, transform: (any) -> any): (boolean, any)
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false, normalized
	end
	if type(transform) ~= "function" then
		return false, "Update erwartet eine Funktion"
	end

	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)

	local function applyTransform(old: any): (boolean, any)
		local ok, result = pcall(transform, Util.deepCopy(old))
		if not ok then
			return false, result
		end
		if result == nil then
			return false, "Update-Funktion darf nil nicht zurückgeben"
		end
		local valueOk, valueError = validateValue(result, 0, {})
		if not valueOk then
			return false, valueError
		end
		return true, Util.deepCopy(result)
	end

	if memoryMode then
		local ok, result = applyTransform(memoryGet(name, normalizedKey))
		if not ok then
			return false, result
		end
		memorySet(name, normalizedKey, result)
		cache[identifier] = { value = Util.deepCopy(result) }
		return true, Util.deepCopy(result)
	end

	local store = getStore(name)
	if not store then
		local ok, result = applyTransform(memoryGet(name, normalizedKey))
		if not ok then
			return false, result
		end
		memorySet(name, normalizedKey, result)
		cache[identifier] = { value = Util.deepCopy(result) }
		return true, Util.deepCopy(result)
	end

	local transformFailed = false
	local transformError: any
	local ok, result, apiFailed = callWithRetry("Update", name, "Set", function()
		return store:UpdateAsync(normalizedKey, function(old: any)
			local applied, newValue = applyTransform(old)
			if not applied then
				transformFailed = true
				transformError = newValue
				error(newValue, 0)
			end
			return newValue
		end)
	end, function()
		return transformFailed
	end)

	if transformFailed then
		return false, tostring(transformError)
	end
	if not ok then
		if apiFailed then
			enableMemoryMode(result)
			local applied, newValue = applyTransform(memoryGet(name, normalizedKey))
			if not applied then
				return false, newValue
			end
			memorySet(name, normalizedKey, newValue)
			cache[identifier] = { value = Util.deepCopy(newValue) }
			return true, Util.deepCopy(newValue)
		end
		return false, result
	end

	cache[identifier] = { value = Util.deepCopy(result) }
	return true, Util.deepCopy(result)
end

function DataService:Remove(storeName: string, key: string): boolean
	local valid, normalized = normalizeKey(storeName, key)
	if not valid then
		return false
	end
	local name = storeName :: string
	local normalizedKey = normalized :: string
	local identifier = cacheKey(name, normalizedKey)

	if memoryMode then
		memorySet(name, normalizedKey, nil)
		cache[identifier] = { value = nil }
		return true
	end

	local store = getStore(name)
	if not store then
		memorySet(name, normalizedKey, nil)
		cache[identifier] = { value = nil }
		return true
	end

	local ok, result, apiFailed = callWithRetry("Remove", name, "Set", function()
		store:RemoveAsync(normalizedKey)
	end)
	if not ok then
		if apiFailed then
			enableMemoryMode(result)
			memorySet(name, normalizedKey, nil)
			cache[identifier] = { value = nil }
			return true
		end
		return false
	end

	cache[identifier] = { value = nil }
	return true
end

function DataService:IsMemoryMode(): boolean
	return memoryMode
end

function DataService:GetCacheSize(): number
	local count = 0
	for _ in cache do
		count += 1
	end
	return count
end

function DataService:ClearCache(storeName: string?)
	if type(storeName) == "string" then
		local prefix = storeName .. "\0"
		for identifier in cache do
			if string.sub(identifier, 1, #prefix) == prefix then
				cache[identifier] = nil
			end
		end
		return
	end
	table.clear(cache)
end

function DataService:Destroy()
	table.clear(stores)
	table.clear(cache)
	table.clear(memory)
	framework = nil
end

return DataService
