--!nonstrict
local ServerStorage = game:GetService("ServerStorage")
local staging = ServerStorage:FindFirstChild("_HeadcraftPackageStaging")
assert(staging, "Paket-Staging fehlt – zuerst 01.luau ausführen")
local function add(path, className, source)
	local segments = string.split(path, "/")
	local cur = staging
	for i = 1, #segments - 1 do
		local nxt = cur:FindFirstChild(segments[i])
		if not nxt then
			nxt = Instance.new("Folder"); nxt.Name = segments[i]; nxt.Parent = cur
		end
		cur = nxt
	end
	local name = segments[#segments]
	local existing = cur:FindFirstChild(name)
	if existing and existing.ClassName ~= className then
		local inst = Instance.new(className); inst.Name = name
		for _, c in ipairs(existing:GetChildren()) do c.Parent = inst end
		existing:Destroy(); inst.Parent = cur; existing = inst
	end
	local inst = existing or Instance.new(className)
	inst.Name = name
	inst.Source = source
	inst.Parent = cur
end
add("ServerScriptService/Headcraft/Core/PermissionService", "ModuleScript", [=[
--!nonstrict
-- PermissionService: Rangauflösung, Rechteprüfung und Verwaltung von Rollen.
-- Quellen (absteigende Priorität): Backend-Sync, DataStore (Headcraft_Ranks),
-- Configuration/Ranks.luau (UserIds und Gruppen-Ränge). Der Platzbesitzer ist
-- immer Owner. Individuelle Grants/Revokes überschreiben Rollenrechte,
-- dabei gilt: Revoke > Grant > Rolle.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Signal = require(Shared.Utilities.Signal)
local Maid = require(Shared.Utilities.Maid)
local Util = require(Shared.Utilities.Util)
local RanksConfig = require(script.Parent.Parent.Configuration.Ranks)

local STORE = "Headcraft_Ranks"
local KEY_ASSIGNMENTS = "Assignments"
local KEY_CUSTOM_ROLES = "CustomRoles"

local GROUP_CACHE_SECONDS = 60
local USER_CACHE_SECONDS = 30
local OWNER_CACHE_SECONDS = 60

local PermissionService = {
	Name = "PermissionService",
	Dependencies = {},
	Changed = Signal.new(),
}

local framework: any
local maid: any

-- Aufgelöste, konkrete Permissions (ohne Wildcards) für die Expansion.
local CONCRETE_PERMISSIONS: { string } = {}

local function buildConcretePermissions()
	local list = {}
	for _, value in pairs(Constants.Permissions) do
		if type(value) == "string" and value ~= "*" and string.sub(value, -2) ~= ".*" then
			table.insert(list, value)
		end
	end
	table.sort(list)
	return list
end

local function patternMatches(pattern: string, permission: string): boolean
	if pattern == "*" then
		return true
	end
	if pattern == permission then
		return true
	end
	if string.sub(pattern, -2) == ".*" then
		local prefix = string.sub(pattern, 1, #pattern - 1)
		return string.sub(permission, 1, #prefix) == prefix
	end
	return false
end

local function copyList(values: any): { string }
	local result = {}
	if type(values) ~= "table" then
		return result
	end
	for _, value in ipairs(values) do
		if type(value) == "string" then
			table.insert(result, value)
		end
	end
	return result
end

local function copyRole(role: any): any
	return {
		Name = role.Name,
		Priority = role.Priority,
		Inherits = copyList(role.Inherits),
		Permissions = copyList(role.Permissions),
		Color = role.Color,
	}
end

local function isValidPermission(value: any): boolean
	if type(value) ~= "string" or #value == 0 or #value > 100 then
		return false
	end
	if value == "*" then
		return true
	end
	return string.match(value, "^[%w_]+%.[%w_%.%*]+$") ~= nil
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		return value.UserId
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	return nil
end

function PermissionService:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()

	self._roles = {}
	self._roleIndex = {}
	self._customRoles = {}
	self._assignments = {}
	self._backendAssignments = {}
	self._groupCache = {}
	self._ownerCache = {}
	self._userCache = {}
	self._rolePermissionCache = {}
	self._version = 1
	self._loaded = false

	CONCRETE_PERMISSIONS = buildConcretePermissions()

	for name, role in pairs(Constants.DefaultRoles) do
		self._roles[name] = copyRole(role)
	end

	-- Optionale Start-Rollen aus der Serverkonfiguration.
	if type(RanksConfig.Roles) == "table" then
		for name, role in pairs(RanksConfig.Roles) do
			local normalized = self:_normalizeRole(role, { [name] = true })
			if normalized ~= nil then
				self._roles[normalized.Name] = normalized
				self._customRoles[normalized.Name] = true
			elseif framework ~= nil then
				framework.Log:Warn("PermissionService", "Ungültige Rolle in Ranks.luau verworfen: " .. tostring(name))
			end
		end
	end

	self:_rebuildRoleIndex()

	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		self._groupCache[player.UserId] = nil
		self._ownerCache[player.UserId] = nil
		self._userCache[player.UserId] = nil
	end))
end

function PermissionService:Start()
	self:_loadPersisted()
end

function PermissionService:_rebuildRoleIndex()
	local index = {}
	for name in pairs(self._roles) do
		index[string.lower(name)] = name
	end
	self._roleIndex = index
end

function PermissionService:_findRole(name: any): any?
	if type(name) ~= "string" or name == "" then
		return nil
	end
	local direct = self._roles[name]
	if direct ~= nil then
		return direct
	end
	local canonical = self._roleIndex[string.lower(name)]
	if canonical ~= nil then
		return self._roles[canonical]
	end
	return nil
end

function PermissionService:_normalizeRole(role: any, knownNames: { [string]: boolean }?, allowReserved: boolean?): (any?, string?)
	if type(role) ~= "table" then
		return nil, "Rolle muss eine Tabelle sein."
	end
	if type(role.Name) ~= "string" or #role.Name == 0 or #role.Name > 32 or not string.match(role.Name, "^[%a][%w_]*$") then
		return nil, "Ungültiger Rollenname."
	end
	local minPriority = allowReserved == true and 0 or 1
	local maxPriority = allowReserved == true and 100 or 99
	if type(role.Priority) ~= "number" or role.Priority % 1 ~= 0 or role.Priority < minPriority or role.Priority > maxPriority then
		return nil, string.format("Priorität muss eine ganze Zahl zwischen %d und %d sein.", minPriority, maxPriority)
	end

	local permissions = {}
	if type(role.Permissions) ~= "table" then
		return nil, "Permissions muss eine Liste sein."
	end
	for _, permission in ipairs(role.Permissions) do
		if not isValidPermission(permission) then
			return nil, "Ungültige Permission: " .. tostring(permission)
		end
		table.insert(permissions, permission)
	end

	local inherits = {}
	if type(role.Inherits) == "table" then
		for _, parent in ipairs(role.Inherits) do
			if type(parent) ~= "string" then
				return nil, "Ungültige Vererbung."
			end
			local exists = (knownNames ~= nil and knownNames[parent] == true)
				or self._roles[parent] ~= nil
				or self._roleIndex[string.lower(parent)] ~= nil
			if not exists and parent ~= role.Name then
				return nil, "Unbekannte geerbte Rolle: " .. parent
			end
			table.insert(inherits, parent)
		end
	end

	local color = role.Color
	if type(color) ~= "string" or not string.match(color, "^#%x%x%x%x%x%x$") then
		color = "#9CA3AF"
	end

	return {
		Name = role.Name,
		Priority = role.Priority,
		Inherits = inherits,
		Permissions = permissions,
		Color = color,
	}, nil
end

function PermissionService:_loadPersisted()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		self._loaded = true
		return
	end

	local rolesOk, rolesSuccess, storedRoles = pcall(function()
		return dataService:Get(STORE, KEY_CUSTOM_ROLES)
	end)
	if rolesOk and rolesSuccess and type(storedRoles) == "table" then
		for name, role in pairs(storedRoles) do
			local normalized = self:_normalizeRole(role, nil)
			if normalized ~= nil and normalized.Name == name then
				self._roles[normalized.Name] = normalized
				self._customRoles[normalized.Name] = true
			end
		end
		self:_rebuildRoleIndex()
	elseif not rolesOk and framework ~= nil then
		framework.Log:Warn("PermissionService", "Benutzerdefinierte Rollen konnten nicht geladen werden.")
	end

	local assignmentsOk, assignmentsSuccess, storedAssignments = pcall(function()
		return dataService:Get(STORE, KEY_ASSIGNMENTS)
	end)
	if assignmentsOk and assignmentsSuccess and type(storedAssignments) == "table" then
		for key, entry in pairs(storedAssignments) do
			local userId = tonumber(key)
			if userId ~= nil and userId % 1 == 0 and type(entry) == "table" then
				local rank = nil
				if type(entry.rank) == "string" and self:_findRole(entry.rank) ~= nil then
					rank = self:_findRole(entry.rank).Name
				end
				self._assignments[userId] = {
					rank = rank,
					grants = copyList(entry.grants),
					revokes = copyList(entry.revokes),
				}
			end
		end
	elseif not assignmentsOk and framework ~= nil then
		framework.Log:Warn("PermissionService", "Rangzuweisungen konnten nicht geladen werden.")
	end

	self._version += 1
	self._userCache = {}
	self._rolePermissionCache = {}
	self._loaded = true
end

function PermissionService:_saveAssignments()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		return
	end
	local payload = {}
	for userId, entry in pairs(self._assignments) do
		payload[tostring(userId)] = {
			rank = entry.rank,
			grants = copyList(entry.grants),
			revokes = copyList(entry.revokes),
		}
	end
	local success, result = pcall(function()
		return dataService:Set(STORE, KEY_ASSIGNMENTS, payload)
	end)
	if (not success or result ~= true) and framework ~= nil then
		framework.Log:Warn("PermissionService", "Rangzuweisungen konnten nicht gespeichert werden.")
	end
end

function PermissionService:_saveRoles()
	local dataService = framework and framework:TryGetService("DataService")
	if dataService == nil then
		return
	end
	local payload = {}
	for name in pairs(self._customRoles) do
		local role = self._roles[name]
		if role ~= nil then
			payload[name] = copyRole(role)
		end
	end
	local success, result = pcall(function()
		return dataService:Set(STORE, KEY_CUSTOM_ROLES, payload)
	end)
	if (not success or result ~= true) and framework ~= nil then
		framework.Log:Warn("PermissionService", "Benutzerdefinierte Rollen konnten nicht gespeichert werden.")
	end
end

function PermissionService:_isPlaceOwner(userId: number): boolean
	local cached = self._ownerCache[userId]
	local now = os.clock()
	if cached ~= nil and cached.expires > now then
		return cached.value
	end

	local value = false
	if game.CreatorType == Enum.CreatorType.User then
		value = game.CreatorId == userId
	elseif game.CreatorType == Enum.CreatorType.Group then
		local player = Players:GetPlayerByUserId(userId)
		if player ~= nil then
			local success, rank = pcall(function()
				return player:GetRankInGroup(game.CreatorId)
			end)
			value = success and type(rank) == "number" and rank >= 255
		end
	end

	self._ownerCache[userId] = { value = value, expires = now + OWNER_CACHE_SECONDS }
	return value
end

function PermissionService:_getGroupRank(userId: number): string?
	local groups = RanksConfig.Groups
	if type(groups) ~= "table" or #groups == 0 then
		return nil
	end
	local player = Players:GetPlayerByUserId(userId)
	if player == nil then
		return nil
	end

	local cached = self._groupCache[userId]
	local now = os.clock()
	if cached ~= nil and cached.expires > now then
		return cached.rankName
	end

	local bestName = nil
	local bestPriority = -math.huge
	for _, entry in ipairs(groups) do
		if type(entry) == "table"
			and type(entry.GroupId) == "number"
			and type(entry.MinRank) == "number"
			and type(entry.Rank) == "string" then
			local success, rank = pcall(function()
				return player:GetRankInGroup(entry.GroupId)
			end)
			if success and type(rank) == "number" and rank >= entry.MinRank then
				local role = self:_findRole(entry.Rank)
				local priority = role ~= nil and role.Priority or 0
				if priority > bestPriority then
					bestPriority = priority
					bestName = role ~= nil and role.Name or entry.Rank
				end
			end
		end
	end

	self._groupCache[userId] = { expires = now + GROUP_CACHE_SECONDS, rankName = bestName }
	return bestName
end

function PermissionService:_resolveRankName(userId: number): string
	if self:_isPlaceOwner(userId) then
		return "Owner"
	end

	local backend = self._backendAssignments[userId]
	if backend ~= nil and type(backend.rank) == "string" and self:_findRole(backend.rank) ~= nil then
		return self:_findRole(backend.rank).Name
	end

	local localEntry = self._assignments[userId]
	if localEntry ~= nil and type(localEntry.rank) == "string" and self:_findRole(localEntry.rank) ~= nil then
		return self:_findRole(localEntry.rank).Name
	end

	local configured = nil
	if type(RanksConfig.UserIds) == "table" then
		configured = RanksConfig.UserIds[userId] or RanksConfig.UserIds[tostring(userId)]
	end
	if type(configured) == "string" and self:_findRole(configured) ~= nil then
		return self:_findRole(configured).Name
	end

	local groupRank = self:_getGroupRank(userId)
	if groupRank ~= nil then
		return groupRank
	end

	return "Player"
end

function PermissionService:_getOverrides(userId: number): ({ string }, { string })
	local grants = {}
	local revokes = {}
	local grantSeen = {}
	local revokeSeen = {}

	local function addGrant(value: string)
		if not grantSeen[value] then
			grantSeen[value] = true
			table.insert(grants, value)
		end
	end

	local function addRevoke(value: string)
		if not revokeSeen[value] then
			revokeSeen[value] = true
			table.insert(revokes, value)
		end
	end

	local localEntry = self._assignments[userId]
	if localEntry ~= nil then
		for _, value in ipairs(copyList(localEntry.grants)) do
			addGrant(value)
		end
		for _, value in ipairs(copyList(localEntry.revokes)) do
			addRevoke(value)
		end
	end

	local backend = self._backendAssignments[userId]
	if backend ~= nil then
		for _, value in ipairs(copyList(backend.grants)) do
			addGrant(value)
		end
		for _, value in ipairs(copyList(backend.revokes)) do
			addRevoke(value)
		end
	end

	return grants, revokes
end

function PermissionService:_getRolePermissionSet(roleName: string): { [string]: boolean }
	local cached = self._rolePermissionCache[roleName]
	if cached ~= nil then
		return cached
	end

	local result: { [string]: boolean } = {}
	local visited: { [string]: boolean } = {}

	local function collect(name: string)
		if visited[name] then
			return
		end
		visited[name] = true
		local role = self:_findRole(name)
		if role == nil then
			return
		end
		for _, permission in ipairs(copyList(role.Permissions)) do
			result[permission] = true
		end
		for _, parent in ipairs(copyList(role.Inherits)) do
			collect(parent)
		end
	end

	collect(roleName)
	self._rolePermissionCache[roleName] = result
	return result
end

function PermissionService:_getUserState(userId: number): any
	local cached = self._userCache[userId]
	local now = os.clock()
	if cached ~= nil and cached.version == self._version and cached.expires > now then
		return cached
	end

	local grants, revokes = self:_getOverrides(userId)
	local state = {
		version = self._version,
		expires = now + USER_CACHE_SECONDS,
		roleName = self:_resolveRankName(userId),
		grants = grants,
		revokes = revokes,
	}
	self._userCache[userId] = state
	return state
end

function PermissionService:Has(playerOrUserId: any, permission: string): boolean
	local userId = normalizeUserId(playerOrUserId)
	if userId == nil or type(permission) ~= "string" or permission == "" then
		return false
	end

	local state = self:_getUserState(userId)

	for _, pattern in ipairs(state.revokes) do
		if patternMatches(pattern, permission) then
			return false
		end
	end
	for _, pattern in ipairs(state.grants) do
		if patternMatches(pattern, permission) then
			return true
		end
	end

	local rolePermissions = self:_getRolePermissionSet(state.roleName)
	for pattern in pairs(rolePermissions) do
		if patternMatches(pattern, permission) then
			return true
		end
	end
	return false
end

function PermissionService:GetRank(playerOrUserId: any): any
	local userId = normalizeUserId(playerOrUserId)
	local roleName = "Player"
	if userId ~= nil then
		roleName = self:_getUserState(userId).roleName
	end
	local role = self:_findRole(roleName) or self._roles.Player
	return copyRole(role)
end

function PermissionService:GetPermissions(playerOrUserId: any): { string }
	local userId = normalizeUserId(playerOrUserId)
	if userId == nil then
		return {}
	end

	local state = self:_getUserState(userId)
	local patterns = {}
	local seen = {}

	local function addPattern(value: string)
		if not seen[value] then
			seen[value] = true
			table.insert(patterns, value)
		end
	end

	for pattern in pairs(self:_getRolePermissionSet(state.roleName)) do
		addPattern(pattern)
	end
	for _, pattern in ipairs(state.grants) do
		addPattern(pattern)
	end

	local result = {}
	local resultSeen = {}
	local function addConcrete(value: string)
		if resultSeen[value] then
			return
		end
		for _, revoke in ipairs(state.revokes) do
			if patternMatches(revoke, value) then
				return
			end
		end
		resultSeen[value] = true
		table.insert(result, value)
	end

	for _, pattern in ipairs(patterns) do
		if pattern == "*" then
			for _, concrete in ipairs(CONCRETE_PERMISSIONS) do
				addConcrete(concrete)
			end
		elseif string.sub(pattern, -2) == ".*" then
			local prefix = string.sub(pattern, 1, #pattern - 1)
			for _, concrete in ipairs(CONCRETE_PERMISSIONS) do
				if string.sub(concrete, 1, #prefix) == prefix then
					addConcrete(concrete)
				end
			end
		elseif pattern ~= "" then
			addConcrete(pattern)
		end
	end

	table.sort(result)
	return result
end

function PermissionService:CanTarget(executorId: any, targetId: any): boolean
	local sourceId = normalizeUserId(executorId)
	local destinationId = normalizeUserId(targetId)
	if sourceId == nil or destinationId == nil then
		return false
	end
	if sourceId == destinationId then
		return true
	end
	local executorRank = self:GetRank(sourceId)
	local targetRank = self:GetRank(destinationId)
	if executorRank.Priority >= 100 then
		return true
	end
	return executorRank.Priority > targetRank.Priority
end

function PermissionService:_notifyChanged(userId: number)
	self.Changed:Fire(userId)
	local player = Players:GetPlayerByUserId(userId)
	if player == nil then
		return
	end
	local remote = framework and framework:TryGetService("RemoteService")
	if remote == nil then
		return
	end
	remote:Push(player, Constants.Channels.PermissionsChanged, {
		permissions = self:GetPermissions(userId),
		rank = self:GetRank(userId).Name,
	})
end

function PermissionService:_fireRankChanged(userId: number, rankName: string, by: number?)
	local eventService = framework and framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.RankChanged, { userId = userId, rank = rankName, by = by })
	end
end

function PermissionService:SetRank(executorId: any, targetId: any, rankName: string): (boolean, string?)
	local sourceId = normalizeUserId(executorId)
	local destinationId = normalizeUserId(targetId)
	if sourceId == nil or destinationId == nil then
		return false, "Ungültige Spieler-ID."
	end
	if not self:Has(sourceId, Constants.Permissions.AdminManageRanks) then
		return false, "Dir fehlt die Berechtigung Admin.ManageRanks."
	end
	if sourceId == destinationId then
		return false, "Du kannst deinen eigenen Rang nicht ändern."
	end
	if self._backendAssignments[destinationId] ~= nil and self._backendAssignments[destinationId].rank ~= nil then
		return false, "Dieser Rang wird vom Backend verwaltet."
	end

	local role = self:_findRole(rankName)
	if role == nil then
		return false, "Unbekannter Rang."
	end

	local executorRank = self:GetRank(sourceId)
	if role.Priority >= executorRank.Priority then
		return false, "Du kannst keinen Rang vergeben, der mindestens so hoch ist wie dein eigener."
	end
	if not self:CanTarget(sourceId, destinationId) then
		return false, "Du kannst kein Mitglied mit gleicher oder höherer Priorität bearbeiten."
	end

	local entry = self._assignments[destinationId]
	if entry == nil then
		entry = { rank = nil, grants = {}, revokes = {} }
		self._assignments[destinationId] = entry
	end
	entry.rank = role.Name

	self._version += 1
	self:_saveAssignments()
	self:_fireRankChanged(destinationId, role.Name, sourceId)
	self:_notifyChanged(destinationId)
	return true
end

function PermissionService:RemoveRank(executorId: any, targetId: any): (boolean, string?)
	local sourceId = normalizeUserId(executorId)
	local destinationId = normalizeUserId(targetId)
	if sourceId == nil or destinationId == nil then
		return false, "Ungültige Spieler-ID."
	end
	if not self:Has(sourceId, Constants.Permissions.AdminManageRanks) then
		return false, "Dir fehlt die Berechtigung Admin.ManageRanks."
	end
	if sourceId == destinationId then
		return false, "Du kannst deinen eigenen Rang nicht entfernen."
	end
	if self._backendAssignments[destinationId] ~= nil and self._backendAssignments[destinationId].rank ~= nil then
		return false, "Dieser Rang wird vom Backend verwaltet."
	end

	local entry = self._assignments[destinationId]
	if entry == nil or entry.rank == nil then
		return false, "Dieser Spieler hat keinen zugewiesenen Rang."
	end
	if not self:CanTarget(sourceId, destinationId) then
		return false, "Du kannst kein Mitglied mit gleicher oder höherer Priorität bearbeiten."
	end

	entry.rank = nil
	self._version += 1
	self:_saveAssignments()
	self:_fireRankChanged(destinationId, self:_resolveRankName(destinationId), sourceId)
	self:_notifyChanged(destinationId)
	return true
end

function PermissionService:_updateOverrides(executorId: any, targetId: any, permission: string, isGrant: boolean): (boolean, string?)
	local sourceId = normalizeUserId(executorId)
	local destinationId = normalizeUserId(targetId)
	if sourceId == nil or destinationId == nil then
		return false, "Ungültige Spieler-ID."
	end
	if not self:Has(sourceId, Constants.Permissions.AdminManagePermissions) then
		return false, "Dir fehlt die Berechtigung Admin.ManagePermissions."
	end
	if not isValidPermission(permission) then
		return false, "Ungültige Permission."
	end
	if not self:CanTarget(sourceId, destinationId) then
		return false, "Du kannst kein Mitglied mit gleicher oder höherer Priorität bearbeiten."
	end
	if isGrant and not self:Has(sourceId, permission) then
		return false, "Du kannst keine Berechtigung vergeben, die du selbst nicht besitzt."
	end

	local entry = self._assignments[destinationId]
	if entry == nil then
		entry = { rank = nil, grants = {}, revokes = {} }
		self._assignments[destinationId] = entry
	end
	entry.grants = copyList(entry.grants)
	entry.revokes = copyList(entry.revokes)

	local function removeFrom(list: { string }, value: string)
		for index = #list, 1, -1 do
			if list[index] == value then
				table.remove(list, index)
			end
		end
	end

	if isGrant then
		removeFrom(entry.revokes, permission)
		if not table.find(entry.grants, permission) then
			table.insert(entry.grants, permission)
		end
	else
		removeFrom(entry.grants, permission)
		if not table.find(entry.revokes, permission) then
			table.insert(entry.revokes, permission)
		end
	end

	self._version += 1
	self:_saveAssignments()
	self:_notifyChanged(destinationId)
	return true
end

function PermissionService:Grant(executorId: any, targetId: any, permission: string): (boolean, string?)
	return self:_updateOverrides(executorId, targetId, permission, true)
end

function PermissionService:Revoke(executorId: any, targetId: any, permission: string): (boolean, string?)
	return self:_updateOverrides(executorId, targetId, permission, false)
end

function PermissionService:GetRoles(): { any }
	local result = {}
	for _, role in pairs(self._roles) do
		table.insert(result, copyRole(role))
	end
	table.sort(result, function(left, right)
		if left.Priority ~= right.Priority then
			return left.Priority > right.Priority
		end
		return left.Name < right.Name
	end)
	return result
end

function PermissionService:CreateRole(executorId: any, role: any): (boolean, string?)
	local sourceId = normalizeUserId(executorId)
	if sourceId == nil then
		return false, "Ungültige Spieler-ID."
	end
	if not self:Has(sourceId, Constants.Permissions.AdminManagePermissions) then
		return false, "Dir fehlt die Berechtigung Admin.ManagePermissions."
	end

	local knownNames = {}
	for name in pairs(self._roles) do
		knownNames[name] = true
	end
	if type(role) == "table" and type(role.Name) == "string" then
		knownNames[role.Name] = true
	end

	local normalized, err = self:_normalizeRole(role, knownNames)
	if normalized == nil then
		return false, err or "Ungültige Rolle."
	end
	if self._roles[normalized.Name] ~= nil then
		return false, "Eine Rolle mit diesem Namen existiert bereits."
	end

	local executorRank = self:GetRank(sourceId)
	if normalized.Priority >= executorRank.Priority then
		return false, "Du kannst keine Rolle mit gleicher oder höherer Priorität erstellen."
	end

	self._roles[normalized.Name] = normalized
	self._customRoles[normalized.Name] = true
	self._version += 1
	self._rolePermissionCache = {}
	self:_rebuildRoleIndex()
	self:_saveRoles()
	return true
end

function PermissionService:DeleteRole(executorId: any, name: string): (boolean, string?)
	local sourceId = normalizeUserId(executorId)
	if sourceId == nil then
		return false, "Ungültige Spieler-ID."
	end
	if not self:Has(sourceId, Constants.Permissions.AdminManagePermissions) then
		return false, "Dir fehlt die Berechtigung Admin.ManagePermissions."
	end
	if type(name) ~= "string" then
		return false, "Ungültiger Rollenname."
	end
	if Constants.DefaultRoles[name] ~= nil then
		return false, "Standardrollen können nicht gelöscht werden."
	end
	local role = self:_findRole(name)
	if role == nil then
		return false, "Unbekannte Rolle."
	end
	local executorRank = self:GetRank(sourceId)
	if role.Priority >= executorRank.Priority then
		return false, "Du kannst keine Rolle mit gleicher oder höherer Priorität löschen."
	end

	for _, entry in pairs(self._assignments) do
		if entry.rank == role.Name then
			return false, "Die Rolle wird noch verwendet."
		end
	end
	for _, entry in pairs(self._backendAssignments) do
		if entry.rank == role.Name then
			return false, "Die Rolle wird noch verwendet."
		end
	end

	self._roles[role.Name] = nil
	self._customRoles[role.Name] = nil
	self._version += 1
	self._rolePermissionCache = {}
	self:_rebuildRoleIndex()
	self:_saveRoles()
	return true
end

function PermissionService:GetAssignments(): { any }
	local byUser: { [number]: any } = {}

	for userId, entry in pairs(self._assignments) do
		byUser[userId] = {
			userId = userId,
			rank = entry.rank,
			grants = copyList(entry.grants),
			revokes = copyList(entry.revokes),
			source = "Local",
		}
	end

	for userId, entry in pairs(self._backendAssignments) do
		local merged = byUser[userId]
		if merged == nil then
			merged = { userId = userId, rank = nil, grants = {}, revokes = {}, source = "Backend" }
			byUser[userId] = merged
		end
		if type(entry.rank) == "string" then
			merged.rank = entry.rank
			merged.source = "Backend"
		end
		for _, permission in ipairs(copyList(entry.grants)) do
			if not table.find(merged.grants, permission) then
				table.insert(merged.grants, permission)
			end
		end
		for _, permission in ipairs(copyList(entry.revokes)) do
			if not table.find(merged.revokes, permission) then
				table.insert(merged.revokes, permission)
			end
		end
	end

	local result = {}
	for _, entry in pairs(byUser) do
		if entry.rank ~= nil or #entry.grants > 0 or #entry.revokes > 0 then
			table.insert(result, entry)
		end
	end
	table.sort(result, function(left, right)
		return left.userId < right.userId
	end)
	return result
end

-- Merge der Backend-Antwort von GET /permissions. Rollen werden übernommen,
-- Rangzuweisungen aus dem Backend haben Vorrang vor DataStore und Konfiguration.
function PermissionService:ApplyBackendSync(payload: any): (boolean, string?)
	if type(payload) ~= "table" then
		return false, "Ungültige Synchronisationsdaten."
	end

	local affected: { [number]: boolean } = {}
	local changed = false

	if type(payload.roles) == "table" then
		local knownNames = {}
		for name in pairs(self._roles) do
			knownNames[name] = true
		end
		for _, role in ipairs(payload.roles) do
			if type(role) == "table" and type(role.Name) == "string" then
				knownNames[role.Name] = true
			end
		end
		for _, role in ipairs(payload.roles) do
			local normalized, err = self:_normalizeRole(role, knownNames, true)
			if normalized ~= nil then
				self._roles[normalized.Name] = normalized
				self._customRoles[normalized.Name] = true
				changed = true
			elseif framework ~= nil then
				framework.Log:Warn("PermissionService", "Backend-Rolle verworfen: " .. tostring(err))
			end
		end
	end

	if type(payload.assignments) == "table" then
		for _, assignment in ipairs(payload.assignments) do
			if type(assignment) == "table" then
				local userId = tonumber(assignment.userId)
				if userId ~= nil and userId % 1 == 0 and userId > 0 then
					local rank = nil
					if type(assignment.rank) == "string" then
						local role = self:_findRole(assignment.rank)
						if role ~= nil then
							rank = role.Name
						end
					end
					self._backendAssignments[userId] = {
						rank = rank,
						grants = copyList(assignment.grants),
						revokes = copyList(assignment.revokes),
					}
					affected[userId] = true
					changed = true
				end
			end
		end
	end

	if changed then
		self._version += 1
		self._rolePermissionCache = {}
		self:_rebuildRoleIndex()
		if type(payload.roles) == "table" then
			self:_saveRoles()
		end
		for userId in pairs(affected) do
			self:_notifyChanged(userId)
		end
	end

	return true
end

PermissionService.SyncFromBackend = PermissionService.ApplyBackendSync

function PermissionService:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	self._userCache = {}
	self._groupCache = {}
	self._ownerCache = {}
	self._rolePermissionCache = {}
	self.Changed:DisconnectAll()
end

return PermissionService
]=])
add("ServerScriptService/Headcraft/Core/PlayerService", "ModuleScript", [=[
--!nonstrict
-- PlayerService: Sitzungsdaten, Join/Leave-Lebenszyklus, Bancheck und
-- Spielerauswahl für Commands und UI. Kein Loop pro Spieler.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Maid = require(Shared.Utilities.Maid)
local Util = require(Shared.Utilities.Util)

local PlayerService = {
	Name = "PlayerService",
	Dependencies = {},
}

local framework: any
local maid: any

local function normalizeExecutorId(executor: any): number?
	if typeof(executor) == "Instance" and executor:IsA("Player") then
		return executor.UserId
	end
	if type(executor) == "number" and executor % 1 == 0 and executor > 0 then
		return executor
	end
	return nil
end

local function copySession(session: any): any
	return {
		userId = session.userId,
		name = session.name,
		displayName = session.displayName,
		joinedAt = session.joinedAt,
		accountAge = session.accountAge,
		ping = session.ping,
		frozen = session.frozen,
		muted = session.muted,
	}
end

function PlayerService:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	self._sessions = {}
end

function PlayerService:Start()
	maid:Give(Players.PlayerAdded:Connect(function(player: Player)
		self:_onPlayerAdded(player)
	end))
	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		self:_onPlayerRemoving(player)
	end))

	-- Spieler, die vor dem Start des Services bereits verbunden waren.
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			self:_onPlayerAdded(player)
		end)
	end
end

function PlayerService:_isBanned(player: Player): any?
	local banService = framework and framework:TryGetService("BanService")
	if banService == nil or type(banService.CheckBan) ~= "function" then
		return nil
	end
	local success, record = pcall(function()
		return banService:CheckBan(player.UserId)
	end)
	if success and type(record) == "table" then
		return record
	end
	return nil
end

function PlayerService:_onPlayerAdded(player: Player)
	if self._sessions[player.UserId] ~= nil then
		return
	end

	local record = self:_isBanned(player)
	if record ~= nil then
		local reason = type(record.Reason) == "string" and record.Reason ~= "" and record.Reason or "Kein Grund angegeben."
		if framework ~= nil then
			framework.Log:Write("Security", "Warn", "PlayerService", "Gebannter Spieler abgewiesen.", {
				userId = player.UserId,
				name = player.Name,
				reason = reason,
			})
		end
		if player.Parent ~= nil then
			player:Kick("Du bist von diesem Server gebannt.\nGrund: " .. Util.truncate(reason, 200))
		end
		return
	end
	self._sessions[player.UserId] = {
		userId = player.UserId,
		name = player.Name,
		displayName = player.DisplayName,
		joinedAt = os.time(),
		accountAge = player.AccountAge,
		ping = 0,
		frozen = false,
		muted = false,
	}

	local eventService = framework and framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.PlayerJoined, { userId = player.UserId, name = player.Name })
	end
end

function PlayerService:_onPlayerRemoving(player: Player)
	local session = self._sessions[player.UserId]
	if session == nil then
		return
	end
	self._sessions[player.UserId] = nil

	local sessionSeconds = math.max(0, os.time() - (tonumber(session.joinedAt) or os.time()))
	local eventService = framework and framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.PlayerLeft, {
			userId = player.UserId,
			name = player.Name,
			sessionSeconds = sessionSeconds,
		})
	end
end

function PlayerService:_isMuted(userId: number): boolean
	local muteService = framework and framework:TryGetService("MuteService")
	if muteService == nil or type(muteService.IsMuted) ~= "function" then
		return false
	end
	local success, muted = pcall(function()
		return muteService:IsMuted(userId)
	end)
	return success and muted == true
end

function PlayerService:GetSession(userId: number): any?
	if type(userId) ~= "number" then
		return nil
	end
	local session = self._sessions[userId]
	if session == nil then
		return nil
	end
	local player = Players:GetPlayerByUserId(userId)
	if player ~= nil then
		local success, ping = pcall(function()
			return player:GetNetworkPing()
		end)
		if success and type(ping) == "number" then
			session.ping = math.floor(ping * 1000 + 0.5)
		end
		session.muted = self:_isMuted(userId)
	end
	return copySession(session)
end

function PlayerService:GetSessions(): { any }
	local result = {}
	for _, session in pairs(self._sessions) do
		table.insert(result, self:GetSession(session.userId) or copySession(session))
	end
	table.sort(result, function(left, right)
		return (left.joinedAt or 0) < (right.joinedAt or 0)
	end)
	return result
end

function PlayerService:SetFrozen(userId: number, frozen: boolean): boolean
	local session = self._sessions[userId]
	if session == nil then
		return false
	end
	session.frozen = frozen == true
	local player = Players:GetPlayerByUserId(userId)
	local remote = framework and framework:TryGetService("RemoteService")
	if player ~= nil and remote ~= nil then
		remote:Push(player, Constants.Channels.Freeze, { frozen = session.frozen })
	end
	return true
end

function PlayerService:IsFrozen(userId: number): boolean
	local session = self._sessions[userId]
	return session ~= nil and session.frozen == true
end

function PlayerService:_hasAdminPanel(userId: number): boolean
	local permissionService = framework and framework:TryGetService("PermissionService")
	if permissionService == nil then
		return false
	end
	local success, allowed = pcall(function()
		return permissionService:Has(userId, Constants.Permissions.AdminPanel)
	end)
	return success and allowed == true
end

function PlayerService:_addUnique(list: { Player }, seen: { [number]: boolean }, player: Player?)
	if player == nil or seen[player.UserId] then
		return
	end
	seen[player.UserId] = true
	table.insert(list, player)
end

function PlayerService:_resolveToken(token: string, executorId: number?, list: { Player }, seen: { [number]: boolean })
	local trimmed = string.gsub(token, "^%s*(.-)%s*$", "%1")
	if trimmed == "" then
		return
	end
	local lower = string.lower(trimmed)

	if lower == "me" then
		if executorId ~= nil then
			self:_addUnique(list, seen, Players:GetPlayerByUserId(executorId))
		end
		return
	elseif lower == "all" then
		for _, player in ipairs(Players:GetPlayers()) do
			self:_addUnique(list, seen, player)
		end
		return
	elseif lower == "others" then
		for _, player in ipairs(Players:GetPlayers()) do
			if player.UserId ~= executorId then
				self:_addUnique(list, seen, player)
			end
		end
		return
	elseif lower == "random" then
		local candidates = {}
		for _, player in ipairs(Players:GetPlayers()) do
			if player.UserId ~= executorId then
				table.insert(candidates, player)
			end
		end
		if #candidates == 0 then
			for _, player in ipairs(Players:GetPlayers()) do
				table.insert(candidates, player)
			end
		end
		if #candidates > 0 then
			self:_addUnique(list, seen, candidates[math.random(1, #candidates)])
		end
		return
	elseif lower == "admins" or lower == "nonadmins" then
		local wantAdmins = lower == "admins"
		for _, player in ipairs(Players:GetPlayers()) do
			if self:_hasAdminPanel(player.UserId) == wantAdmins then
				self:_addUnique(list, seen, player)
			end
		end
		return
	end

	if string.sub(trimmed, 1, 1) == "@" then
		local partial = string.lower(string.sub(trimmed, 2))
		if partial == "" then
			return
		end
		for _, player in ipairs(Players:GetPlayers()) do
			if string.sub(string.lower(player.DisplayName), 1, #partial) == partial then
				self:_addUnique(list, seen, player)
			end
		end
		return
	end

	local asNumber = tonumber(trimmed)
	if asNumber ~= nil and asNumber % 1 == 0 and asNumber > 0 then
		local player = Players:GetPlayerByUserId(asNumber)
		if player ~= nil then
			self:_addUnique(list, seen, player)
			return
		end
		for _, candidate in ipairs(Players:GetPlayers()) do
			if candidate.UserId == asNumber then
				self:_addUnique(list, seen, candidate)
				return
			end
		end
	end

	local partial = lower
	for _, player in ipairs(Players:GetPlayers()) do
		if string.sub(string.lower(player.Name), 1, #partial) == partial
			or string.sub(string.lower(player.DisplayName), 1, #partial) == partial then
			self:_addUnique(list, seen, player)
		end
	end
end

function PlayerService:FindPlayers(query: string, executor: any): { Player }
	local list: { Player } = {}
	local seen: { [number]: boolean } = {}
	if type(query) ~= "string" or query == "" then
		return list
	end
	local executorId = normalizeExecutorId(executor)

	local tokens = string.split(query, ",")
	if #tokens > 1 then
		for _, token in ipairs(tokens) do
			self:_resolveToken(token, executorId, list, seen)
		end
		return list
	end

	self:_resolveToken(query, executorId, list, seen)
	return list
end

function PlayerService:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	self._sessions = {}
end

return PlayerService
]=])
add("ServerScriptService/Headcraft/Core/RemoteService", "ModuleScript", [=[
--!nonstrict
-- RemoteService: einzige Schnittstelle zwischen Client und Server.
-- Jeder Eingang wird typgeprüft, größenbegrenzt, ratenbegrenzt und – falls
-- gefordert – serverseitig gegen eine Permission geprüft. Alles, was vom
-- Client kommt, gilt als nicht vertrauenswürdig.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local RateLimiter = require(Shared.Utilities.RateLimiter)
local Maid = require(Shared.Utilities.Maid)

local RemoteService = {
	Name = "RemoteService",
	Dependencies = {},
}

-- Grenzen für Client-Eingaben laut Vertrag (§3).
local INPUT_LIMITS = {
	maxString = 500,
	maxEntries = 50,
	maxDepth = 3,
}

-- Grenzen für Server-Pushes (etwas großzügiger, aber weiterhin begrenzt).
local PUSH_LIMITS = {
	maxString = 4000,
	maxEntries = 200,
	maxDepth = 6,
	maxBytes = 60000,
}

-- Ratenbegrenzung pro Spieler.
local RATE_LIMITS = {
	Command = { limit = 10, window = 10 },
	Request = { limit = 30, window = 10 },
	Autocomplete = { limit = 20, window = 5 },
	ClientReport = { limit = 20, window = 10 },
}

local ALLOWED_CHANNELS: { [string]: boolean } = {}
for _, channel in pairs(Constants.Channels) do
	ALLOWED_CHANNELS[channel] = true
end

local framework: any
local maid: any

local function validateValue(value: any, depth: number, limits: any): (boolean, string?)
	local valueType = type(value)
	if valueType == "nil" then
		return true
	elseif valueType == "string" then
		if #value > limits.maxString then
			return false, "Text überschreitet das Größenlimit."
		end
	elseif valueType == "number" or valueType == "boolean" then
		return true
	elseif valueType == "table" then
		if depth >= limits.maxDepth then
			return false, "Tabelle ist zu tief verschachtelt."
		end
		local count = 0
		for key, child in pairs(value) do
			count += 1
			if count > limits.maxEntries then
				return false, "Tabelle enthält zu viele Einträge."
			end
			local keyType = type(key)
			if keyType ~= "string" and keyType ~= "number" then
				return false, "Ungültiger Tabellenschlüssel."
			end
			local ok, err = validateValue(child, depth + 1, limits)
			if not ok then
				return false, err
			end
		end
	else
		return false, "Nicht unterstützter Datentyp."
	end
	return true
end

function RemoteService:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()

	self._requests = {}
	self._commandHandler = nil
	self._autocompleteHandler = nil
	self._clientReportHandler = nil

	self._limiters = {}
	for name, settings in pairs(RATE_LIMITS) do
		self._limiters[name] = RateLimiter.new(settings.limit, settings.window)
	end

	local headcraft = ReplicatedStorage:FindFirstChild("Headcraft")
	if headcraft == nil then
		headcraft = Instance.new("Folder")
		headcraft.Name = "Headcraft"
		headcraft.Parent = ReplicatedStorage
	end

	local remotes = headcraft:FindFirstChild("Remotes")
	if remotes == nil then
		remotes = Instance.new("Folder")
		remotes.Name = "Remotes"
		remotes.Parent = headcraft
	end
	self._remotes = remotes

	local function ensure(className: string, name: string)
		local instance = remotes:FindFirstChild(name)
		if instance ~= nil and not instance:IsA(className) then
			instance:Destroy()
			instance = nil
		end
		if instance == nil then
			instance = Instance.new(className)
			instance.Name = name
			instance.Parent = remotes
		end
		return instance
	end

	self._commandRemote = ensure("RemoteFunction", Constants.RemoteNames.Command)
	self._requestRemote = ensure("RemoteFunction", Constants.RemoteNames.Request)
	self._autocompleteRemote = ensure("RemoteFunction", Constants.RemoteNames.Autocomplete)
	self._pushRemote = ensure("RemoteEvent", Constants.RemoteNames.Push)
	self._clientReportRemote = ensure("RemoteEvent", Constants.RemoteNames.ClientReport)

	self:_bindRemotes()

	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		for _, limiter in pairs(self._limiters) do
			limiter:Reset(player.UserId)
		end
	end))
end

function RemoteService:_bindRemotes()
	local self_ = self

	self._requestRemote.OnServerInvoke = function(player: Player, action: any, args: any)
		return self_:_handleRequest(player, action, args)
	end

	self._commandRemote.OnServerInvoke = function(player: Player, text: any)
		return self_:_handleCommand(player, text)
	end

	self._autocompleteRemote.OnServerInvoke = function(player: Player, text: any)
		return self_:_handleAutocomplete(player, text)
	end

	maid:Give(self._clientReportRemote.OnServerEvent:Connect(function(player: Player, kind: any, data: any)
		self_:_handleClientReport(player, kind, data)
	end))
end

function RemoteService:_reportAbuse(player: Player, kind: string, detail: string?)
	if framework == nil then
		return
	end
	local eventService = framework:TryGetService("EventService")
	if eventService ~= nil then
		eventService:Fire(Constants.Events.SecurityAlert, {
			userId = player.UserId,
			kind = "RemoteAbuse",
			message = "Client hat das Limit für " .. kind .. " überschritten.",
			data = { remote = kind, detail = detail },
		})
	end
	local detectionManager = framework:TryGetService("DetectionManager")
	if detectionManager ~= nil and type(detectionManager.Report) == "function" then
		pcall(function()
			detectionManager:Report(player.UserId, "Remote", "Low", 0.3, {
				Remote = kind,
				Detail = detail or "Rate-Limit",
			})
		end)
	end
end

function RemoteService:_checkRate(kind: string, player: Player): boolean
	local limiter = self._limiters[kind]
	if limiter == nil then
		return true
	end
	if not limiter:Check(player.UserId) then
		self:_reportAbuse(player, kind, "Rate-Limit")
		return false
	end
	return true
end

function RemoteService:OnRequest(action: string, permission: string?, handler: (Player, any) -> any): boolean
	if type(action) ~= "string" or #action == 0 or #action > 64 or not string.match(action, "^[%w_]+$") then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Ungültiger Aktionsname für OnRequest abgelehnt.")
		end
		return false
	end
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnRequest benötigt eine Handler-Funktion.")
		end
		return false
	end
	if permission ~= nil and (type(permission) ~= "string" or #permission == 0) then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Ungültige Permission für OnRequest abgelehnt.")
		end
		return false
	end
	if self._requests[action] ~= nil and framework ~= nil then
		framework.Log:Warn("RemoteService", "Aktion " .. action .. " wird überschrieben.")
	end
	self._requests[action] = { permission = permission, handler = handler }
	return true
end

function RemoteService:OnCommand(handler: (Player, string) -> any)
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnCommand benötigt eine Handler-Funktion.")
		end
		return false
	end
	self._commandHandler = handler
	return true
end

function RemoteService:OnAutocomplete(handler: (Player, string) -> any)
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnAutocomplete benötigt eine Handler-Funktion.")
		end
		return false
	end
	self._autocompleteHandler = handler
	return true
end

function RemoteService:OnClientReport(handler: (Player, string, any) -> ())
	if type(handler) ~= "function" then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "OnClientReport benötigt eine Handler-Funktion.")
		end
		return false
	end
	self._clientReportHandler = handler
	return true
end

function RemoteService:_handleRequest(player: Player, action: any, args: any)
	if not self:_checkRate("Request", player) then
		return { ok = false, error = "Zu viele Anfragen. Bitte warte einen Moment." }
	end
	if type(action) ~= "string" or #action == 0 or #action > 64 then
		return { ok = false, error = "Ungültige Aktion." }
	end
	if args ~= nil then
		if type(args) ~= "table" then
			self:_reportAbuse(player, "Request", "Ungültiges Argumentformat")
			return { ok = false, error = "Ungültige Argumente." }
		end
		local ok, err = validateValue(args, 0, INPUT_LIMITS)
		if not ok then
			self:_reportAbuse(player, "Request", err)
			return { ok = false, error = err or "Ungültige Argumente." }
		end
	end

	local entry = self._requests[action]
	if entry == nil then
		return { ok = false, error = "Unbekannte Aktion." }
	end

	if entry.permission ~= nil then
		local permissionService = framework and framework:TryGetService("PermissionService")
		if permissionService == nil then
			return { ok = false, error = "Das Berechtigungssystem ist nicht verfügbar." }
		end
		local allowed = false
		local success, result = pcall(function()
			return permissionService:Has(player, entry.permission)
		end)
		if success then
			allowed = result == true
		end
		if not allowed then
			if framework ~= nil then
				framework.Log:Write("Security", "Warn", "RemoteService", "Permission verweigert: " .. action, {
					userId = player.UserId,
					permission = entry.permission,
				})
			end
			return { ok = false, error = "Keine Berechtigung." }
		end
	end

	local success, result = pcall(entry.handler, player, args)
	if not success then
		if framework ~= nil then
			framework.Log:Error("RemoteService", "Handler für " .. action .. " fehlgeschlagen: " .. tostring(result))
		end
		return { ok = false, error = "Anfrage fehlgeschlagen." }
	end

	-- Handler dürfen einen bereits geformten Fehler zurückgeben.
	if type(result) == "table" and result.ok == false and type(result.error) == "string" then
		return result
	end

	local encoded, encodeErr = pcall(function()
		return HttpService:JSONEncode({ data = result })
	end)
	if not encoded then
		if framework ~= nil then
			framework.Log:Error("RemoteService", "Antwort für " .. action .. " ist nicht serialisierbar: " .. tostring(encodeErr))
		end
		return { ok = false, error = "Antwort konnte nicht übertragen werden." }
	end

	return { ok = true, data = result }
end

function RemoteService:_handleCommand(player: Player, text: any)
	if not self:_checkRate("Command", player) then
		return { success = false, message = "Zu viele Befehle. Bitte warte einen Moment." }
	end
	if type(text) ~= "string" or #text == 0 or #text > INPUT_LIMITS.maxString then
		self:_reportAbuse(player, "Command", "Ungültiger Befehlstext")
		return { success = false, message = "Der Befehl ist ungültig oder zu lang." }
	end
	local handler = self._commandHandler
	if handler == nil then
		return { success = false, message = "Das Befehlssystem ist noch nicht bereit." }
	end

	local success, result = pcall(handler, player, text)
	if not success then
		if framework ~= nil then
			framework.Log:Error("RemoteService", "Command-Handler fehlgeschlagen: " .. tostring(result))
		end
		return { success = false, message = "Der Befehl konnte nicht ausgeführt werden." }
	end
	if type(result) ~= "table" or type(result.success) ~= "boolean" or type(result.message) ~= "string" then
		return { success = false, message = "Ungültige Antwort des Befehlssystems." }
	end
	return result
end

function RemoteService:_handleAutocomplete(player: Player, text: any)
	if not self:_checkRate("Autocomplete", player) then
		return { suggestions = {} }
	end
	if type(text) ~= "string" or #text > INPUT_LIMITS.maxString then
		return { suggestions = {} }
	end
	local handler = self._autocompleteHandler
	if handler == nil then
		return { suggestions = {} }
	end

	local success, result = pcall(handler, player, text)
	if not success then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Autocomplete-Handler fehlgeschlagen: " .. tostring(result))
		end
		return { suggestions = {} }
	end
	if type(result) ~= "table" or type(result.suggestions) ~= "table" then
		return { suggestions = {} }
	end

	local suggestions = {}
	for _, item in ipairs(result.suggestions) do
		if #suggestions >= 50 then
			break
		end
		if type(item) == "table" and type(item.text) == "string" and type(item.display) == "string" then
			if #item.text <= 200 and #item.display <= 200 then
				local description = nil
				if type(item.description) == "string" then
					description = string.sub(item.description, 1, 200)
				end
				table.insert(suggestions, { text = item.text, display = item.display, description = description })
			end
		end
	end
	return { suggestions = suggestions }
end

function RemoteService:_handleClientReport(player: Player, kind: any, data: any)
	if not self:_checkRate("ClientReport", player) then
		return
	end
	if type(kind) ~= "string" or #kind == 0 or #kind > 64 then
		self:_reportAbuse(player, "ClientReport", "Ungültiger Meldungstyp")
		return
	end
	if type(data) ~= "table" then
		self:_reportAbuse(player, "ClientReport", "Ungültige Meldedaten")
		return
	end
	local ok, err = validateValue(data, 0, INPUT_LIMITS)
	if not ok then
		self:_reportAbuse(player, "ClientReport", err)
		return
	end
	local handler = self._clientReportHandler
	if handler == nil then
		return
	end
	local success, handlerErr = pcall(handler, player, kind, data)
	if not success and framework ~= nil then
		framework.Log:Warn("RemoteService", "ClientReport-Handler fehlgeschlagen: " .. tostring(handlerErr))
	end
end

function RemoteService:_validatePushPayload(channel: string, payload: any): boolean
	if not ALLOWED_CHANNELS[channel] then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Unbekannter Push-Kanal abgelehnt: " .. tostring(channel))
		end
		return false
	end
	if type(payload) ~= "table" then
		return false
	end
	local ok, err = validateValue(payload, 0, PUSH_LIMITS)
	if not ok then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Push-Payload für " .. channel .. " abgelehnt: " .. tostring(err))
		end
		return false
	end
	local encoded, json = pcall(function()
		return HttpService:JSONEncode(payload)
	end)
	if not encoded or type(json) ~= "string" or #json > PUSH_LIMITS.maxBytes then
		if framework ~= nil then
			framework.Log:Warn("RemoteService", "Push-Payload für " .. channel .. " ist zu groß.")
		end
		return false
	end
	return true
end

function RemoteService:Push(player: Player, channel: string, payload: any)
	if player == nil or not player:IsA("Player") then
		return
	end
	if player.Parent == nil then
		return
	end
	if type(channel) ~= "string" or not self:_validatePushPayload(channel, payload) then
		return
	end
	self._pushRemote:FireClient(player, channel, payload)
end

function RemoteService:PushToPermission(permission: string, channel: string, payload: any)
	if type(permission) ~= "string" or #permission == 0 then
		return
	end
	if type(channel) ~= "string" or not self:_validatePushPayload(channel, payload) then
		return
	end
	local permissionService = framework and framework:TryGetService("PermissionService")
	if permissionService == nil then
		return
	end
	for _, player in ipairs(Players:GetPlayers()) do
		local allowed = false
		local success, result = pcall(function()
			return permissionService:Has(player, permission)
		end)
		if success then
			allowed = result == true
		end
		if allowed then
			self._pushRemote:FireClient(player, channel, payload)
		end
	end
end

function RemoteService:PushAll(channel: string, payload: any)
	if type(channel) ~= "string" or not self:_validatePushPayload(channel, payload) then
		return
	end
	for _, player in ipairs(Players:GetPlayers()) do
		self._pushRemote:FireClient(player, channel, payload)
	end
end

function RemoteService:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	if self._requestRemote ~= nil then
		self._requestRemote.OnServerInvoke = nil
	end
	if self._commandRemote ~= nil then
		self._commandRemote.OnServerInvoke = nil
	end
	if self._autocompleteRemote ~= nil then
		self._autocompleteRemote.OnServerInvoke = nil
	end
	self._requests = {}
	self._commandHandler = nil
	self._autocompleteHandler = nil
	self._clientReportHandler = nil
end

return RemoteService
]=])
add("ServerScriptService/Headcraft/Moderation/BanService", "ModuleScript", [=[
--!nonstrict
-- BanService: persistente Bans über DataService und zusätzlich über die
-- Roblox-Ban-API. CheckBan wird von PlayerService beim Join verwendet.
-- Alle Aktionen erzeugen einen ModerationRecord, landen in der History und
-- feuern das ModerationAction-Event.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)

local BanService = {
	Name = "BanService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_Bans"
local MAX_ACTIVE_CACHE = 500
local MAX_REASON = 500
local MAX_API_REASON = 200
local MAX_DURATION = 315360000 -- 10 Jahre; gröbere Werte sind Eingabefehler.

local framework: any
local activeRing = Ring.new(MAX_ACTIVE_CACHE)
local activeByUser: { [number]: any } = {}

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("ban-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

-- Offline-Ziele dürfen zusätzlich als Name übergeben werden (Auflösung serverseitig).
local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeModeratorId(value: any): number?
	if value == 0 then
		return 0
	end
	return normalizeUserId(value)
end

local ALLOWED_SOURCE = {
	Command = true, AntiCheat = true, Backend = true, UI = true,
}

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function makeRecord(recordType: string, userId: number, moderatorId: number,
	reason: any, expiresAt: number?, source: any): any
	local text = type(reason) == "string" and reason or "Kein Grund angegeben."
	if text == "" then
		text = "Kein Grund angegeben."
	end
	return {
		Id = newId(),
		Type = recordType,
		UserId = userId,
		ModeratorId = moderatorId,
		Reason = Util.truncate(text, MAX_REASON),
		Timestamp = os.time(),
		ExpiresAt = expiresAt,
		Source = normalizeSource(source),
	}
end

local function copyRecord(record: any): any
	if type(record) ~= "table" then
		return nil
	end
	return Util.deepCopy(record)
end

local function isValidStoredRecord(record: any, userId: number): boolean
	return type(record) == "table"
		and (record.Type == "Ban" or record.Type == "TempBan")
		and type(record.UserId) == "number" and record.UserId == userId
		and type(record.Timestamp) == "number"
end

local function isExpired(record: any): boolean
	return type(record.ExpiresAt) == "number" and record.ExpiresAt <= os.time()
end

local function publish(record: any)
	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "BanService",
			string.format("%s gegen UserId %d: %s", tostring(record.Type), record.UserId, tostring(record.Reason)),
			{ userId = record.UserId, moderatorId = record.ModeratorId, source = record.Source })
	end
end

local function canTarget(moderatorId: number, userId: number, permission: string): (boolean, string?)
	if moderatorId == 0 then
		return true -- Systemaktion (Backend/AntiCheat) läuft ohne Spieler-Kontext.
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local okPermission, allowed = pcall(function()
		return permissionService:Has(moderatorId, permission)
	end)
	if not okPermission or allowed ~= true then
		return false, "Dir fehlt die Berechtigung " .. permission .. "."
	end
	local okTarget, canHit = pcall(function()
		return permissionService:CanTarget(moderatorId, userId)
	end)
	if not okTarget or canHit ~= true then
		return false, "Du darfst dieses Ziel nicht bearbeiten."
	end
	return true
end

local function addHistory(record: any)
	local history = getService("HistoryService")
	if history ~= nil and type(history.Add) == "function" then
		pcall(function()
			history:Add(record)
		end)
	end
end

local function notifyPlayer(userId: number, record: any)
	local player = Players:GetPlayerByUserId(userId)
	if player == nil or player.Parent == nil then
		return
	end
	if record.Type == "Unban" then
		return
	end
	local reason = Util.truncate(record.Reason, 200)
	local message = record.Type == "TempBan"
		and ("Du bist temporär gebannt.\nGrund: " .. reason)
		or ("Du bist von diesem Server gebannt.\nGrund: " .. reason)
	pcall(function()
		player:Kick(message)
	end)
end

local function callRobloxBan(userId: number, duration: number?, reason: string): (boolean, string?)
	if type(Players.BanAsync) ~= "function" then
		return true, "Die Roblox-Ban-API ist auf dieser Experience nicht verfügbar."
	end
	local params = {
		UserIds = { userId },
		ApplyToUniverse = true,
		Duration = (type(duration) == "number" and duration > 0) and math.floor(duration) or -1, -- -1 = permanent (Roblox Ban API)
		DisplayReason = Util.truncate(reason, MAX_API_REASON),
		PrivateReason = Util.truncate(reason, MAX_API_REASON),
		ExcludeAltAccounts = false,
	}
	local ok, err = pcall(function()
		return Players:BanAsync(params)
	end)
	if not ok then
		return false, tostring(err)
	end
	return true, nil
end

local function callRobloxUnban(userId: number): (boolean, string?)
	if type(Players.UnbanAsync) ~= "function" then
		return true, "Die Roblox-Ban-API ist auf dieser Experience nicht verfügbar."
	end
	local ok, err = pcall(function()
		return Players:UnbanAsync({ UserIds = { userId }, ApplyToUniverse = true })
	end)
	if not ok then
		return false, tostring(err)
	end
	return true, nil
end

function BanService:Init(currentFramework: any)
	framework = currentFramework
	activeRing = Ring.new(MAX_ACTIVE_CACHE)
	activeByUser = {}
end

function BanService:Start()
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("BanService", "Ban-Speicher bereit", { store = STORE, cache = MAX_ACTIVE_CACHE })
	end
end

-- Gibt den aktiven Ban zurück. Abgelaufene TempBans gelten als nicht aktiv.
function BanService:CheckBan(userId: number): any?
	local id = normalizeUserId(userId)
	if id == nil then
		return nil
	end

	local cached = activeByUser[id]
	if cached ~= nil then
		if isExpired(cached) then
			activeByUser[id] = nil
			return nil
		end
		return copyRecord(cached)
	end

	local dataService = getService("DataService")
	if dataService == nil then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("BanService", "DataService fehlt – Bancheck übersprungen", { userId = id })
		end
		return nil
	end

	local ok, okFetched, stored = pcall(function()
		return dataService:Get(STORE, tostring(id))
	end)
	-- DataService:Get liefert (erfolgreich, wert)
	ok = ok and okFetched == true
	if not ok then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("BanService", "Bancheck fehlgeschlagen", { userId = id, error = tostring(stored) })
		end
		return nil
	end
	if not isValidStoredRecord(stored, id) or isExpired(stored) then
		return nil
	end

	activeByUser[id] = stored
	activeRing:Push(stored)
	return copyRecord(stored)
end

-- Alle in dieser Session bekannten, noch aktiven Bans (neueste zuerst).
function BanService:GetActiveBans(): { any }
	local result = {}
	local seen = {}
	for _, record in ipairs(activeRing:ToArray(true)) do
		local id = type(record.UserId) == "number" and record.UserId or nil
		if id ~= nil and not seen[id] and isValidStoredRecord(record, id) and not isExpired(record) then
			seen[id] = true
			local copy = copyRecord(record)
			if copy ~= nil then
				table.insert(result, copy)
			end
		end
		if #result >= MAX_ACTIVE_CACHE then
			break
		end
	end
	return result
end

-- Bekannte Ban-Einträge eines Users aus dem Session-Cache (neueste zuerst).
function BanService:GetBans(userId: number): { any }
	local id = normalizeUserId(userId)
	if id == nil then
		return {}
	end
	local record = activeByUser[id]
	if record == nil or isExpired(record) then
		return {}
	end
	local copy = copyRecord(record)
	return copy ~= nil and { copy } or {}
end

function BanService:Ban(moderatorId: any, userId: any, reason: any,
	durationSeconds: number?, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end

	local duration: number? = nil
	if durationSeconds ~= nil then
		if type(durationSeconds) ~= "number" or durationSeconds ~= durationSeconds
			or durationSeconds <= 0 or durationSeconds > MAX_DURATION then
			return false, "Ungültige Ban-Dauer."
		end
		duration = math.floor(durationSeconds)
	end

	if modId == targetId then
		return false, "Du kannst dich nicht selbst bannen."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.PlayerBan)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local now = os.time()
	local expiresAt = duration ~= nil and now + duration or nil
	local record = makeRecord(duration ~= nil and "TempBan" or "Ban", targetId, modId, reason, expiresAt, source)

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end
	local saved = false
	pcall(function()
		saved = dataService:Set(STORE, tostring(targetId), record)
	end)
	if saved ~= true then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Error("BanService", "Ban konnte nicht gespeichert werden", { userId = targetId })
		end
		return false, "Der Ban konnte nicht gespeichert werden."
	end

	activeByUser[targetId] = record
	activeRing:Push(record)

	local apiOk, apiError = callRobloxBan(targetId, duration, record.Reason)
	if not apiOk and framework ~= nil and framework.Log ~= nil then
		framework.Log:Warn("BanService", "Roblox-Ban-API abgelehnt – lokaler Ban bleibt aktiv", {
			userId = targetId, error = apiError,
		})
	end

	addHistory(record)
	publish(record)
	notifyPlayer(targetId, record)

	local label = duration ~= nil and ("Temporär gebannt (" .. Util.formatDuration(duration) .. ")") or "Permanent gebannt"
	return true, label .. ": UserId " .. tostring(targetId) .. "."
end

function BanService:Unban(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.PlayerBan)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end
	-- Nicht gebannt: trotzdem bei Roblox aufheben (Ban kann im Creator Hub gesetzt worden sein),
	-- aber ehrlich melden, dass Headcraft keinen aktiven Ban kannte.
	if self:CheckBan(targetId) == nil then
		local apiOk = callRobloxUnban(targetId)
		return false, "Spieler " .. tostring(targetId) .. " ist nicht gebannt"
			.. (apiOk and " (ein eventueller Roblox-Ban wurde trotzdem aufgehoben)." or ".")
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end
	local removed = false
	pcall(function()
		removed = dataService:Remove(STORE, tostring(targetId))
	end)
	if removed ~= true then
		return false, "Der Ban konnte nicht entfernt werden."
	end

	activeByUser[targetId] = nil

	local apiOk, apiError = callRobloxUnban(targetId)
	if not apiOk and framework ~= nil and framework.Log ~= nil then
		framework.Log:Warn("BanService", "Roblox-Unban-API abgelehnt", { userId = targetId, error = apiError })
	end

	local record = makeRecord("Unban", targetId, modId, reason, nil, source)
	addHistory(record)
	publish(record)
	return true, "Ban für UserId " .. tostring(targetId) .. " aufgehoben."
end

function BanService:Destroy()
	activeRing:Clear()
	table.clear(activeByUser)
	framework = nil
end

return BanService
]=])
add("ServerScriptService/Headcraft/Moderation/HistoryService", "ModuleScript", [=[
--!nonstrict
-- HistoryService: zentraler, begrenzter Verlauf aller Moderationsaktionen.
-- Registriert zusätzlich die Request-Aktionen GetPlayerProfile und
-- GetModeration für die Admin-Oberfläche. Client-Argumente werden hier
-- erneut geprüft, auch wenn RemoteService schon validiert und Rechte prüft.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Ring = require(Shared.Utilities.Ring)
local Util = require(Shared.Utilities.Util)

local HistoryService = {
	Name = "HistoryService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_History"
local KEY_RECENT = "Recent"
local CAPACITY = 1000
local DISK_CAPACITY = 500
local DEFAULT_LIMIT = 100
local MAX_LIMIT = 500
local MAX_REASON = 500

local framework: any
local ring = Ring.new(CAPACITY)

local ALLOWED_TYPES = {
	Ban = true, TempBan = true, Unban = true,
	Warn = true, Kick = true, Mute = true, Unmute = true,
}
local ALLOWED_SOURCE = { Command = true, AntiCheat = true, Backend = true, UI = true }
local ALLOWED_KINDS = { Bans = true, Warnings = true, Mutes = true, History = true }

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("history-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function sanitizeRecord(record: any): any?
	if type(record) ~= "table" or not ALLOWED_TYPES[record.Type] then
		return nil
	end
	local userId = normalizeUserId(record.UserId)
	local moderatorId = record.ModeratorId
	if userId == nil then
		return nil
	end
	if type(moderatorId) ~= "number" or moderatorId < 0 or moderatorId % 1 ~= 0 then
		moderatorId = 0
	end
	local timestamp = type(record.Timestamp) == "number" and record.Timestamp or os.time()
	local expiresAt = type(record.ExpiresAt) == "number" and record.ExpiresAt or nil
	local reason = type(record.Reason) == "string" and record.Reason or "Kein Grund angegeben."
	return {
		Id = type(record.Id) == "string" and record.Id or newId(),
		Type = record.Type,
		UserId = userId,
		ModeratorId = moderatorId,
		Reason = Util.truncate(reason, MAX_REASON),
		Timestamp = timestamp,
		ExpiresAt = expiresAt,
		Source = normalizeSource(record.Source),
	}
end

local function clampLimit(limit: any): number
	if type(limit) ~= "number" or limit ~= limit then
		return DEFAULT_LIMIT
	end
	return math.clamp(math.floor(limit), 1, MAX_LIMIT)
end

function HistoryService:Init(currentFramework: any)
	framework = currentFramework
	ring = Ring.new(CAPACITY)
end

function HistoryService:Start()
	local dataService = getService("DataService")
	if dataService ~= nil then
		local ok, okFetched, stored = pcall(function()
			return dataService:Get(STORE, KEY_RECENT)
		end)
		-- DataService:Get liefert (erfolgreich, wert)
		ok = ok and okFetched == true
		if ok and type(stored) == "table" then
			local starting = math.max(0, #stored - CAPACITY + 1)
			for index = starting, #stored do
				local record = sanitizeRecord(stored[index])
				if record ~= nil then
					ring:Push(record)
				end
			end
		end
	end

	local remote = getService("RemoteService")
	if remote == nil then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("HistoryService", "RemoteService fehlt – Moderations-Requests sind deaktiviert.")
		end
		return
	end

	remote:OnRequest("GetPlayerProfile", Constants.Permissions.AdminPanel, function(player: Player, args: any)
		return self:_getPlayerProfile(player, args)
	end)
	remote:OnRequest("GetModeration", Constants.Permissions.ModerationViewHistory, function(player: Player, args: any)
		return self:_getModeration(player, args)
	end)

	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("HistoryService", "Moderations-Requests registriert", { store = STORE, capacity = CAPACITY })
	end
end

function HistoryService:Add(record: any): boolean
	local clean = sanitizeRecord(record)
	if clean == nil then
		return false
	end
	ring:Push(clean)

	local dataService = getService("DataService")
	if dataService ~= nil then
		pcall(function()
			dataService:Update(STORE, KEY_RECENT, function(old: any)
				local list = type(old) == "table" and old or {}
				local result = {}
				for _, entry in ipairs(list) do
					local existing = sanitizeRecord(entry)
					if existing ~= nil then
						table.insert(result, existing)
					end
				end
				table.insert(result, clean)
				while #result > DISK_CAPACITY do
					table.remove(result, 1)
				end
				return result
			end)
		end)
	end
	return true
end

function HistoryService:Get(userId: any, limit: any): { any }
	local id = normalizeUserId(userId)
	if id == nil then
		return {}
	end
	local max = clampLimit(limit)
	local result = {}
	for _, entry in ipairs(ring:ToArray(true)) do
		if entry.UserId == id then
			table.insert(result, Util.deepCopy(entry))
			if #result >= max then
				break
			end
		end
	end
	return result
end

function HistoryService:GetRecent(limit: any): { any }
	local max = clampLimit(limit)
	local result = {}
	for _, entry in ipairs(ring:ToArray(true)) do
		table.insert(result, Util.deepCopy(entry))
		if #result >= max then
			break
		end
	end
	return result
end

function HistoryService:Clear(moderatorId: any): boolean
	local modId = normalizeUserId(moderatorId)
	if moderatorId ~= 0 and modId == nil then
		return false
	end
	if modId ~= nil and modId > 0 then
		local permissionService = getService("PermissionService")
		if permissionService == nil then
			return false
		end
		local ok, allowed = pcall(function()
			return permissionService:Has(modId, Constants.Permissions.LogsManage)
		end)
		if not ok or allowed ~= true then
			return false
		end
	end

	ring:Clear()
	local dataService = getService("DataService")
	if dataService ~= nil then
		pcall(function()
			dataService:Remove(STORE, KEY_RECENT)
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "HistoryService", "Moderationsverlauf wurde geleert.", {
			moderatorId = modId or 0,
		})
	end
	return true
end

local function errorResult(message: string): any
	return { ok = false, error = message }
end

function HistoryService:_getPlayerProfile(_player: Player, args: any): any
	if type(args) ~= "table" then
		return errorResult("Ungültige Argumente.")
	end
	local userId = resolveUserId(args.userId)
	if userId == nil then
		return errorResult("Ungültige UserId.")
	end

	local session = nil
	local playerService = getService("PlayerService")
	if playerService ~= nil and type(playerService.GetSession) == "function" then
		local ok, value = pcall(function()
			return playerService:GetSession(userId)
		end)
		if ok and type(value) == "table" then
			session = value
		end
	end
	if session == nil then
		local player = Players:GetPlayerByUserId(userId)
		local name = player ~= nil and player.Name or nil
		if name == nil then
			local okName, value = pcall(function()
				return Players:GetNameFromUserIdAsync(userId)
			end)
			if okName and type(value) == "string" then
				name = value
			end
		end
		session = {
			userId = userId,
			name = name or ("UserId " .. tostring(userId)),
			displayName = player ~= nil and player.DisplayName or name or "Unbekannt",
			joinedAt = nil,
			accountAge = player ~= nil and player.AccountAge or nil,
			ping = nil,
			frozen = false,
			muted = false,
		}
	end

	local muteService = getService("MuteService")
	if muteService ~= nil and type(muteService.IsMuted) == "function" then
		local okMuted, value = pcall(function()
			return muteService:IsMuted(userId)
		end)
		if okMuted then
			session.muted = value == true
		end
	end

	local rank = "Player"
	local permissionService = getService("PermissionService")
	if permissionService ~= nil then
		local okRank, value = pcall(function()
			return permissionService:GetRank(userId)
		end)
		if okRank and type(value) == "table" and type(value.Name) == "string" then
			rank = value.Name
		end
	end
	session.rank = rank

	local warnings = {}
	local warnService = getService("WarnService")
	if warnService ~= nil and type(warnService.GetWarnings) == "function" then
		local okWarnings, value = pcall(function()
			return warnService:GetWarnings(userId)
		end)
		if okWarnings and type(value) == "table" then
			warnings = value
		end
	end

	local bans = {}
	local banService = getService("BanService")
	if banService ~= nil and type(banService.CheckBan) == "function" then
		local okBan, value = pcall(function()
			return banService:CheckBan(userId)
		end)
		if okBan and type(value) == "table" then
			table.insert(bans, value)
		end
	end

	local detections = {}
	local detectionManager = getService("DetectionManager")
	if detectionManager ~= nil and type(detectionManager.GetRecent) == "function" then
		local okDetections, value = pcall(function()
			return detectionManager:GetRecent(50, userId)
		end)
		if okDetections and type(value) == "table" then
			for _, detection in ipairs(value) do
				if type(detection) == "table" and detection.UserId == userId then
					table.insert(detections, detection)
					if #detections >= 50 then
						break
					end
				end
			end
		end
	end

	local riskScore = 0
	local riskManager = getService("RiskManager")
	if riskManager ~= nil and type(riskManager.Get) == "function" then
		local okRisk, value = pcall(function()
			return riskManager:Get(userId)
		end)
		if okRisk and type(value) == "number" then
			riskScore = value
		end
	end

	return {
		session = session,
		rank = rank,
		warnings = warnings,
		bans = bans,
		history = self:Get(userId, 50),
		detections = detections,
		riskScore = riskScore,
		muted = session.muted == true,
	}
end

function HistoryService:_getModeration(_player: Player, args: any): any
	if type(args) ~= "table" or type(args.kind) ~= "string" or not ALLOWED_KINDS[args.kind] then
		return errorResult("Unbekannte Moderationskategorie.")
	end
	local kind = args.kind
	local source = {}

	if kind == "Bans" then
		local banService = getService("BanService")
		if banService ~= nil and type(banService.GetActiveBans) == "function" then
			local ok, value = pcall(function()
				return banService:GetActiveBans()
			end)
			if ok and type(value) == "table" then
				source = value
			end
		end
	elseif kind == "Warnings" then
		local warnService = getService("WarnService")
		if warnService ~= nil and type(warnService.GetAllWarnings) == "function" then
			local ok, value = pcall(function()
				return warnService:GetAllWarnings()
			end)
			if ok and type(value) == "table" then
				source = value
			end
		end
	elseif kind == "Mutes" then
		local muteService = getService("MuteService")
		if muteService ~= nil and type(muteService.GetMutes) == "function" then
			local ok, value = pcall(function()
				return muteService:GetMutes()
			end)
			if ok and type(value) == "table" then
				source = value
			end
		end
	else
		source = self:GetRecent(200)
	end

	local records = {}
	for _, entry in ipairs(source) do
		if type(entry) == "table" then
			table.insert(records, Util.deepCopy(entry))
			if #records >= MAX_LIMIT then
				break
			end
		end
	end
	table.sort(records, function(left, right)
		return (tonumber(left.Timestamp) or 0) > (tonumber(right.Timestamp) or 0)
	end)
	return { kind = kind, records = records }
end

function HistoryService:Destroy()
	ring:Clear()
	framework = nil
end

return HistoryService
]=])
add("ServerScriptService/Headcraft/Moderation/KickService", "ModuleScript", [=[
--!nonstrict
-- KickService: Kickt einen online Spieler mit serverseitiger Rechte- und
-- Zielprüfung. Der ModerationRecord wird vor dem Kick erzeugt, damit die
-- History den Grund auch bei sofortigem Verlassen des Spielers enthält.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local KickService = {
	Name = "KickService",
	Dependencies = { "EventService" },
}

local MAX_REASON = 500
local MAX_KICK_MESSAGE = 200

local framework: any

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("kick-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeModeratorId(value: any): number?
	if value == 0 then
		return 0
	end
	return normalizeUserId(value)
end

local ALLOWED_SOURCE = { Command = true, AntiCheat = true, Backend = true, UI = true }

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function canTarget(moderatorId: number, userId: number): (boolean, string?)
	if moderatorId == 0 then
		return true
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local okPermission, allowed = pcall(function()
		return permissionService:Has(moderatorId, Constants.Permissions.PlayerKick)
	end)
	if not okPermission or allowed ~= true then
		return false, "Dir fehlt die Berechtigung " .. Constants.Permissions.PlayerKick .. "."
	end
	local okTarget, canHit = pcall(function()
		return permissionService:CanTarget(moderatorId, userId)
	end)
	if not okTarget or canHit ~= true then
		return false, "Du darfst dieses Ziel nicht bearbeiten."
	end
	return true
end

local function addHistory(record: any)
	local history = getService("HistoryService")
	if history ~= nil and type(history.Add) == "function" then
		pcall(function()
			history:Add(record)
		end)
	end
end

function KickService:Init(currentFramework: any)
	framework = currentFramework
end

function KickService:Start()
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("KickService", "Kick-Service bereit")
	end
end

function KickService:Kick(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end

	local allowed, denyReason = canTarget(modId, targetId)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local player = Players:GetPlayerByUserId(targetId)
	if player == nil or player.Parent == nil then
		return false, "Der Spieler ist nicht mehr auf dem Server."
	end

	local text = type(reason) == "string" and reason or "Kein Grund angegeben."
	if text == "" then
		text = "Kein Grund angegeben."
	end
	local record = {
		Id = newId(),
		Type = "Kick",
		UserId = targetId,
		ModeratorId = modId,
		Reason = Util.truncate(text, MAX_REASON),
		Timestamp = os.time(),
		ExpiresAt = nil,
		Source = normalizeSource(source),
	}

	addHistory(record)

	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "KickService",
			string.format("Kick gegen %s (UserId %d): %s", player.Name, targetId, record.Reason),
			{ userId = targetId, moderatorId = modId, source = record.Source })
	end

	local prefix = modId == 0 and "Du wurdest vom System gekickt." or "Du wurdest von einem Administrator gekickt."
	pcall(function()
		player:Kick(Util.truncate(prefix .. "\nGrund: " .. record.Reason, MAX_KICK_MESSAGE))
	end)
	return true, "Spieler " .. player.Name .. " wurde gekickt."
end

function KickService:Destroy()
	framework = nil
end

return KickService
]=])
add("ServerScriptService/Headcraft/Moderation/MuteService", "ModuleScript", [=[
--!nonstrict
-- MuteService: Stummschaltung über TextChatService.ShouldDeliverCallback.
-- Der Callback wird auf allen bestehenden und später erstellten TextChannels
-- installiert. Bei Legacy-Chat bleibt nur ein serverseitiger Beobachtungs-
-- Pfad (Legacy-ChatService stellt keinen Zustell-Hook bereit).
-- Aktive Mutes werden im DataStore gespeichert, damit sie einen Serverwechsel
-- überstehen.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Maid = require(Shared.Utilities.Maid)
local Util = require(Shared.Utilities.Util)

local MuteService = {
	Name = "MuteService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_Settings"
local KEY_MUTES = "Mutes"
local MAX_MUTES = 200
local MAX_REASON = 500
local MAX_DURATION = 315360000 -- 10 Jahre.
local LEGACY_NOTICE_COOLDOWN = 5

local framework: any
local maid: any
local muted: { [number]: number } = {} -- UserId → Ablaufzeit (math.huge = permanent)
local installedChannels: { [any]: boolean } = {}
local previousCallbacks: { [any]: any } = {}
local chatConnections: { [number]: any } = {}
local lastLegacyNotice: { [number]: number } = {}

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("mute-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeModeratorId(value: any): number?
	if value == 0 then
		return 0
	end
	return normalizeUserId(value)
end

local ALLOWED_SOURCE = { Command = true, AntiCheat = true, Backend = true, UI = true }

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function makeRecord(recordType: string, userId: number, moderatorId: number,
	reason: any, expiresAt: number?, source: any): any
	local text = type(reason) == "string" and reason or "Kein Grund angegeben."
	if text == "" then
		text = "Kein Grund angegeben."
	end
	return {
		Id = newId(),
		Type = recordType,
		UserId = userId,
		ModeratorId = moderatorId,
		Reason = Util.truncate(text, MAX_REASON),
		Timestamp = os.time(),
		ExpiresAt = expiresAt,
		Source = normalizeSource(source),
	}
end

local function isValidRecord(record: any, userId: number): boolean
	return type(record) == "table"
		and (record.Type == "Mute" or record.Type == "Unmute")
		and type(record.UserId) == "number" and record.UserId == userId
		and type(record.Timestamp) == "number"
end

local function isActive(record: any): boolean
	if type(record) ~= "table" or record.Type ~= "Mute" then
		return false
	end
	return type(record.ExpiresAt) ~= "number" or record.ExpiresAt > os.time()
end

local function currentPrefix(): string
	local config = framework ~= nil and framework.Config or nil
	local admin = type(config) == "table" and config.Admin or nil
	local prefix = type(admin) == "table" and admin.Prefix or nil
	if type(prefix) ~= "string" or prefix == "" then
		return ";"
	end
	return prefix
end

local function hasAdminPanel(userId: number): boolean
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false
	end
	local ok, allowed = pcall(function()
		return permissionService:Has(userId, Constants.Permissions.AdminPanel)
	end)
	return ok and allowed == true
end

local function canTarget(moderatorId: number, userId: number): (boolean, string?)
	if moderatorId == 0 then
		return true
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local okPermission, allowed = pcall(function()
		return permissionService:Has(moderatorId, Constants.Permissions.ModerationMute)
	end)
	if not okPermission or allowed ~= true then
		return false, "Dir fehlt die Berechtigung " .. Constants.Permissions.ModerationMute .. "."
	end
	local okTarget, canHit = pcall(function()
		return permissionService:CanTarget(moderatorId, userId)
	end)
	if not okTarget or canHit ~= true then
		return false, "Du darfst dieses Ziel nicht bearbeiten."
	end
	return true
end

local function publish(record: any)
	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "MuteService",
			string.format("%s gegen UserId %d: %s", tostring(record.Type), record.UserId, tostring(record.Reason)),
			{ userId = record.UserId, moderatorId = record.ModeratorId, source = record.Source })
	end
end

local function addHistory(record: any)
	local history = getService("HistoryService")
	if history ~= nil and type(history.Add) == "function" then
		pcall(function()
			history:Add(record)
		end)
	end
end

local function notifyTarget(userId: number, title: string, message: string)
	local player = Players:GetPlayerByUserId(userId)
	local remote = getService("RemoteService")
	if player ~= nil and player.Parent ~= nil and remote ~= nil then
		pcall(function()
			remote:Push(player, Constants.Channels.Toast, {
				kind = "warning", title = title, message = Util.truncate(message, 300),
			})
		end)
	end
end

-- Teilt dem betroffenen Spieler den Mute-Zustand mit, damit sein Client die Chat-Oberfläche
-- ab- bzw. wieder einschaltet. Rein kosmetisch: Die Zustellung blockiert der Server unabhängig davon
-- über ShouldDeliverCallback, ein manipulierter Client kann also trotzdem nicht chatten.
local function pushMuteState(userId: number)
	local player = Players:GetPlayerByUserId(userId)
	local remote = getService("RemoteService")
	if player == nil or player.Parent == nil or remote == nil then
		return
	end
	local expires = muted[userId]
	local active = expires ~= nil and expires > os.time()
	pcall(function()
		remote:Push(player, Constants.Channels.Mute, {
			muted = active,
			-- Restlaufzeit statt Zeitstempel: Client-Uhren sind nicht verlässlich. -1 = dauerhaft.
			remainingSeconds = active and (expires == math.huge and -1 or math.max(0, expires - os.time())) or 0,
		})
	end)
end

-- Plant das automatische Aufheben eines zeitlich begrenzten Mutes. Greift nur, wenn der Mute in der
-- Zwischenzeit nicht verlängert, ersetzt oder aufgehoben wurde (Vergleich der Ablaufzeit).
local function scheduleExpiry(userId: number, expiresAt: number)
	if expiresAt == math.huge then
		return
	end
	task.delay(math.max(0, expiresAt - os.time()) + 0.5, function()
		if muted[userId] == expiresAt then
			muted[userId] = nil
			pushMuteState(userId)
			notifyTarget(userId, "Stummschaltung abgelaufen", "Du kannst wieder am Chat teilnehmen.")
		end
	end)
end

local function field(message: any, name: string): any
	if message == nil then
		return nil
	end
	local ok, value = pcall(function()
		if name == "UserId" then
			-- TextChatMessage trägt den Absender in TextSource (TextSource.UserId), nicht direkt.
			local source = message.TextSource
			return source and source.UserId or nil
		elseif name == "Text" then
			return message.Text
		end
		return nil
	end)
	if ok then
		return value
	end
	return nil
end

function MuteService:Init(currentFramework: any)
	framework = currentFramework
	maid = Maid.new()
	muted = {}
	installedChannels = {}
	previousCallbacks = {}
	chatConnections = {}
	lastLegacyNotice = {}
end

function MuteService:Start()
	local dataService = getService("DataService")
	if dataService ~= nil then
		local ok, okFetched, stored = pcall(function()
			return dataService:Get(STORE, KEY_MUTES)
		end)
		-- DataService:Get liefert (erfolgreich, wert)
		ok = ok and okFetched == true
		if ok and type(stored) == "table" then
			for _, record in ipairs(stored) do
				if type(record) == "table" and type(record.UserId) == "number" and isActive(record) then
					muted[record.UserId] = type(record.ExpiresAt) == "number" and record.ExpiresAt or math.huge
					scheduleExpiry(record.UserId, muted[record.UserId])
				end
			end
		end
	end

	-- Gemutete Spieler bekommen beim Betreten (und bereits anwesende sofort) den Zustand gepusht.
	-- Kurze Verzögerung, damit der Client seinen Push-Empfänger verbunden hat.
	maid:Give(Players.PlayerAdded:Connect(function(player: Player)
		if self:IsMuted(player.UserId) then
			task.delay(3, pushMuteState, player.UserId)
		end
	end))
	for _, player in ipairs(Players:GetPlayers()) do
		if self:IsMuted(player.UserId) then
			task.delay(3, pushMuteState, player.UserId)
		end
	end

	-- TextChannels legt TextChatService beim Serverstart selbst an – kurz darauf warten, sonst würde
	-- fälschlich der Legacy-Modus gewählt. Bei LegacyChatService existiert der Ordner nie.
	local success, channels = pcall(function()
		if TextChatService.ChatVersion == Enum.ChatVersion.LegacyChatService then
			return nil
		end
		return TextChatService:WaitForChild("TextChannels", 10)
	end)
	if success and typeof(channels) == "Instance" then
		maid:Give(channels.ChildAdded:Connect(function(child: Instance)
			self:_installChannel(child)
		end))
		maid:Give(channels.ChildRemoved:Connect(function(child: Instance)
			installedChannels[child] = nil
			previousCallbacks[child] = nil
		end))
		for _, child in ipairs(channels:GetChildren()) do
			self:_installChannel(child)
		end
	end

	local legacy = not success or typeof(channels) ~= "Instance"
	if not legacy then
		local okVersion, version = pcall(function()
			return TextChatService.ChatVersion
		end)
		if okVersion and Enum.ChatVersion ~= nil and version == Enum.ChatVersion.LegacyChatService then
			legacy = true
		end
	end
	if legacy then
		self:_startLegacyFallback()
	end

	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("MuteService", "Chat-Filter installiert", { legacyFallback = legacy })
	end
end

function MuteService:_installChannel(channel: Instance)
	if typeof(channel) ~= "Instance" or not channel:IsA("TextChannel") then
		return
	end
	if installedChannels[channel] then
		return
	end

	local previous = nil
	local okRead, value = pcall(function()
		return channel.ShouldDeliverCallback
	end)
	if okRead and type(value) == "function" then
		previous = value
	end

	local selfRef = self
	local callback = function(textChatMessage: any, targetTextChannel: any): boolean
		if previous ~= nil then
			local okPrevious, previousResult = pcall(previous, textChatMessage, targetTextChannel)
			if okPrevious and previousResult == false then
				return false
			end
		end
		return selfRef:_shouldDeliver(textChatMessage)
	end

	local okSet, err = pcall(function()
		channel.ShouldDeliverCallback = callback
	end)
	if not okSet then
		if framework ~= nil and framework.Log ~= nil then
			framework.Log:Warn("MuteService", "ShouldDeliverCallback konnte nicht gesetzt werden", {
				channel = channel.Name, error = tostring(err),
			})
		end
		return
	end

	installedChannels[channel] = true
	previousCallbacks[channel] = previous or false
end

function MuteService:_shouldDeliver(textChatMessage: any): boolean
	local userId = field(textChatMessage, "UserId")
	if type(userId) ~= "number" or userId <= 0 then
		return true
	end
	if self:IsMuted(userId) then
		return false
	end

	local text = field(textChatMessage, "Text")
	if type(text) ~= "string" then
		return true
	end
	local trimmed = string.gsub(text, "^%s+", "")
	local prefix = currentPrefix()
	local isCommand = string.sub(text, 1, #prefix) == prefix
		or string.sub(trimmed, 1, #prefix) == prefix
	if isCommand and hasAdminPanel(userId) then
		return false
	end
	return true
end

function MuteService:_startLegacyFallback()
	maid:Give(Players.PlayerAdded:Connect(function(player: Player)
		self:_watchPlayer(player)
	end))
	maid:Give(Players.PlayerRemoving:Connect(function(player: Player)
		local connection = chatConnections[player.UserId]
		if connection ~= nil then
			connection:Disconnect()
			chatConnections[player.UserId] = nil
		end
		lastLegacyNotice[player.UserId] = nil
	end))
	for _, player in ipairs(Players:GetPlayers()) do
		self:_watchPlayer(player)
	end
end

function MuteService:_watchPlayer(player: Player)
	if chatConnections[player.UserId] ~= nil then
		return
	end
	chatConnections[player.UserId] = player.Chatted:Connect(function(message: string)
		self:_observeLegacyChat(player.UserId, message)
	end)
end

function MuteService:_observeLegacyChat(userId: number, message: string)
	if type(message) ~= "string" then
		return
	end
	local hidden = self:IsMuted(userId)
	if not hidden then
		local trimmed = string.gsub(message, "^%s+", "")
		local prefix = currentPrefix()
		if (string.sub(message, 1, #prefix) == prefix or string.sub(trimmed, 1, #prefix) == prefix)
			and hasAdminPanel(userId) then
			hidden = true
		end
	end
	if not hidden then
		return
	end
	local now = os.clock()
	if (lastLegacyNotice[userId] or 0) + LEGACY_NOTICE_COOLDOWN > now then
		return
	end
	lastLegacyNotice[userId] = now

	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Warn", "MuteService",
			"Legacy-Chat: Nachricht eines stummen/admins MIT Admin.Panel konnte nicht serverseitig unterdrückt werden.",
			{ userId = userId, message = Util.truncate(message, 120) })
	end
	local remote = getService("RemoteService")
	if remote ~= nil then
		pcall(function()
			remote:PushToPermission(Constants.Permissions.AdminPanel, Constants.Channels.Toast, {
				kind = "warning",
				title = "Legacy-Chat",
				message = "UserId " .. tostring(userId) .. " hat eine Nachricht gesendet, die nicht zur Steuerung zugestellt werden konnte.",
			})
		end)
	end
end

function MuteService:IsMuted(userId: number): boolean
	local id = normalizeUserId(userId)
	if id == nil then
		return false
	end
	local expires = muted[id]
	if expires == nil then
		return false
	end
	if expires <= os.time() then
		muted[id] = nil
		return false
	end
	return true
end

function MuteService:GetMutes(): { any }
	local dataService = getService("DataService")
	if dataService == nil then
		return {}
	end
	local ok, okFetched, stored = pcall(function()
		return dataService:Get(STORE, KEY_MUTES)
	end)
	-- DataService:Get liefert (erfolgreich, wert)
	ok = ok and okFetched == true
	if not ok or type(stored) ~= "table" then
		return {}
	end
	local result = {}
	for _, record in ipairs(stored) do
		if isValidRecord(record, record.UserId) and isActive(record) then
			table.insert(result, Util.deepCopy(record))
		end
		if #result >= MAX_MUTES then
			break
		end
	end
	return result
end

function MuteService:Mute(moderatorId: any, userId: any, durationSeconds: any,
	reason: any, source: any): (boolean, string)
	-- Ohne Dauerangabe gilt der erste Text als Grund („mute <Ziel> <Grund>“).
	if type(durationSeconds) == "string" and reason == nil then
		reason = durationSeconds
		durationSeconds = nil
	end
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end

	local duration: number? = nil
	if durationSeconds ~= nil then
		if type(durationSeconds) ~= "number" or durationSeconds ~= durationSeconds
			or durationSeconds <= 0 or durationSeconds > MAX_DURATION then
			return false, "Ungültige Mute-Dauer."
		end
		duration = math.floor(durationSeconds)
	end

	local allowed, denyReason = canTarget(modId, targetId)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end

	local now = os.time()
	local expiresAt = duration ~= nil and now + duration or nil
	local record = makeRecord("Mute", targetId, modId, reason, expiresAt, source)
	local ok, err = pcall(function()
		local updated, updateError = dataService:Update(STORE, KEY_MUTES, function(old: any)
			local list = type(old) == "table" and old or {}
			local clean = {}
			for _, entry in ipairs(list) do
				if isValidRecord(entry, entry.UserId) and entry.UserId ~= targetId and isActive(entry) then
					table.insert(clean, Util.deepCopy(entry))
				end
			end
			table.insert(clean, record)
			while #clean > MAX_MUTES do
				table.remove(clean, 1)
			end
			return clean
		end)
		if not updated then
			error(updateError, 0)
		end
	end)
	if not ok then
		return false, "Mute konnte nicht gespeichert werden: " .. tostring(err)
	end

	muted[targetId] = expiresAt or math.huge
	scheduleExpiry(targetId, muted[targetId])
	addHistory(record)
	publish(record)
	pushMuteState(targetId)
	local label = duration ~= nil and (" für " .. Util.formatDuration(duration)) or " dauerhaft"
	notifyTarget(targetId, "Stummschaltung", "Du wurdest" .. label .. " stummgeschaltet. Grund: " .. record.Reason)
	return true, "Spieler " .. tostring(targetId) .. label .. " stummgeschaltet."
end

function MuteService:Unmute(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end
	if not self:IsMuted(targetId) then
		return false, "Spieler " .. tostring(targetId) .. " ist nicht stummgeschaltet."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end
	local ok, err = pcall(function()
		local updated, updateError = dataService:Update(STORE, KEY_MUTES, function(old: any)
			local list = type(old) == "table" and old or {}
			local clean = {}
			for _, entry in ipairs(list) do
				if isValidRecord(entry, entry.UserId) and entry.UserId ~= targetId and isActive(entry) then
					table.insert(clean, Util.deepCopy(entry))
				end
			end
			return clean
		end)
		if not updated then
			error(updateError, 0)
		end
	end)
	if not ok then
		return false, "Unmute konnte nicht gespeichert werden: " .. tostring(err)
	end

	muted[targetId] = nil
	local record = makeRecord("Unmute", targetId, modId, reason, nil, source)
	addHistory(record)
	publish(record)
	pushMuteState(targetId)
	notifyTarget(targetId, "Stummschaltung aufgehoben", "Du kannst wieder am Chat teilnehmen.")
	return true, "Stummschaltung für UserId " .. tostring(targetId) .. " aufgehoben."
end

function MuteService:Destroy()
	if maid ~= nil then
		maid:Clean()
	end
	for channel, previous in pairs(previousCallbacks) do
		pcall(function()
			if previous == false then
				channel.ShouldDeliverCallback = nil
			else
				channel.ShouldDeliverCallback = previous
			end
		end)
	end
	table.clear(installedChannels)
	table.clear(previousCallbacks)
	table.clear(chatConnections)
	table.clear(lastLegacyNotice)
	table.clear(muted)
	framework = nil
end

return MuteService
]=])
add("ServerScriptService/Headcraft/Moderation/WarnService", "ModuleScript", [=[
--!nonstrict
-- WarnService: Verwarnungen pro UserId im DataStore, mit History-Eintrag
-- und ModerationAction-Event. Offline-Ziele (UserId oder Name) sind erlaubt.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local WarnService = {
	Name = "WarnService",
	Dependencies = { "DataService", "EventService" },
}

local STORE = "Headcraft_Warnings"
local MAX_WARNINGS_PER_USER = 200
local MAX_KNOWN_USERS = 1000
local MAX_REASON = 500

local framework: any
local knownUsers: { [number]: boolean } = {}

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function newId(): string
	local ok, value = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(value) == "string" and value ~= "" then
		return value
	end
	return string.format("warn-%d-%d", os.time(), math.random(1, 0x7FFFFFFF))
end

local function normalizeUserId(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	local kind = type(value)
	if kind == "number" then
		if value % 1 == 0 and value > 0 and value < 1e15 then
			return value
		end
		return nil
	end
	if kind == "string" and value ~= "" and #value <= 64 then
		local number = tonumber(value)
		if number ~= nil and number % 1 == 0 and number > 0 and number < 1e15 then
			return number
		end
	end
	return nil
end

local function resolveUserId(value: any): number?
	local direct = normalizeUserId(value)
	if direct ~= nil then
		return direct
	end
	if type(value) ~= "string" or value == "" or #value > 50 then
		return nil
	end
	local ok, id = pcall(function()
		return Players:GetUserIdFromNameAsync(value)
	end)
	if ok and type(id) == "number" and id % 1 == 0 and id > 0 then
		return id
	end
	return nil
end

local function normalizeModeratorId(value: any): number?
	if value == 0 then
		return 0
	end
	return normalizeUserId(value)
end

local ALLOWED_SOURCE = { Command = true, AntiCheat = true, Backend = true, UI = true }

local function normalizeSource(value: any): string
	if type(value) == "string" and ALLOWED_SOURCE[value] then
		return value
	end
	return "Command"
end

local function makeRecord(recordType: string, userId: number, moderatorId: number,
	reason: any, source: any): any
	local text = type(reason) == "string" and reason or "Kein Grund angegeben."
	if text == "" then
		text = "Kein Grund angegeben."
	end
	return {
		Id = newId(),
		Type = recordType,
		UserId = userId,
		ModeratorId = moderatorId,
		Reason = Util.truncate(text, MAX_REASON),
		Timestamp = os.time(),
		ExpiresAt = nil,
		Source = normalizeSource(source),
	}
end

local function isValidRecord(record: any, userId: number): boolean
	return type(record) == "table"
		and record.Type == "Warn"
		and type(record.UserId) == "number" and record.UserId == userId
		and type(record.Timestamp) == "number"
		and type(record.Reason) == "string"
end

local function publish(record: any)
	local eventService = getService("EventService")
	if eventService ~= nil then
		pcall(function()
			eventService:Fire(Constants.Events.ModerationAction, { action = record })
		end)
	end
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Write("Admin", "Info", "WarnService",
			string.format("Verwarnung gegen UserId %d: %s", record.UserId, record.Reason),
			{ userId = record.UserId, moderatorId = record.ModeratorId, source = record.Source })
	end
end

local function canTarget(moderatorId: number, userId: number, permission: string): (boolean, string?)
	if moderatorId == 0 then
		return true
	end
	local permissionService = getService("PermissionService")
	if permissionService == nil then
		return false, "Das Berechtigungssystem ist nicht verfügbar."
	end
	local okPermission, allowed = pcall(function()
		return permissionService:Has(moderatorId, permission)
	end)
	if not okPermission or allowed ~= true then
		return false, "Dir fehlt die Berechtigung " .. permission .. "."
	end
	local okTarget, canHit = pcall(function()
		return permissionService:CanTarget(moderatorId, userId)
	end)
	if not okTarget or canHit ~= true then
		return false, "Du darfst dieses Ziel nicht bearbeiten."
	end
	return true
end

local function addHistory(record: any)
	local history = getService("HistoryService")
	if history ~= nil and type(history.Add) == "function" then
		pcall(function()
			history:Add(record)
		end)
	end
end

local function rememberUser(userId: number)
	if knownUsers[userId] then
		return
	end
	local count = 0
	for _ in pairs(knownUsers) do
		count += 1
	end
	if count >= MAX_KNOWN_USERS then
		return
	end
	knownUsers[userId] = true
end

local function notifyPlayer(userId: number, reason: string)
	local player = Players:GetPlayerByUserId(userId)
	local remote = getService("RemoteService")
	if player ~= nil and player.Parent ~= nil and remote ~= nil then
		pcall(function()
			remote:Push(player, Constants.Channels.Toast, {
				kind = "warning",
				title = "Verwarnung",
				message = Util.truncate(reason, 300),
			})
		end)
	end
end

function WarnService:Init(currentFramework: any)
	framework = currentFramework
	knownUsers = {}
end

function WarnService:Start()
	if framework ~= nil and framework.Log ~= nil then
		framework.Log:Info("WarnService", "Warnungsspeicher bereit", { store = STORE })
	end
end

function WarnService:Warn(moderatorId: any, userId: any, reason: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.ModerationWarn)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end

	local record = makeRecord("Warn", targetId, modId, reason, source)
	local ok, err = pcall(function()
		return dataService:Update(STORE, tostring(targetId), function(old: any)
			local list = type(old) == "table" and old or {}
			local clean = {}
			for _, entry in ipairs(list) do
				if isValidRecord(entry, targetId) then
					table.insert(clean, Util.deepCopy(entry))
				end
			end
			table.insert(clean, record)
			while #clean > MAX_WARNINGS_PER_USER do
				table.remove(clean, 1)
			end
			return clean
		end)
	end)
	if not ok then
		return false, "Verwarnung konnte nicht gespeichert werden: " .. tostring(err)
	end

	rememberUser(targetId)
	addHistory(record)
	publish(record)
	notifyPlayer(targetId, record.Reason)
	return true, "Verwarnung gespeichert für UserId " .. tostring(targetId) .. "."
end

function WarnService:GetWarnings(userId: any): { any }
	local targetId = normalizeUserId(userId)
	if targetId == nil then
		return {}
	end
	local dataService = getService("DataService")
	if dataService == nil then
		return {}
	end
	local ok, okFetched, stored = pcall(function()
		return dataService:Get(STORE, tostring(targetId))
	end)
	-- DataService:Get liefert (erfolgreich, wert)
	ok = ok and okFetched == true
	if not ok or type(stored) ~= "table" then
		return {}
	end
	local result = {}
	for _, entry in ipairs(stored) do
		if isValidRecord(entry, targetId) then
			table.insert(result, Util.deepCopy(entry))
		end
		if #result >= MAX_WARNINGS_PER_USER then
			break
		end
	end
	return result
end

-- Verwarnte UserIds dieser Session (für GetModeration "Warnings").
function WarnService:GetWarnedUsers(): { number }
	local result = {}
	for userId in pairs(knownUsers) do
		table.insert(result, userId)
	end
	table.sort(result)
	return result
end

-- Aggregierte Warnungen aller in dieser Session bekannten Nutzer.
function WarnService:GetAllWarnings(): { any }
	local result = {}
	for _, userId in ipairs(self:GetWarnedUsers()) do
		for _, record in ipairs(self:GetWarnings(userId)) do
			table.insert(result, record)
			if #result >= 500 then
				return result
			end
		end
	end
	table.sort(result, function(left, right)
		return (tonumber(left.Timestamp) or 0) > (tonumber(right.Timestamp) or 0)
	end)
	return result
end

function WarnService:ClearWarnings(moderatorId: any, userId: any, source: any): (boolean, string)
	local targetId = resolveUserId(userId)
	if targetId == nil then
		return false, "Ungültiges Ziel."
	end
	local modId = normalizeModeratorId(moderatorId)
	if modId == nil then
		return false, "Ungültige Moderator-ID."
	end
	local allowed, denyReason = canTarget(modId, targetId, Constants.Permissions.ModerationWarn)
	if not allowed then
		return false, denyReason or "Keine Berechtigung."
	end

	local dataService = getService("DataService")
	if dataService == nil then
		return false, "Der Datenspeicher ist nicht verfügbar."
	end
	local removed = false
	pcall(function()
		removed = dataService:Remove(STORE, tostring(targetId))
	end)
	if removed ~= true then
		return false, "Die Verwarnungen konnten nicht gelöscht werden."
	end
	knownUsers[targetId] = nil

	local record = makeRecord("Warn", targetId, modId, "Verwarnungen wurden zurückgesetzt.", source)
	addHistory(record)
	publish(record)
	return true, "Verwarnungen für UserId " .. tostring(targetId) .. " gelöscht."
end

function WarnService:Destroy()
	table.clear(knownUsers)
	framework = nil
end

return WarnService
]=])
add("StarterPlayer/StarterPlayerScripts/HeadcraftClient", "LocalScript", [=[
--!nonstrict
-- Einstiegspunkt des Clients. Baut nie GUI in StarterGui auf, sondern erst zur
-- Laufzeit in PlayerGui — und auch die Admin-Oberfläche nur für berechtigte Spieler.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Headcraft.Shared.Constants)
local SharedConfig = require(ReplicatedStorage.Headcraft.Shared.Configuration)
local Maid = require(ReplicatedStorage.Headcraft.Shared.Utilities.Maid)
local CommandClient = require(ReplicatedStorage.Headcraft.Client.CommandClient)
local Notifications = require(ReplicatedStorage.Headcraft.Client.Notifications)
local AdminUI = require(ReplicatedStorage.Headcraft.Client.AdminUI)
local ChatControl = require(ReplicatedStorage.Headcraft.Client.ChatControl)
local Console = require(ReplicatedStorage.Headcraft.Client.Console)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local maid = Maid.new()

local function permissionSet(value: any): { [string]: boolean }
	local set = {}
	if type(value) ~= "table" then
		return set
	end
	for key, entry in pairs(value) do
		if type(key) == "string" and entry == true then
			set[key] = true
		elseif type(entry) == "string" then
			set[entry] = true
		end
	end
	return set
end

local function hasPanelPermission(value: any): boolean
	local set = permissionSet(value)
	return set["Admin.Panel"] == true or set["*"] == true
end

local function start()
	-- Interface.Enabled steuert nur die Admin-Oberfläche; Mute, Freeze und Benachrichtigungen laufen immer.
	local interfaceEnabled = not (SharedConfig.Interface and SharedConfig.Interface.Enabled == false)

	local remotes = CommandClient.WaitForRemotes(4, 3)
	if not remotes then
		warn("[Headcraft] Remotes nicht erreichbar — Client bleibt im Benachrichtigungsmodus.")
		return
	end
	local client = CommandClient.new(remotes)
	if not client then
		warn("[Headcraft] Ein Remote fehlt — Client bleibt im Benachrichtigungsmodus.")
		return
	end
	maid:Give(client)

	local notifications = Notifications.new(client, playerGui)
	maid:Give(notifications)

	-- Mute: Chat-Fenster und Eingabezeile aus, solange der Server den Spieler als gemutet meldet.
	local chatControl = ChatControl.new()
	maid:Give(chatControl)
	maid:Give(client:OnPush(Constants.Channels.Mute, function(payload)
		if type(payload) ~= "table" or type(payload.muted) ~= "boolean" then
			return
		end
		chatControl:SetMuted(payload.muted)
	end))

	local bootstrap = {
		isAdmin = false,
		permissions = {},
		rank = "Player",
		prefix = SharedConfig.Admin and SharedConfig.Admin.Prefix or ";",
		version = Constants.Version,
	}
	-- Der Server registriert seine Request-Aktionen erst in Service:Start(); ein früh startender Client
	-- kann daher kurz eine Ablehnung erhalten. Mehrere Versuche mit wachsender Pause.
	local ok, data = false, nil
	for attempt = 1, 6 do
		ok, data = client:Request("GetBootstrap", nil, 6)
		if ok then
			break
		end
		task.wait(math.min(0.5 * attempt, 2))
	end
	if ok and type(data) == "table" then
		bootstrap.isAdmin = data.isAdmin == true
		bootstrap.permissions = type(data.permissions) == "table" and data.permissions or {}
		bootstrap.rank = type(data.rank) == "string" and data.rank or bootstrap.rank
		bootstrap.prefix = type(data.prefix) == "string" and data.prefix or bootstrap.prefix
		bootstrap.version = type(data.version) == "string" and data.version or bootstrap.version
	else
		notifications:Toast("warning", "Headcraft", "Serverdaten nicht verfügbar — nur Benachrichtigungen sind aktiv.")
	end

	-- Konsole (F3): für jeden mit mindestens einer Permission. Welche Commands er sieht und ausführen
	-- darf, entscheidet der Server (Autocomplete und Ausführung filtern serverseitig).
	local console: any = nil
	local function ensureConsole(permissions: any)
		local hasAny = next(permissionSet(permissions)) ~= nil
		if hasAny and not console then
			console = Console.new(client, {
				prefix = bootstrap.prefix,
				toggleKey = SharedConfig.Interface and SharedConfig.Interface.ConsoleKey or "F3",
			})
			maid:Give(function()
				if console then
					console:Destroy()
					console = nil
				end
			end)
		elseif not hasAny and console then
			console:Destroy()
			console = nil
		end
	end

	local admin: any = nil
	local function ensureAdmin(permissions: any, rank: string?)
		ensureConsole(permissions)
		if not interfaceEnabled then
			return
		end
		if hasPanelPermission(permissions) then
			if not admin then
				admin = AdminUI.new(client, {
					isAdmin = true,
					permissions = permissions,
					rank = rank or bootstrap.rank,
					prefix = bootstrap.prefix,
					version = bootstrap.version,
				})
				admin:SetNotify(function(kind, title, message)
					notifications:Toast(kind, title, message)
				end)
				-- Geschlossen starten, damit das Panel nicht bei jedem Join über dem Spiel liegt.
				admin:SetVisible(false)
				local panelKey = SharedConfig.Interface and SharedConfig.Interface.ToggleKey or "F2"
				local consoleKey = SharedConfig.Interface and SharedConfig.Interface.ConsoleKey or "F3"
				notifications:Toast("info", "Headcraft", string.format("Admin-Panel: %s · Konsole: %s", panelKey, consoleKey))
				maid:Give(function()
					if admin then
						admin:Destroy()
					end
				end)
			else
				admin:RefreshPermissions(permissions, rank)
			end
		elseif admin then
			admin:RefreshPermissions(permissions, rank)
		end
	end

	-- Immer aufrufen: ensureAdmin baut Konsole/Panel nur bei passenden Permissions (z. B. TrialModerator
	-- hat Commands, aber kein Admin.Panel → nur Konsole).
	ensureAdmin(bootstrap.permissions, bootstrap.rank)

	maid:Give(client:OnPush(Constants.Channels.PermissionsChanged, function(payload)
		if type(payload) ~= "table" then
			return
		end
		ensureAdmin(payload.permissions, payload.rank)
	end))

	-- Zuschauermodus: CameraSubject folgt dem Ziel, nil stellt den eigenen Charakter wieder her.
	maid:Give(client:OnPush(Constants.Channels.Spectate, function(payload)
		local targetUserId = type(payload) == "table" and payload.targetUserId or nil
		if type(targetUserId) ~= "number" then
			targetUserId = nil
		end
		local ownHumanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		local subject: Humanoid? = ownHumanoid
		if targetUserId then
			local target = Players:GetPlayerByUserId(math.floor(targetUserId))
			local character = target and target.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				subject = humanoid
			end
		end
		local camera = workspace.CurrentCamera
		if camera then
			camera.CameraSubject = subject
		end
	end))

	-- ClientReport liefert nur kleines, unverbindliches Indizmaterial an den Server.
	maid:Give(client:OnPush(Constants.Channels.Detection, function(payload)
		if type(payload) ~= "table" or payload.UserId ~= player.UserId then
			return
		end
		local category = type(payload.Category) == "string" and string.sub(payload.Category, 1, 60) or "Unbekannt"
		local severity = type(payload.Severity) == "string" and string.sub(payload.Severity, 1, 20) or "Unbekannt"
		client:Report("DetectionSeen", { category = category, severity = severity })
	end))

	maid:Give(player.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			maid:Clean()
		end
	end))
end

task.spawn(function()
	local ok, err = pcall(start)
	if not ok then
		warn("[Headcraft] Clientstart fehlgeschlagen:", tostring(err))
	end
end)

script.Destroying:Connect(function()
	maid:Clean()
end)
]=])
return "ok"
