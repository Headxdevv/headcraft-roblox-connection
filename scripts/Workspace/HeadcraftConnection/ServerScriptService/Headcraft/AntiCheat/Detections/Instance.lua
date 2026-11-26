--!strict
-- Headcraft AntiCheat — Detektion: Instance
-- Findet serverseitig sichtbare, vom Client erzeugte Bewegungsinstanzen im
-- Character sowie ungesicherte, netzwerkbesessene Teile in Spielernähe.
-- Vom Server erzeugte Instanzen tragen das Attribut/Tag HeadcraftServerInstance.
local Workspace = workspace

local InstanceDetection = {
	Name = "Instance",
	Category = "Instance",
}

local MOVER_CLASSES = {
	BodyVelocity = true,
	BodyGyro = true,
	BodyPosition = true,
	BodyForce = true,
	BodyAngularVelocity = true,
	BodyThrust = true,
	RocketPropulsion = true,
	LinearVelocity = true,
	AngularVelocity = true,
	VectorForce = true,
	AlignPosition = true,
	AlignOrientation = true,
	Torque = true,
}

local DEFAULTS = {
	CheckInterval = 1,
	MinAgeSeconds = 0.75,
	MaxDescendants = 100,
	MaxParts = 10,
	Radius = 25,
	MinSpeed = 60,
	ReportInterval = 3,
	MaxTrackedParts = 200,
	PruneInterval = 5,
}

local function isAuthorized(instance)
	if instance:HasTag("HeadcraftServerInstance") or instance:HasTag("HeadcraftServerOwned") or instance:HasTag("HeadcraftNetworkOwnerAllowed") then
		return true
	end
	if instance:GetAttribute("HeadcraftServerInstance") == true or instance:GetAttribute("HeadcraftServerOwned") == true then
		return true
	end
	return false
end

function InstanceDetection:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Instance or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Instance) or "High"
	self._trackedParts = {}
	self._trackedCount = 0
	self._lastPrune = 0
end

-- Öffentliche API: vom Server erzeugte Instanzen vor dem Flagging schützen.
function InstanceDetection:Authorize(instance)
	if typeof(instance) ~= "Instance" then
		return false
	end
	local ok = pcall(function()
		instance:SetAttribute("HeadcraftServerInstance", true)
	end)
	return ok
end

function InstanceDetection:OnCharacter(_player, _character)
	-- Der Pro-Character-Cache wird im Heartbeat bei Wechsel erneuert.
end

function InstanceDetection:_prune(now)
	if now - self._lastPrune < (tonumber(self._config.PruneInterval) or DEFAULTS.PruneInterval) then
		return
	end
	self._lastPrune = now
	for part, record in pairs(self._trackedParts) do
		if part.Parent == nil or now - record.Last > 10 then
			self._trackedParts[part] = nil
			self._trackedCount = math.max(0, self._trackedCount - 1)
		end
	end
end

function InstanceDetection:_scanWorkspace(ctx, state, player, root, character, cfg, now)
	local radius = math.clamp(tonumber(cfg.Radius) or DEFAULTS.Radius, 4, 100)
	local maxParts = math.clamp(math.floor(tonumber(cfg.MaxParts) or DEFAULTS.MaxParts), 1, 32)
	local minSpeed = math.max(tonumber(cfg.MinSpeed) or DEFAULTS.MinSpeed, 1)
	local minAge = math.max(tonumber(cfg.MinAgeSeconds) or DEFAULTS.MinAgeSeconds, 0.1)

	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude

	local ok, parts = pcall(function()
		return Workspace:GetPartBoundsInRadius(root.Position, radius, params)
	end)
	if not ok or type(parts) ~= "table" then
		return
	end

	local inspected = 0
	for _, part in ipairs(parts) do
		if inspected >= maxParts then
			break
		end
		if part:IsA("BasePart") and not part.Anchored and not part:IsDescendantOf(character) then
			inspected += 1
			if not isAuthorized(part) then
				local ownerOk, owner = pcall(function()
					return part:GetNetworkOwner()
				end)
				if ownerOk and owner == player then
					local record = self._trackedParts[part]
					if not record then
						if self._trackedCount < (tonumber(cfg.MaxTrackedParts) or DEFAULTS.MaxTrackedParts) then
							record = { Since = now, Last = now }
							self._trackedParts[part] = record
							self._trackedCount += 1
						end
					else
						record.Last = now
						local speedOk, speed = pcall(function()
							return part.AssemblyLinearVelocity.Magnitude
						end)
						if speedOk and type(speed) == "number" and speed > minSpeed and now - record.Since >= minAge
							and now - (state._InstanceReport or 0) >= (tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval) then
							state._InstanceReport = now
							ctx.Report(player.UserId, "Instance", self._severity, 0.6, {
								Reason = "ClientPart",
								Part = part:GetFullName(),
								Class = part.ClassName,
								Speed = speed,
							})
							return
						end
					end
				end
			end
		end
	end
end

function InstanceDetection:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	local character = state.Character
	local root = state.Root
	if not character or not root or not root:IsA("BasePart") then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local now = os.clock()
	self:_prune(now)
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 0.25)
	if now - (state._InstanceLastCheck or 0) < interval then
		return
	end
	state._InstanceLastCheck = now

	if state._InstanceCharacter ~= character then
		state._InstanceCharacter = character
		state._InstanceSeen = {}
	end
	local seen = state._InstanceSeen or {}
	state._InstanceSeen = seen

	local maxDescendants = math.clamp(math.floor(tonumber(cfg.MaxDescendants) or DEFAULTS.MaxDescendants), 1, 400)
	local minAge = math.max(tonumber(cfg.MinAgeSeconds) or DEFAULTS.MinAgeSeconds, 0.1)
	local inspected = 0
	-- Client-erzeugte Instanzen replizieren nicht zum Server: Jeder Mover, den der Server im Character sieht,
	-- wurde vom Spiel erzeugt. Die Prüfung ist daher nur aktiv, wenn das Spiel seine eigenen Mover über
	-- InstanceDetection:Authorize markiert (Modules.Instance.StrictMovers = true). Exploit-Bewegung durch
	-- lokale Mover erkennen Speed/Fly/Physics anhand der beobachteten Bewegung.
	local characterObjects = if cfg.StrictMovers == true then character:GetDescendants() else {}
	for _, object in ipairs(characterObjects) do
		inspected += 1
		if inspected > maxDescendants then
			break
		end
		if MOVER_CLASSES[object.ClassName] and not isAuthorized(object) then
			local record = seen[object]
			if not record then
				seen[object] = { Since = now }
			elseif now - record.Since >= minAge and now - (state._InstanceReport or 0) >= (tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval) then
				record.Since = now
				state._InstanceReport = now
				local enabledOk, enabled = pcall(function()
					return object.Enabled
				end)
				ctx.Report(player.UserId, "Instance", self._severity, 0.6, {
					Reason = "ClientBodyMover",
					Instance = object:GetFullName(),
					Class = object.ClassName,
					Enabled = enabledOk and enabled or nil,
				})
			end
		end
	end

	for object in pairs(seen) do
		if object.Parent == nil or not object:IsDescendantOf(character) then
			seen[object] = nil
		end
	end

	self:_scanWorkspace(ctx, state, player, root, character, cfg, now)
end

function InstanceDetection:Destroy()
	table.clear(self._trackedParts)
	self._trackedCount = 0
end

return InstanceDetection
