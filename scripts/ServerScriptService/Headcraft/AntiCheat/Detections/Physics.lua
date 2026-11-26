--!strict
-- Headcraft AntiCheat — Detektion: Physics
-- Wertet serverseitig beobachtbare Physik-Zustände aus: unplausible
-- Assembly-Geschwindigkeiten, Fling-Spitzen und missbrauchte Netzwerk-Ownership
-- an ungesicherten Teilen in der Nähe des Characters. Vom Client gesendete Werte
-- werden nicht verwendet; Ausnahmen laufen über MovementExceptions.
local Workspace = workspace

local Physics = {
	Name = "Physics",
	Category = "Physics",
}

local DEFAULTS = {
	MaxLinearSpeed = 120,
	MaxAngularSpeed = 25,
	SpeedSamples = 3,
	FlingDelta = 140,
	MinFlingSpeed = 60,
	NetworkRadius = 28,
	NetworkMaxParts = 8,
	NetworkMaxSpeed = 90,
	ScanInterval = 1,
	ReportInterval = 1.5,
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Swimming] = true,
}

local function isSecured(part)
	if part:HasTag("HeadcraftNoclipIgnore") or part:HasTag("HeadcraftNetworkOwnerAllowed") then
		return true
	end
	if part:GetAttribute("HeadcraftServerOwned") == true or part:GetAttribute("HeadcraftServerInstance") == true then
		return true
	end
	return false
end

function Physics:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Physics or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Physics) or "High"
end

function Physics:OnCharacter(_player, _character)
	-- Der Zustand liegt im DetectionManager; Samples werden im Heartbeat erneuert.
end

function Physics:_scanNetworkOwnership(ctx, state, player, root, character, cfg, now)
	local radius = math.clamp(tonumber(cfg.NetworkRadius) or DEFAULTS.NetworkRadius, 4, 80)
	local maxParts = math.clamp(math.floor(tonumber(cfg.NetworkMaxParts) or DEFAULTS.NetworkMaxParts), 1, 32)
	local maxSpeed = math.max(tonumber(cfg.NetworkMaxSpeed) or DEFAULTS.NetworkMaxSpeed, 1)

	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude

	local ok, parts = pcall(function()
		return Workspace:GetPartBoundsInRadius(root.Position, radius, params)
	end)
	if not ok or type(parts) ~= "table" then
		return
	end

	local checked = 0
	for _, part in ipairs(parts) do
		if checked >= maxParts then
			break
		end
		if part:IsA("BasePart") and not part.Anchored and not part:IsDescendantOf(character) then
			checked += 1
			if not isSecured(part) then
				local ownerOk, owner = pcall(function()
					return part:GetNetworkOwner()
				end)
				if ownerOk and owner == player then
					local speedOk, speed = pcall(function()
						return part.AssemblyLinearVelocity.Magnitude
					end)
					if speedOk and type(speed) == "number" and speed > maxSpeed then
						local last = state._PhysicsNetworkReport or 0
						if now - last >= (tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval) then
							state._PhysicsNetworkReport = now
							ctx.Report(player.UserId, "Physics", self._severity, 0.65, {
								Reason = "NetworkOwnership",
								Part = part:GetFullName(),
								Speed = speed,
								Limit = maxSpeed,
							})
						end
						return
					end
				end
			end
		end
	end
end

function Physics:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player) then
		return
	end

	local character = state.Character
	local root = state.Root
	local humanoid = state.Humanoid
	if not character or not root or not root:IsA("BasePart") or not humanoid then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if humanoid.SeatPart then
		return
	end
	local hState = humanoid:GetState()
	if EXEMPT_STATES[hState] then
		return
	end

	local now = os.clock()
	local reportInterval = math.max(tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval, 0.2)

	local velocity = root.AssemblyLinearVelocity
	if state.OnGround and state.GroundPart and state.GroundPart:IsA("BasePart") then
		velocity = velocity - state.GroundPart.AssemblyLinearVelocity
	end
	local speed = velocity.Magnitude
	local angular = root.AssemblyAngularVelocity.Magnitude

	local expectedSpeed = 16
	if state.ExpectedHumanoid and type(state.ExpectedHumanoid.WalkSpeed) == "number" then
		expectedSpeed = state.ExpectedHumanoid.WalkSpeed
	end
	expectedSpeed = math.max(expectedSpeed, 0.1)

	local maxLinear = math.max(tonumber(cfg.MaxLinearSpeed) or DEFAULTS.MaxLinearSpeed, expectedSpeed * 3)
	local maxAngular = math.max(tonumber(cfg.MaxAngularSpeed) or DEFAULTS.MaxAngularSpeed, 1)

	if speed > maxLinear or angular > maxAngular then
		state._PhysicsSpeedSamples = (state._PhysicsSpeedSamples or 0) + 1
	else
		state._PhysicsSpeedSamples = 0
	end

	local needSamples = math.clamp(math.floor(tonumber(cfg.SpeedSamples) or DEFAULTS.SpeedSamples), 1, 20)
	if state._PhysicsSpeedSamples >= needSamples and now - (state._PhysicsReport or 0) >= reportInterval then
		state._PhysicsReport = now
		state._PhysicsSpeedSamples = 0
		ctx.Report(player.UserId, "Physics", self._severity, 0.6, {
			Reason = "ExcessiveVelocity",
			Speed = speed,
			AngularSpeed = angular,
			MaxLinear = maxLinear,
			MaxAngular = maxAngular,
		})
	end

	local previous = state._PhysicsLastVelocity
	if previous then
		local delta = (velocity - previous).Magnitude
		local flingDelta = math.max(tonumber(cfg.FlingDelta) or DEFAULTS.FlingDelta, 1)
		local minFling = math.max(tonumber(cfg.MinFlingSpeed) or DEFAULTS.MinFlingSpeed, 1)
		if delta > flingDelta and speed > minFling and now - (state._PhysicsFlingReport or 0) >= reportInterval then
			state._PhysicsFlingReport = now
			ctx.Report(player.UserId, "Physics", self._severity, 0.75, {
				Reason = "Fling",
				Delta = delta,
				Speed = speed,
				Ping = state.Ping,
			})
		end
	end
	state._PhysicsLastVelocity = velocity

	local scanInterval = math.max(tonumber(cfg.ScanInterval) or DEFAULTS.ScanInterval, 0.25)
	if now - (state._PhysicsLastScan or 0) >= scanInterval then
		state._PhysicsLastScan = now
		self:_scanNetworkOwnership(ctx, state, player, root, character, cfg, now)
	end
end

return Physics
