--!strict
-- Headcraft AntiCheat — Detektion: Character
-- Vergleicht den serverseitig beobachteten Character mit einer Baseline beim
-- Spawn: fehlende/umbenannte Pflichtteile, gelöschtes Rootteil, ungewöhnliche
-- Größe bzw. Scale und veränderte Motor6D-Verbindungen.
local Players = game:GetService("Players")

local Character = {
	Name = "Character",
	Category = "Character",
}

local DEFAULTS = {
	CheckInterval = 1,
	MaxSizeFactor = 1.4,
	MaxScaleFactor = 1.5,
	JointTolerance = 0.15,
	MaxJoints = 40,
}

local function cframeDiff(current, baseline)
	local relative = current * baseline:Inverse()
	local translation = relative.Position.Magnitude
	local rx, ry, rz = relative:ToEulerAnglesXYZ()
	return translation + math.abs(rx) + math.abs(ry) + math.abs(rz)
end

function Character:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Character or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Character) or "High"
	self._profiles = {}
	self._removeConnection = Players.PlayerRemoving:Connect(function(player)
		self._profiles[player] = nil
	end)
end

function Character:_snapshot(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootSize = nil
	if root and root:IsA("BasePart") then
		rootSize = root.Size
	end
	local scale = nil
	local scaleOk, observedScale = pcall(function()
		return character:GetScale()
	end)
	if scaleOk and type(observedScale) == "number" then
		scale = observedScale
	end

	local maxJoints = math.clamp(math.floor(tonumber(self._config.MaxJoints) or DEFAULTS.MaxJoints), 1, 200)
	local joints = {}
	local found = 0
	for _, object in ipairs(character:GetDescendants()) do
		if object:IsA("Motor6D") then
			found += 1
			if found <= maxJoints then
				joints[object] = {
					C0 = object.C0,
					C1 = object.C1,
					Part0 = object.Part0,
					Part1 = object.Part1,
				}
			end
		end
	end

	return {
		Character = character,
		HasRoot = root ~= nil,
		HasHumanoid = humanoid ~= nil,
		HasHead = character:FindFirstChild("Head") ~= nil,
		RootSize = rootSize,
		Scale = scale,
		Joints = joints,
	}
end

function Character:OnCharacter(player, character)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or typeof(character) ~= "Instance" then
		return
	end
	self._profiles[player] = self:_snapshot(character)
end

function Character:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	local character = state.Character
	if not character then
		return
	end
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local profile = self._profiles[player]
	if not profile or profile.Character ~= character then
		profile = self:_snapshot(character)
		self._profiles[player] = profile
	end

	local now = os.clock()
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 0.25)
	if now - (profile.LastCheck or 0) < interval then
		return
	end
	profile.LastCheck = now
	if now - (profile.LastReport or 0) < interval then
		return
	end

	local function report(reason, confidence, extra)
		profile.LastReport = now
		local info = { Reason = reason }
		if type(extra) == "table" then
			for key, value in pairs(extra) do
				info[key] = value
			end
		end
		ctx.Report(player.UserId, "Character", self._severity, confidence, info)
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")

	if profile.HasRoot and not root then
		report("RootMissing", 0.75, { Expected = "HumanoidRootPart" })
		return
	end
	if profile.HasHumanoid and not humanoid then
		report("HumanoidMissing", 0.7)
		return
	end
	if profile.HasHead and not character:FindFirstChild("Head") then
		report("PartMissing", 0.65, { Expected = "Head" })
		return
	end

	if profile.RootSize and root and root:IsA("BasePart") then
		local size = root.Size
		local base = profile.RootSize
		local factor = math.max(
			math.abs(size.X - base.X) / math.max(base.X, 0.01),
			math.abs(size.Y - base.Y) / math.max(base.Y, 0.01),
			math.abs(size.Z - base.Z) / math.max(base.Z, 0.01)
		)
		if factor > (tonumber(cfg.MaxSizeFactor) or DEFAULTS.MaxSizeFactor) then
			report("RootScale", 0.6, { Factor = factor, Expected = tostring(base) })
			return
		end
	end

	if profile.Scale then
		local scaleOk, scale = pcall(function()
			return character:GetScale()
		end)
		if scaleOk and type(scale) == "number" then
			local factor = math.abs(scale - profile.Scale) / math.max(math.abs(profile.Scale), 0.01)
			if factor > (tonumber(cfg.MaxScaleFactor) or DEFAULTS.MaxScaleFactor) then
				report("CharacterScale", 0.6, { Factor = factor, Expected = profile.Scale, Observed = scale })
				return
			end
		end
	end

	local tolerance = math.max(tonumber(cfg.JointTolerance) or DEFAULTS.JointTolerance, 0.01)
	for joint, baseline in pairs(profile.Joints) do
		if joint.Parent == nil or not joint:IsDescendantOf(character) then
			report("JointRemoved", 0.55, { Joint = joint.Name })
			return
		end
		if joint.Part0 ~= baseline.Part0 or joint.Part1 ~= baseline.Part1 then
			report("JointReattached", 0.5, { Joint = joint.Name })
			return
		end
		if cframeDiff(joint.C0, baseline.C0) > tolerance or cframeDiff(joint.C1, baseline.C1) > tolerance then
			report("JointModified", 0.5, { Joint = joint.Name })
			return
		end
	end

	local maxJoints = math.clamp(math.floor(tonumber(cfg.MaxJoints) or DEFAULTS.MaxJoints), 1, 200)
	local inspected = 0
	for _, object in ipairs(character:GetDescendants()) do
		if object:IsA("Motor6D") then
			inspected += 1
			if inspected > maxJoints then
				break
			end
			if profile.Joints[object] == nil then
				report("JointAdded", 0.35, { Joint = object.Name })
				return
			end
		end
	end
end

function Character:Destroy()
	if self._removeConnection then
		self._removeConnection:Disconnect()
		self._removeConnection = nil
	end
	table.clear(self._profiles)
end

return Character
