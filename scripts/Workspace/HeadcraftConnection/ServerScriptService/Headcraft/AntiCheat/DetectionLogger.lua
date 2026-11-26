--!nonstrict
local DetectionLogger = {
	Name = "DetectionLogger",
	Dependencies = {},
}

function DetectionLogger:Init(framework)
	self._framework = framework
	self._entries = {}
	self._head = 1
	self._size = 0
	self._capacity = 1000
	self._throttle = {}
end

function DetectionLogger:_push(detection)
	self._entries[self._head] = detection
	self._head = self._head % self._capacity + 1
	self._size = math.min(self._size + 1, self._capacity)
end

function DetectionLogger:Write(detection)
	self:_push(detection)
	self._framework.Log:Write("Security", "Warn", "AntiCheat", `{detection.Category} bei {detection.UserId}`, detection)
	local key = `{detection.UserId}:{detection.Category}`
	local now = os.clock()
	local prior = self._throttle[key]
	if prior and now - prior.time < 2 then
		prior.count += 1
		return
	end
	local suppressed = prior and prior.count or 0
	self._throttle[key] = { time = now, count = 0 }
	if suppressed > 0 then detection.Metadata.SuppressedCount = suppressed end
	local eventService = self._framework:TryGetService("EventService")
	if eventService then eventService:Fire("Detection", { detection = detection }) end
	local remote = self._framework:TryGetService("RemoteService")
	if remote then remote:PushToPermission("AntiCheat.ViewDetections", "Detection", detection) end
	local sync = self._framework:TryGetService("SyncManager")
	if sync and sync.QueueDetection then sync:QueueDetection(detection) end
end

function DetectionLogger:Destroy()
	table.clear(self._entries)
	table.clear(self._throttle)
end

return DetectionLogger
