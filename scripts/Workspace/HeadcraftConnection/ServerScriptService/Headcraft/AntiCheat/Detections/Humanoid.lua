--!strict
-- Headcraft AntiCheat — Detektion: Humanoid
-- WalkSpeed/JumpPower/HipHeight/PlatformStand/MaxHealth/Health-Regeneration.
-- Client-Property-Änderungen replizieren nicht (per Vertrag), daher wird die
-- physikalisch beobachtete Bewegung gewertet.

local Workspace = workspace

local Humanoid = {
	Name = "Humanoid",
	Category = "Humanoid",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

function Humanoid:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Humanoid or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Humanoid
	self._severity = self._config.Severity or configSeverity or "Medium"
end

function Humanoid:OnCharacter(player, character)
end

function Humanoid:OnHeartbeat(ctx, state, dt)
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

	local expected = state.ExpectedHumanoid or {}
	local now = os.clock()

	-- MaxHealth weicht vom erwarteten Wert ab.
	local maxHealth = humanoid.MaxHealth
	if type(maxHealth) == "number" and type(expected.MaxHealth) == "number" and maxHealth ~= expected.MaxHealth then
		ctx.Report(player.UserId, "Humanoid", self._severity, 0.4, {
			Reason = "MaxHealth",
			MaxHealth = maxHealth,
			Expected = expected.MaxHealth,
		})
	end

	-- PlatformStand ohne Sitz, Fahrzeug oder Ragdoll/Physik-Zustand.
	if humanoid.PlatformStand == true then
		local hState = humanoid:GetState()
		if not EXEMPT_STATES[hState] then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.4, {
				Reason = "PlatformStand",
				State = tostring(hState),
			})
		end
	end

	-- Health-Regeneration: physikalisch nicht plausible Heilung pro Sekunde.
	local health = humanoid.Health
	local lastHealth = state._HumanoidLastHealth
	local lastTime = state._HumanoidLastTime
	if lastHealth and lastTime and now - lastTime >= 1 then
		local regen = health - lastHealth
		if regen > (cfg.HealthRegenPerSecond or 6) then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.4, {
				Reason = "HealthRegen",
				RegenPerSecond = regen,
			})
		end
	end
	state._HumanoidLastHealth = health
	state._HumanoidLastTime = now

	-- WalkSpeed-Beobachtung (nur extreme Abweichung; das Speed-Modul deckt den Normalfall ab).
	local expectedWS = type(expected.WalkSpeed) == "number" and expected.WalkSpeed or 16
	if state.OnGround and state.GroundPart and state.GroundPart:IsA("BasePart") then
		local vel = root.AssemblyLinearVelocity - state.GroundPart.AssemblyLinearVelocity
		local horizontal = Vector3.new(vel.X, 0, vel.Z).Magnitude
		local limit = expectedWS * (1 + (cfg.SpeedTolerance or 1.0)) + 8
		if horizontal > limit and horizontal > 45 then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.5, {
				Reason = "WalkSpeed",
				ObservedSpeed = horizontal,
				Expected = expectedWS,
			})
		end
	end

	-- HipHeight im Stand: Entfernung Wurzelteil bis Boden gegen erwarteten Wert.
	if state.OnGround and state.GroundY then
		local observed = root.Position.Y - state.GroundY
		-- Erwarteter Abstand Wurzelteil-Mitte → Boden: R15 = HipHeight + halbe Root-Höhe, R6 = Beinlänge (2) + halbe Root-Höhe.
		local hum = state.Humanoid
		local hipHeight = type(expected.HipHeight) == "number" and expected.HipHeight or (hum and hum.HipHeight or 2)
		local legLength = (hum and hum.RigType == Enum.HumanoidRigType.R6) and 2 or hipHeight
		local expectedHH = legLength + root.Size.Y / 2
		local diff = math.abs(observed - expectedHH)
		if diff > (cfg.HipHeightTolerance or 2.2) then
			ctx.Report(player.UserId, "Humanoid", self._severity, 0.3, {
				Reason = "HipHeight",
				Observed = observed,
				Expected = expectedHH,
			})
		end
	end
end

return Humanoid
