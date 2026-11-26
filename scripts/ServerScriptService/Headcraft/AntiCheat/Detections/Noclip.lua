--!strict
-- Headcraft AntiCheat — Detektion: Noclip
-- Raycast zwischen letzter und aktueller Position gegen kollidierende Geometrie.
-- Ausgenommen: Character selbst und Teile mit Tag „HeadcraftNoclipIgnore“.

local Workspace = workspace

local Noclip = {
	Name = "Noclip",
	Category = "Noclip",
}

local function isIgnoredPart(part, character)
	if part:IsDescendantOf(character) then
		return true
	end
	if part:HasTag("HeadcraftNoclipIgnore") then
		return true
	end
	return false
end

function Noclip:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Noclip or {}
	local configSeverity = ctx.Config.Severity and ctx.Config.Severity.Noclip
	self._severity = self._config.Severity or configSeverity or "High"
end

function Noclip:OnCharacter(player, character)
end

function Noclip:OnHeartbeat(ctx, state, dt)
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
	if not character or not root then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end
	if state.Humanoid and state.Humanoid.SeatPart then
		return
	end

	local now = os.clock()
	local lastPos = state._NoclipLastPosition
	if not lastPos then
		state._NoclipLastPosition = root.Position
		state._NoclipLastTime = now
		return
	end

	local dir = root.Position - lastPos
	local dist = dir.Magnitude
	if dist <= 0.05 then
		state._NoclipLastTime = now
		return
	end
	if dist > (cfg.MaxCheckDistance or 14) then
		-- Zu weit für eine Geh-Prüfung; das Teleport-Modul ist zuständig.
		state._NoclipLastPosition = root.Position
		state._NoclipLastTime = now
		return
	end

	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.FilterType = Enum.RaycastFilterType.Exclude
	local result = Workspace:Raycast(lastPos, dir, params)

	if result then
		local part = result.Instance
		if not isIgnoredPart(part, character) then
			local solid = false
			if part:IsA("BasePart") then
				solid = part.CanCollide == true
			else
				solid = true -- Terrain ist immer kollidierend
			end
			if solid then
				local dirUnit = dir / dist
				local dot = math.abs(result.Normal:Dot(dirUnit))
				if dot < 0.55 then
					-- Seiten-Treffer (Wand). Kopfober-Treffer (Treppe/Aufzug) werden ignoriert.
					local confidence = math.clamp(0.5 + dist / 200, 0, 0.9)
					ctx.Report(player.UserId, "Noclip", self._severity, confidence, {
						Distance = dist,
						Hit = part:GetFullName(),
						Material = part:IsA("BasePart") and tostring(part.Material) or "Terrain",
					})
				end
			end
		end
	end

	state._NoclipLastPosition = root.Position
	state._NoclipLastTime = now
end

return Noclip
