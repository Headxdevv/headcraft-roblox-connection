--!strict
-- Headcraft AntiCheat — Detektion: Jump
-- Infinite Jump: Hoehengewinn in der Luft ohne Bodenkontakt.
-- JumpPower/JumpHeight-Manipulation: beobachtete Sprunghoehe gegen erwartete Werte.

local Workspace = workspace

local Jump = {
	Name = "Jump",
	Category = "Jump",
}

local EXEMPT_STATES = {
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

local function expectedJumpHeight(expected, gravity)
	if type(expected.JumpHeight) == "number" and expected.JumpHeight > 0 then
		return expected.JumpHeight
	end
	if type(expected.JumpPower) == "number" and expected.JumpPower > 0 and type(gravity) == "number" and gravity > 0 then
		return (expected.JumpPower * expected.JumpPower) / (2 * gravity)
	end
	return 7.2
end

function Jump:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Jump or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Jump
	self._severity = self._config.Severity or configSeverity or "Medium"
end

function Jump:OnCharacter(player, character)
end

function Jump:OnHeartbeat(ctx, state, dt)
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

	local expected = state.ExpectedHumanoid or {}
	local gravity = Workspace.Gravity
	local expHeight = expectedJumpHeight(expected, gravity)
	local jumpTolerance = cfg.JumpHeightTolerance or 0.3
	local extraHeight = cfg.MaxExtraHeight or 1.5
	local landingLimit = expHeight * (1 + jumpTolerance) + 1
	local midAirLimit = expHeight * 2 + extraHeight

	local nowY = root.Position.Y
	local onGround = state.OnGround

	if onGround then
		if state._JumpWasInAir then
			-- Gerade gelandet: Ueberhoehte Sprunghoehe bei Rueckkehr auf Startniveau.
			local groundY = state._JumpGroundY or nowY
			local apex = state._JumpApexY or nowY
			local gained = apex - groundY
			if math.abs(nowY - groundY) <= 2.5 and gained > landingLimit then
				ctx.Report(player.UserId, "Jump", self._severity, 0.6, {
					Reason = "JumpPowerManipulation",
					GainedHeight = gained,
					Expected = expHeight,
				})
			end
		end
		state._JumpWasInAir = false
		state._JumpGroundY = nowY
		state._JumpApexY = nowY
	else
		if not state._JumpWasInAir then
			state._JumpWasInAir = true
			state._JumpGroundY = nowY
			state._JumpApexY = nowY
		end
		if nowY > (state._JumpApexY or nowY) then
			state._JumpApexY = nowY
		end
		local gained = nowY - (state._JumpGroundY or nowY)
		if gained > midAirLimit then
			ctx.Report(player.UserId, "Jump", self._severity, 0.65, {
				Reason = "InfiniteJump",
				GainedHeight = gained,
				Expected = expHeight,
			})
			state._JumpApexY = nowY
			state._JumpGroundY = nowY
		end
	end
end

return Jump
