--!strict
-- Headcraft AntiCheat — Detektion: Pattern
-- Statistische Auffälligkeit über Zeit: mehrere kleine, einzeln unauffällige
-- Verstöße aus unterschiedlichen Kategorien innerhalb eines Zeitfensters.
-- Die Quelle ist der Ringpuffer des DetectionManager; Pattern-Erkennungen und
-- Client-Indizien zählen nicht, damit keine Rückkopplung entsteht.
local Pattern = {
	Name = "Pattern",
	Category = "Pattern",
}

local DEFAULTS = {
	CheckInterval = 5,
	WindowSeconds = 90,
	Lookback = 200,
	MinViolations = 4,
	MinCategories = 2,
	MaxConfidence = 0.6,
	ReportInterval = 30,
}

function Pattern:Init(ctx)
	self._ctx = ctx
	self._config = ctx.Config.Modules.Pattern or {}
	self._severity = self._config.Severity or (ctx.Config.Severity and ctx.Config.Severity.Pattern) or "Low"
end

function Pattern:OnCharacter(_player, _character)
	-- Zeitbasierte Auswertung; kein eigener Character-Zustand nötig.
end

function Pattern:OnHeartbeat(ctx, state, _dt)
	local cfg = self._config
	if cfg.Enabled == false then
		return
	end

	local player = state.Player
	if type(state.GraceUntil) == "number" and os.clock() < state.GraceUntil then
		return
	end

	local nowClock = os.clock()
	local interval = math.max(tonumber(cfg.CheckInterval) or DEFAULTS.CheckInterval, 1)
	if nowClock - (state._PatternLastCheck or 0) < interval then
		return
	end
	state._PatternLastCheck = nowClock
	if nowClock - (state._PatternLastReport or 0) < math.max(tonumber(cfg.ReportInterval) or DEFAULTS.ReportInterval, 5) then
		return
	end

	local framework = ctx.Framework
	if not framework or type(framework.TryGetService) ~= "function" then
		return
	end
	local ok, manager = pcall(function()
		return framework:TryGetService("DetectionManager")
	end)
	if not ok or not manager or type(manager.GetRecent) ~= "function" then
		return
	end

	local lookback = math.clamp(math.floor(tonumber(cfg.Lookback) or DEFAULTS.Lookback), 10, 1000)
	local okList, list = pcall(function()
		return manager:GetRecent(lookback, player.UserId)
	end)
	if not okList or type(list) ~= "table" then
		return
	end

	local now = workspace:GetServerTimeNow()
	local window = math.max(tonumber(cfg.WindowSeconds) or DEFAULTS.WindowSeconds, 10)
	local maxConfidence = math.clamp(tonumber(cfg.MaxConfidence) or DEFAULTS.MaxConfidence, 0, 1)

	local count = 0
	local categories = {}
	for _, detection in ipairs(list) do
		if type(detection) == "table" and type(detection.Timestamp) == "number" then
			if detection.Category ~= "Pattern" and detection.Category ~= "ClientReport" then
				if now - detection.Timestamp >= 0 and now - detection.Timestamp <= window then
					local confidence = tonumber(detection.Confidence) or 1
					if confidence <= maxConfidence then
						count += 1
						categories[detection.Category] = (categories[detection.Category] or 0) + 1
					end
				end
			end
		end
	end

	local distinct = 0
	local top = {}
	for category, amount in pairs(categories) do
		distinct += 1
		table.insert(top, { Category = category, Count = amount })
		if #top > 32 then
			break
		end
	end
	table.sort(top, function(a, b)
		return a.Count > b.Count
	end)

	if count < math.clamp(math.floor(tonumber(cfg.MinViolations) or DEFAULTS.MinViolations), 2, 100)
		or distinct < math.clamp(math.floor(tonumber(cfg.MinCategories) or DEFAULTS.MinCategories), 1, 12) then
		return
	end

	state._PatternLastReport = nowClock
	ctx.Report(player.UserId, "Pattern", self._severity, 0.45, {
		WindowSeconds = window,
		Violations = count,
		Categories = distinct,
		Top = top,
	})
end

return Pattern
