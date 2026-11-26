--!strict
-- Headcraft AntiCheat — Detektion: Fly
-- Erkannt wird Zeit in der Luft ohne Bodenkontakt (Raycast nach unten), Y-Geschwindigkeit
-- und Humanoid-Status. Schwimmen, Klettern, Sitzen sowie Ragdoll/Physik sind ausgenommen.

local Workspace = workspace

local Fly = {
	Name = "Fly",
	Category = "Fly",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.Swimming] = true,
	[Enum.HumanoidStateType.Climbing] = true,
	[Enum.HumanoidStateType.Seated] = true,
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

function Fly:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Fly or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Fly
	self._severity = self._config.Severity or configSeverity or "High"
end

function Fly:OnCharacter(player, character)
end

function Fly:OnHeartbeat(ctx, state, dt)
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

	local origin = root.Position + Vector3.new(0, 0.5, 0)
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude
	local result = Workspace:Raycast(origin, Vector3.new(0, -(cfg.RaycastDistance or 7), 0), params)
	local onGround = result ~= nil

	if onGround then
		state._FlyAirTime = 0
		return
	end

	state._FlyAirTime = (state._FlyAirTime or 0) + dt
	local airTimeLimit = cfg.AirTime or 1.2
	if state._FlyAirTime < airTimeLimit then
		return
	end

	local vy = root.AssemblyLinearVelocity.Y
	local minFallVelocity = cfg.MinFallVelocity or -8
	if vy <= minFallVelocity then
		-- Schneller Fall (z. B. nach Sprung von einem hohen Objekt) ist kein Flug.
		state._FlyAirTime = airTimeLimit * 0.5
		return
	end

	state._FlyAirTime = 0
	local bonus = vy > 0 and 0.2 or 0
	local confidence = math.clamp(0.5 + bonus, 0, 0.9)
	ctx.Report(player.UserId, "Fly", self._severity, confidence, {
		AirTime = state._FlyAirTime + dt,
		VelocityY = vy,
		PositionY = root.Position.Y,
		State = tostring(hState),
	})
end

return Fly
