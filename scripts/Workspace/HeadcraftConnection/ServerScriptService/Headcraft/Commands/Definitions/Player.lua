--!nonstrict
-- Spielerbezogene Commands. Alle Zielangaben kommen aus TypeRegistry und
-- können Online-Player oder Offline-Deskriptoren sein. Rechte- und Zielprüfung
-- laufen zusätzlich serverseitig über PermissionChecker/PermissionService.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)
local Util = require(Shared.Utilities.Util)

local Definitions = {}

-- Der gefrorene Zustand liegt pro UserId im Modul. Die Verbindung wird beim
-- Aufheben des Freeze und beim Verlassen des Servers sauber getrennt.
local frozen: { [number]: any } = {}

Players.PlayerRemoving:Connect(function(player: Player)
	local state = frozen[player.UserId]
	if state == nil then
		return
	end
	if state.connection ~= nil then
		pcall(function()
			state.connection:Disconnect()
		end)
	end
	frozen[player.UserId] = nil
end)

local function tryService(context: any, name: string): any?
	if type(context) ~= "table" or type(context.Framework) ~= "table" then
		return nil
	end
	local framework = context.Framework
	if type(framework.TryGetService) ~= "function" then
		return nil
	end
	local ok, service = pcall(framework.TryGetService, framework, name)
	if ok then
		return service
	end
	return nil
end

local function userIdOf(value: any): number?
	if typeof(value) == "Instance" and value:IsA("Player") then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
		return nil
	end
	if type(value) == "number" and value % 1 == 0 and value > 0 then
		return value
	end
	if type(value) == "table" then
		local id = value.UserId
		if type(id) == "number" and id % 1 == 0 and id > 0 then
			return id
		end
	end
	return nil
end

local function executorIdOf(context: any): number?
	if type(context) ~= "table" then
		return nil
	end
	local id = userIdOf(context.ExecutorId)
	if id ~= nil then
		return id
	end
	return userIdOf(context.Executor)
end

local function playerOf(value: any): Player?
	if typeof(value) == "Instance" and value:IsA("Player") and value.Parent ~= nil then
		return value
	end
	return nil
end

local function labelOf(value: any): string
	local id = userIdOf(value)
	local name = "Unbekannt"
	if typeof(value) == "Instance" and value:IsA("Player") then
		name = value.Name
	elseif type(value) == "table" and type(value.Name) == "string" then
		name = value.Name
	end
	if id ~= nil then
		return name .. " (" .. tostring(id) .. ")"
	end
	return name
end

local function reasonOf(value: any, fallback: string): string
	if type(value) == "string" and value ~= "" then
		return Util.truncate(value, 500)
	end
	return fallback
end

local function canTarget(context: any, executorId: number, targetId: number): (boolean, string?)
	local checker = type(context) == "table" and context.PermissionChecker or nil
	if checker ~= nil and type(checker.CanTarget) == "function" then
		local ok, allowed, err = pcall(checker.CanTarget, checker, executorId, targetId)
		if ok then
			return allowed == true, type(err) == "string" and err or nil
		end
	end
	local permissionService = tryService(context, "PermissionService")
	if permissionService ~= nil and type(permissionService.CanTarget) == "function" then
		local ok, allowed = pcall(permissionService.CanTarget, permissionService, executorId, targetId)
		if ok then
			return allowed == true, "Du darfst dieses Ziel nicht bearbeiten."
		end
	end
	return false, "Das Berechtigungssystem ist nicht verfügbar."
end

local function pushFreeze(context: any, player: Player?, frozenState: boolean)
	if player == nil then
		return
	end
	local playerService = tryService(context, "PlayerService")
	if playerService ~= nil and type(playerService.SetFrozen) == "function" then
		pcall(playerService.SetFrozen, playerService, player.UserId, frozenState)
		return
	end
	local remote = tryService(context, "RemoteService")
	if remote ~= nil and type(remote.Push) == "function" then
		pcall(remote.Push, remote, player, Constants.Channels.Freeze, { frozen = frozenState })
	end
end

local function applyFreezeToCharacter(userId: number)
	local state = frozen[userId]
	if state == nil then
		return
	end
	local player = Players:GetPlayerByUserId(userId)
	local character = player ~= nil and player.Character or nil
	if character == nil then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		if state.anchored == nil then
			state.anchored = root.Anchored
		end
		pcall(function()
			root.Anchored = true
		end)
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		if state.walkSpeed == nil then
			state.walkSpeed = humanoid.WalkSpeed
		end
		if state.jumpPower == nil then
			state.jumpPower = humanoid.JumpPower
		end
		pcall(function()
			humanoid.WalkSpeed = 0
			humanoid.JumpPower = 0
		end)
	end
end

local function freezeTarget(context: any, player: Player): (boolean, string?)
	local userId = player.UserId
	if frozen[userId] ~= nil then
		return true, labelOf(player) .. " ist bereits eingefroren."
	end
	local state = { anchored = nil, walkSpeed = nil, jumpPower = nil, connection = nil }
	frozen[userId] = state
	applyFreezeToCharacter(userId)
	local ok, connection = pcall(function()
		return player.CharacterAdded:Connect(function()
			task.defer(applyFreezeToCharacter, userId)
		end)
	end)
	if ok then
		state.connection = connection
	end
	pushFreeze(context, player, true)
	return true, labelOf(player) .. " wurde eingefroren."
end

local function unfreezeTarget(context: any, player: Player): (boolean, string?)
	local userId = player.UserId
	local state = frozen[userId]
	if state == nil then
		return true, labelOf(player) .. " ist nicht eingefroren."
	end
	if state.connection ~= nil then
		pcall(function()
			state.connection:Disconnect()
		end)
	end
	local character = player.Character
	if character ~= nil then
		local root = character:FindFirstChild("HumanoidRootPart")
		if root ~= nil and root:IsA("BasePart") then
			pcall(function()
				root.Anchored = state.anchored == true
			end)
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid ~= nil then
			pcall(function()
				humanoid.WalkSpeed = type(state.walkSpeed) == "number" and state.walkSpeed or 16
				humanoid.JumpPower = type(state.jumpPower) == "number" and state.jumpPower or 50
			end)
		end
	end
	frozen[userId] = nil
	pushFreeze(context, player, false)
	return true, labelOf(player) .. " wurde freigegeben."
end

local function teleportPlayer(context: any, player: Player, destination: CFrame): (boolean, string?)
	local movement = tryService(context, "MovementExceptions")
	if movement ~= nil and type(movement.Teleport) == "function" then
		local ok, moved = pcall(movement.Teleport, movement, player, destination)
		if ok and moved == true then
			return true, nil
		end
	end
	local character = player.Character
	local root = character ~= nil and character:FindFirstChild("HumanoidRootPart") or nil
	if root == nil or not root:IsA("BasePart") then
		return false, "Kein HumanoidRootPart vorhanden."
	end
	local ok, err = pcall(function()
		root:PivotTo(destination)
	end)
	if not ok then
		return false, "Teleport fehlgeschlagen: " .. tostring(err)
	end
	return true, nil
end

local function summarize(results: { string }, successCount: number, total: number, verb: string): (boolean, string)
	local text = verb .. ": " .. tostring(successCount) .. "/" .. tostring(total) .. " erfolgreich."
	if #results > 0 then
		text = text .. " " .. table.concat(results, " ")
	end
	return successCount > 0, Util.truncate(text, 500)
end

Definitions[#Definitions + 1] = {
	Name = "kick",
	Aliases = { "k" },
	Category = "Player",
	Description = "Kickt einen oder mehrere online Spieler mit Begründung.",
	Permission = Constants.Permissions.PlayerKick,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "KickService")
		if service == nil or type(service.Kick) ~= "function" then
			return false, "KickService ist nicht verfügbar."
		end
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Kick, service, executorId, targetId, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Kick fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Kick")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "ban",
	Aliases = { "b" },
	Category = "Player",
	Description = "Bannt einen oder mehrere Spieler dauerhaft oder temporär.",
	Permission = Constants.Permissions.PlayerBan,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "duration", Type = "duration", Required = false, Description = "Dauer oder perm" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "BanService")
		if service == nil or type(service.Ban) ~= "function" then
			return false, "BanService ist nicht verfügbar."
		end
		local duration = args.duration
		if duration ~= nil and (type(duration) ~= "number" or duration <= 0) then
			return false, "Ungültige Ban-Dauer."
		end
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Ban, service, executorId, targetId, reason, duration, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Ban fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Ban")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "unban",
	Aliases = { "ub" },
	Category = "Player",
	Description = "Hebt einen Ban über die UserId oder einen Offline-Deskriptor auf.",
	Permission = Constants.Permissions.PlayerBan,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Zielspieler oder UserId" },
		{ Name = "reason", Type = "string", Required = false, Default = "Ban aufgehoben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		local targetId = userIdOf(args.target)
		if executorId == nil or targetId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "BanService")
		if service == nil or type(service.Unban) ~= "function" then
			return false, "BanService ist nicht verfügbar."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local ok, applied, message = pcall(service.Unban, service, executorId, targetId,
			reasonOf(args.reason, "Ban aufgehoben"), "Command")
		if not ok then
			return false, "Unban fehlgeschlagen: " .. tostring(applied)
		end
		return applied == true, Util.truncate(tostring(message), 500)
	end,
}

Definitions[#Definitions + 1] = {
	Name = "tempban",
	Aliases = { "tb" },
	Category = "Player",
	Description = "Bannt einen oder mehrere Spieler für eine endliche Dauer.",
	Permission = Constants.Permissions.PlayerBan,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "duration", Type = "duration", Required = true, Description = "Endliche Dauer" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		if type(args.duration) ~= "number" or args.duration <= 0 then
			return false, "Ein temporärer Ban benötigt eine endliche Dauer."
		end
		local service = tryService(context, "BanService")
		if service == nil or type(service.Ban) ~= "function" then
			return false, "BanService ist nicht verfügbar."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Ban, service, executorId, targetId,
						reason, args.duration, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Ban fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Tempban")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "warn",
	Aliases = { "w" },
	Category = "Player",
	Description = "Verwarnt einen oder mehrere Spieler dauerhaft in der History.",
	Permission = Constants.Permissions.ModerationWarn,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "reason", Type = "string", Required = true, Rest = true, Description = "Grund der Verwarnung" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "WarnService")
		if service == nil or type(service.Warn) ~= "function" then
			return false, "WarnService ist nicht verfügbar."
		end
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Warn, service, executorId, targetId, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Warnung fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Warnung")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "mute",
	Aliases = { "m" },
	Category = "Player",
	Description = "Schaltet einen oder mehrere Spieler für eine Dauer oder dauerhaft stumm.",
	Permission = Constants.Permissions.ModerationMute,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "duration", Type = "duration", Required = false, Description = "Dauer oder perm" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "MuteService")
		if service == nil or type(service.Mute) ~= "function" then
			return false, "MuteService ist nicht verfügbar."
		end
		local duration = args.duration
		if duration ~= nil and (type(duration) ~= "number" or duration <= 0) then
			return false, "Ungültige Mute-Dauer."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local reason = reasonOf(args.reason, "Kein Grund angegeben")
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Mute, service, executorId, targetId,
						duration, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Mute fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Mute")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "unmute",
	Aliases = { "um" },
	Category = "Player",
	Description = "Hebt die Stummschaltung für einen oder mehrere Spieler auf.",
	Permission = Constants.Permissions.ModerationMute,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "reason", Type = "string", Required = false, Default = "Mute aufgehoben", Rest = true, Description = "Grund" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local service = tryService(context, "MuteService")
		if service == nil or type(service.Unmute) ~= "function" then
			return false, "MuteService ist nicht verfügbar."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local reason = reasonOf(args.reason, "Mute aufgehoben")
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local targetId = userIdOf(target)
			if targetId == nil then
				table.insert(notes, "Ungültiges Ziel.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, applied, message = pcall(service.Unmute, service, executorId, targetId, reason, "Command")
					if ok and applied == true then
						successCount += 1
					else
						table.insert(notes, ok and tostring(message) or ("Unmute fehlgeschlagen: " .. tostring(applied)))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Unmute")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "freeze",
	Aliases = { "fz" },
	Category = "Player",
	Description = "Friert einen oder mehrere Spieler serverseitig ein.",
	Permission = Constants.Permissions.PlayerManage,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht eingefroren werden.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, message = freezeTarget(context, player)
					if ok then
						successCount += 1
					else
						table.insert(notes, tostring(message))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Freeze")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "unfreeze",
	Aliases = { "ufz" },
	Category = "Player",
	Description = "Gibt eingefrorene Spieler wieder frei und stellt ihre Bewegung wieder her.",
	Permission = Constants.Permissions.PlayerManage,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht freigegeben werden.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, message = unfreezeTarget(context, player)
					if ok then
						successCount += 1
					else
						table.insert(notes, tostring(message))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Unfreeze")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "bring",
	Aliases = { "br" },
	Category = "Player",
	Description = "Holt Zielspieler zum ausführenden Administrator.",
	Permission = Constants.Permissions.PlayerTeleport,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executor = playerOf(context.Executor)
		local executorId = executorIdOf(context)
		if executor == nil or executorId == nil then
			return false, "Der ausführende Spieler ist nicht online."
		end
		local executorRoot = executor.Character ~= nil and executor.Character:FindFirstChild("HumanoidRootPart") or nil
		if executorRoot == nil or not executorRoot:IsA("BasePart") then
			return false, "Kein gültiger Character beim ausführenden Spieler."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		local slot = 1
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht teleportiert werden.")
			elseif targetId == executorId then
				table.insert(notes, "Der ausführende Spieler wurde übersprungen.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local offset = ((slot - 1) % 5) * 3
					local destination = executorRoot.CFrame + Vector3.new(offset, 0, 3)
					local ok, teleportErr = teleportPlayer(context, player, destination)
					if ok then
						successCount += 1
						slot += 1
					else
						table.insert(notes, tostring(teleportErr))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Bring")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "goto",
	Aliases = { "gt" },
	Category = "Player",
	Description = "Teleportiert den ausführenden Spieler zu einem Zielspieler.",
	Permission = Constants.Permissions.PlayerTeleport,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executor = playerOf(context.Executor)
		local executorId = executorIdOf(context)
		if executor == nil or executorId == nil then
			return false, "Der ausführende Spieler ist nicht online."
		end
		local target = playerOf(args.target)
		local targetId = userIdOf(args.target)
		if target == nil or targetId == nil then
			return false, "Das Ziel ist nicht online."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local targetRoot = target.Character ~= nil and target.Character:FindFirstChild("HumanoidRootPart") or nil
		if targetRoot == nil or not targetRoot:IsA("BasePart") then
			return false, "Das Ziel hat keinen gültigen Character."
		end
		local ok, teleportErr = teleportPlayer(context, executor, targetRoot.CFrame + Vector3.new(0, 2, 0))
		if not ok then
			return false, tostring(teleportErr)
		end
		return true, "Zu " .. labelOf(args.target) .. " teleportiert."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "teleport",
	Aliases = { "tp" },
	Category = "Player",
	Description = "Teleportiert ein Ziel zu Koordinaten oder zu einem Spieler.",
	Permission = Constants.Permissions.PlayerTeleport,
	Args = {
		{ Name = "target", Type = "player", Required = true, Description = "Zielspieler" },
		{ Name = "destination", Type = "string", Required = true, Rest = true, Description = "x,y,z oder Spielername" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local target = playerOf(args.target)
		local targetId = userIdOf(args.target)
		if target == nil or targetId == nil then
			return false, "Das Ziel ist nicht online."
		end
		local allowed, err = canTarget(context, executorId, targetId)
		if not allowed then
			return false, err or "Ziel abgelehnt."
		end
		local destinationText = type(args.destination) == "string" and args.destination or ""
		local coordinates = string.split(destinationText, ",")
		local destination: CFrame? = nil
		if #coordinates == 3 then
			local x = tonumber(coordinates[1])
			local y = tonumber(coordinates[2])
			local z = tonumber(coordinates[3])
			if x ~= nil and y ~= nil and z ~= nil
				and x == x and y == y and z == z
				and math.abs(x) <= 100000 and math.abs(y) <= 100000 and math.abs(z) <= 100000 then
				destination = CFrame.new(x, y, z)
			end
		end
		if destination == nil then
			local playerService = tryService(context, "PlayerService")
			if playerService == nil or type(playerService.FindPlayers) ~= "function" then
				return false, "Ziel konnte nicht aufgelöst werden."
			end
			local ok, found = pcall(playerService.FindPlayers, playerService, destinationText, context.Executor)
			if not ok or type(found) ~= "table" or #found ~= 1 then
				return false, "Der Zielort ist nicht eindeutig."
			end
			local destinationPlayer = playerOf(found[1])
			if destinationPlayer == nil then
				return false, "Der Zielspieler ist nicht online."
			end
			local destinationRoot = destinationPlayer.Character ~= nil
				and destinationPlayer.Character:FindFirstChild("HumanoidRootPart") or nil
			if destinationRoot == nil or not destinationRoot:IsA("BasePart") then
				return false, "Der Zielspieler hat keinen gültigen Character."
			end
			destination = destinationRoot.CFrame + Vector3.new(0, 2, 0)
		end
		local ok, teleportErr = teleportPlayer(context, target, destination)
		if not ok then
			return false, tostring(teleportErr)
		end
		return true, labelOf(args.target) .. " wurde teleportiert."
	end,
}

Definitions[#Definitions + 1] = {
	Name = "respawn",
	Aliases = { "rs" },
	Category = "Player",
	Description = "Lädt den Character eines oder mehrerer Spieler neu.",
	Permission = Constants.Permissions.PlayerManage,
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
	},
	Run = function(context: any, args: any)
		local executorId = executorIdOf(context)
		if executorId == nil then
			return false, "Ungültige Spielerkennung."
		end
		local targets = type(args.targets) == "table" and args.targets or {}
		local notes: { string } = {}
		local successCount = 0
		for _, target in ipairs(targets) do
			local player = playerOf(target)
			local targetId = userIdOf(target)
			if player == nil or targetId == nil then
				table.insert(notes, "Offline-Ziele können nicht neu geladen werden.")
			else
				local allowed, err = canTarget(context, executorId, targetId)
				if not allowed then
					table.insert(notes, err or "Ziel abgelehnt.")
				else
					local ok, loadErr = pcall(function()
						player:LoadCharacter()
					end)
					if ok then
						successCount += 1
					else
						table.insert(notes, "Respawn fehlgeschlagen: " .. tostring(loadErr))
					end
				end
			end
		end
		return summarize(notes, successCount, #targets, "Respawn")
	end,
}

Definitions[#Definitions + 1] = {
	Name = "spectate",
	Aliases = { "spec" },
	Category = "Player",
	Description = "Setzt oder beendet die Zuschaueransicht des ausführenden Spielers.",
	Permission = Constants.Permissions.AdminPanel,
	Args = {
		{ Name = "target", Type = "string", Required = false, Default = "off", Rest = true, Description = "Zielspieler oder off" },
	},
	Run = function(context: any, args: any)
		local executor = playerOf(context.Executor)
		if executor == nil then
			return false, "Der ausführende Spieler ist nicht online."
		end
		local remote = tryService(context, "RemoteService")
		if remote == nil or type(remote.Push) ~= "function" then
			return false, "RemoteService ist nicht verfügbar."
		end
		local raw = type(args.target) == "string" and args.target or "off"
		local lower = string.lower(raw)
		if lower == "off" or lower == "stop" or lower == "none" or lower == "clear" then
			pcall(remote.Push, remote, executor, Constants.Channels.Spectate, { targetUserId = nil })
			return true, "Zuschaueransicht beendet."
		end
		local targetId: number? = nil
		local numeric = tonumber(raw)
		if numeric ~= nil and numeric % 1 == 0 and numeric > 0 then
			targetId = numeric
		else
			local playerService = tryService(context, "PlayerService")
			if playerService ~= nil and type(playerService.FindPlayers) == "function" then
				local ok, found = pcall(playerService.FindPlayers, playerService, raw, executor)
				if ok and type(found) == "table" and #found == 1 then
					targetId = userIdOf(found[1])
				end
			end
		end
		if targetId == nil then
			return false, "Zielspieler nicht eindeutig."
		end
		if Players:GetPlayerByUserId(targetId) == nil then
			return false, "Der Zielspieler ist nicht online."
		end
		pcall(remote.Push, remote, executor, Constants.Channels.Spectate, { targetUserId = targetId })
		return true, "Zuschaueransicht auf UserId " .. tostring(targetId) .. " gesetzt."
	end,
}

return Definitions
