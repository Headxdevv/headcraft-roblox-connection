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
