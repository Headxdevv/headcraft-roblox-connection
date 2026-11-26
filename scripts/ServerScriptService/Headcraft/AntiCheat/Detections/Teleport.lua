--!strict
-- Headcraft AntiCheat — Detektion: Teleport
-- Sprung > X Studs in einem Sample ohne MovementException.

local Teleport = {
	Name = "Teleport",
	Category = "Teleport",
}

function Teleport:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Teleport or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Teleport
	self._severity = self._config.Severity or configSeverity or "High"
end

function Teleport:OnCharacter(player, character)
end

function Teleport:OnHeartbeat(ctx, state, dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end
	local player = state.Player
	local movement = ctx.MovementExceptions
	if movement and type(movement.IsExempt) == "function" and movement:IsExempt(player, "Teleport") then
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
	if not state.LastPosition or not state.LastTime then
		return
	end

	local now = os.clock()
	local dtReal = now - state.LastTime
	if dtReal <= 0 then
		return
	end

	local dist = (root.Position - state.LastPosition).Magnitude
	local maxStuds = cfg.MaxStuds or 70
	if dist > maxStuds then
		local confidence = math.clamp(0.7 + (dist - maxStuds) / 300, 0, 0.99)
		ctx.Report(player.UserId, "Teleport", self._severity, confidence, {
			Distance = dist,
			Dt = dtReal,
			MaxStuds = maxStuds,
		})
	end
end

return Teleport
