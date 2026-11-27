--!nonstrict
-- Headcraft Premium: prüft serverseitig, ob der Besitzer des Spiels die Headcraft-Gamepasses
-- besitzt. Bei Gruppenspielen zählt der Gruppenbesitzer. Gekauft wird einmal, danach gilt die
-- Funktion im ganzen Spiel. Fehler beim Abfragen ändern einen bekannten Stand nicht.

local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local GroupService = game:GetService("GroupService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Headcraft.Shared
local Constants = require(Shared.Constants)

local PremiumService = {
	Name = "PremiumService",
	Dependencies = { "RemoteService", "EventService" },
}

-- Gamepasses aus dem Headcraft-Spiel (Universe 10779171145).
local FEATURES = {
	ServerLock = {
		PassId = 2100000922,
		Title = "Server Lock",
		Price = 249,
		Description = "lockserver und unlockserver: Ein gesperrter Server lässt nur Staff beitreten.",
	},
	CrossServer = {
		PassId = 2099454916,
		Title = "Cross-Server",
		Price = 499,
		Description = "globalannounce, globalkick und serverlist wirken über alle Server des Spiels.",
	},
	AntiCheatEnforce = {
		PassId = 2099862873,
		Title = "Anti-Cheat Enforce",
		Price = 999,
		Description = "Automatisches Warnen, Kicken und Bannen sowie Positionskorrektur im Enforce-Modus.",
	},
}
local ORDER = { "ServerLock", "CrossServer", "AntiCheatEnforce" }
local REFRESH_SECONDS = 300

local framework: any
local owned: { [string]: boolean } = {}
local checkedAt = 0
local ownerId: number? = nil
local ownerResolved = false
local refreshing = false
local connections: { RBXScriptConnection } = {}
local running = false

local function log(level: string, message: string, data: any?)
	if framework == nil or type(framework.Log) ~= "table" then
		return
	end
	pcall(function()
		framework.Log:Write("System", level, "PremiumService", message, data)
	end)
end

local function getService(name: string): any?
	if framework == nil or type(framework.TryGetService) ~= "function" then
		return nil
	end
	return framework:TryGetService(name)
end

local function resolveOwner(): number?
	if ownerResolved then
		return ownerId
	end
	local creatorId = game.CreatorId
	if type(creatorId) ~= "number" or creatorId <= 0 then
		-- Unveröffentlichte Places haben keinen Besitzer; dort bleibt Premium gesperrt.
		ownerResolved = true
		ownerId = nil
		return nil
	end
	if game.CreatorType == Enum.CreatorType.Group then
		local ok, info = pcall(GroupService.GetGroupInfoAsync, GroupService, creatorId)
		if not ok or type(info) ~= "table" or type(info.Owner) ~= "table" or type(info.Owner.Id) ~= "number" then
			-- Nicht als aufgelöst markieren, damit der nächste Refresh es erneut versucht.
			log("Warn", "Gruppenbesitzer konnte nicht ermittelt werden", { groupId = creatorId })
			return nil
		end
		ownerId = info.Owner.Id
	else
		ownerId = creatorId
	end
	ownerResolved = true
	return ownerId
end

local function notifyStaff(title: string, message: string, kind: string?)
	local remote = getService("RemoteService")
	if remote == nil or type(remote.PushToPermission) ~= "function" then
		return
	end
	pcall(remote.PushToPermission, remote, Constants.Permissions.AdminPanel, Constants.Channels.Toast, {
		kind = kind or "info",
		title = title,
		message = message,
	})
end

local function setOwned(feature: string, value: boolean)
	local before = owned[feature] == true
	owned[feature] = value
	if before == value then
		return
	end
	local eventService = getService("EventService")
	if eventService ~= nil and type(eventService.Fire) == "function" then
		pcall(eventService.Fire, eventService, Constants.Events.ConfigChanged, {
			path = "Premium." .. feature,
			value = value,
		})
	end
	if value then
		notifyStaff("Headcraft Premium", FEATURES[feature].Title .. " ist jetzt freigeschaltet.", "success")
		log("Info", "Premium-Funktion freigeschaltet", { feature = feature })
	else
		log("Info", "Premium-Funktion nicht mehr im Besitz", { feature = feature })
	end
end

function PremiumService:Init(currentFramework: any)
	framework = currentFramework
	table.clear(owned)
	for _, feature in ipairs(ORDER) do
		owned[feature] = false
	end
end

function PremiumService:Refresh(): boolean
	if refreshing then
		return false
	end
	refreshing = true
	local userId = resolveOwner()
	if userId ~= nil then
		for _, feature in ipairs(ORDER) do
			local ok, result = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService,
				userId, FEATURES[feature].PassId)
			if ok then
				setOwned(feature, result == true)
			else
				log("Warn", "Gamepass-Abfrage fehlgeschlagen", { feature = feature, error = tostring(result) })
			end
		end
	end
	checkedAt = os.time()
	refreshing = false
	return true
end

function PremiumService:Start()
	running = true
	table.insert(connections, MarketplaceService.PromptGamePassPurchaseFinished:Connect(
		function(player: Player, passId: number, purchased: boolean)
			if not purchased or player.UserId ~= resolveOwner() then
				return
			end
			for _, feature in ipairs(ORDER) do
				if FEATURES[feature].PassId == passId then
					setOwned(feature, true)
				end
			end
		end))
	table.insert(connections, Players.PlayerAdded:Connect(function(player: Player)
		if player.UserId == resolveOwner() then
			task.spawn(function()
				self:Refresh()
			end)
		end
	end))
	self:Refresh()
	task.spawn(function()
		while running do
			task.wait(REFRESH_SECONDS)
			if running then
				self:Refresh()
			end
		end
	end)
end

function PremiumService:IsFeature(feature: any): boolean
	return type(feature) == "string" and FEATURES[feature] ~= nil
end

function PremiumService:Has(feature: any): boolean
	if type(feature) ~= "string" or FEATURES[feature] == nil then
		return false
	end
	if os.time() - checkedAt > REFRESH_SECONDS * 2 and not refreshing then
		task.spawn(function()
			self:Refresh()
		end)
	end
	return owned[feature] == true
end

function PremiumService:GetOwnerId(): number?
	return resolveOwner()
end

function PremiumService:GetFeature(feature: any): any?
	if type(feature) ~= "string" then
		return nil
	end
	local info = FEATURES[feature]
	if info == nil then
		return nil
	end
	return {
		Key = feature,
		Title = info.Title,
		Price = info.Price,
		PassId = info.PassId,
		Description = info.Description,
		Owned = owned[feature] == true,
	}
end

function PremiumService:GetStatus(): any
	local list = {}
	for _, feature in ipairs(ORDER) do
		table.insert(list, self:GetFeature(feature))
	end
	return {
		ownerId = resolveOwner(),
		checkedAt = checkedAt,
		features = list,
	}
end

-- Text für gesperrte Aktionen. Nennt Funktion, Preis und den Weg zum Freischalten.
function PremiumService:LockedMessage(feature: any): string
	local info = type(feature) == "string" and FEATURES[feature] or nil
	if info == nil then
		return "Diese Premium-Funktion ist nicht verfügbar."
	end
	return string.format("%s ist eine Headcraft-Premium-Funktion (%d Robux). Der Spielbesitzer schaltet sie mit ;premium %s frei.",
		info.Title, info.Price, feature)
end

-- Öffnet den Kauf für den Spielbesitzer. Andere Spieler würden nichts freischalten.
function PremiumService:Prompt(player: any, feature: any): (boolean, string)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent == nil then
		return false, "Ungültiger Spieler."
	end
	local info = type(feature) == "string" and FEATURES[feature] or nil
	if info == nil then
		return false, "Unbekannte Premium-Funktion. Möglich: ServerLock, CrossServer, AntiCheatEnforce."
	end
	if owned[feature] == true then
		return false, info.Title .. " ist bereits freigeschaltet."
	end
	local owner = resolveOwner()
	if owner == nil then
		return false, "Premium funktioniert nur in einem veröffentlichten Spiel."
	end
	if player.UserId ~= owner then
		return false, "Nur der Besitzer des Spiels kann " .. info.Title .. " freischalten."
	end
	local ok, err = pcall(MarketplaceService.PromptGamePassPurchase, MarketplaceService, player, info.PassId)
	if not ok then
		return false, "Der Kauf konnte nicht geöffnet werden: " .. tostring(err)
	end
	return true, "Kauf von " .. info.Title .. " geöffnet."
end

function PremiumService:Destroy()
	running = false
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)
	framework = nil
end

return PremiumService
