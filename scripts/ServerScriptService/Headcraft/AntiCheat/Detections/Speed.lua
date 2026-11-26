--!strict
-- Headcraft AntiCheat — Detektion: Speed
-- Prueft horizontale Distanz pro Zeit gegen den erlaubten WalkSpeed plus Toleranz.
-- Die Erlaubnis kommt vom Server (ExpectedHumanoid / Defaults), nicht vom Client.

local Workspace = workspace

local Speed = {
	Name = "Speed",
	Category = "Speed",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
}

function Speed:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Speed or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Speed
	self._severity = self._config.Severity or configSeverity or "Medium"
end

function Speed:OnCharacter(player, character)
	-- Kein pro-Character-Zustand noetig; der State im DetectionManager traegt die Positionen.
end

function Speed:OnHeartbeat(ctx, state, dt)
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
	if not character or not root or not humanoid then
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
	if not state.LastPosition or not state.LastTime then
		return
	end

	local now = os.clock()
	local dtReal = now - state.LastTime
	if dtReal <= 0 or dtReal > 2 then
		return
	end

	local pos = root.Position
	local dist = (pos - state.LastPosition).Magnitude

	-- Geschwindigkeit relativ zum Boden (Plattformen/Fahrzeuge werden abgezogen)
	local vel = root.AssemblyLinearVelocity
	if state.GroundPart and state.GroundPart:IsA("BasePart") then
		vel = vel - state.GroundPart.AssemblyLinearVelocity
	end
	local horizontal = Vector3.new(vel.X, 0, vel.Z).Magnitude

	local expected = 16
	if state.ExpectedHumanoid and type(state.ExpectedHumanoid.WalkSpeed) == "number" then
		expected = state.ExpectedHumanoid.WalkSpeed
	end
	expected = math.max(expected, 0.1)

	local tolerance = (cfg.ToleranceStuds or 6) + expected * (cfg.ToleranceFactor or 0.12)
	local ping = type(state.Ping) == "number" and state.Ping or 0
	local pingStuds = expected * math.clamp(ping, 0, 1)
	local allowedPerTick = expected * dtReal + tolerance + pingStuds
	local maxSpeed = cfg.MaxSpeedStuds or 120

	local violated = false
	local info = {}

	if horizontal > maxSpeed then
		violated = true
		info.Reason = "MaxSpeed"
		info.ObservedSpeed = horizontal
		info.Limit = maxSpeed
	elseif dist > allowedPerTick and dist > 1 then
		violated = true
		info.Reason = "Speed"
		info.Distance = dist
		info.Allowed = allowedPerTick
		info.WalkSpeed = expected
		info.Ping = ping
	end

	if not violated then
		return
	end

	local confidence = math.clamp((self._ctx.Config.ConfidenceBase or 0.5), 0, (self._ctx.Config.ConfidenceMax or 0.95))
	ctx.Report(player.UserId, "Speed", self._severity, confidence, info)
end

return Speed
