-- ================================================================
--  ADMIN PANEL SERVER SCRIPT
--  Place in: ServerScriptService as a Script (NOT LocalScript)
-- ================================================================

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting          = game:GetService("Lighting")
local Debris            = game:GetService("Debris")

local CONFIG = {
	OWNER        = "lupieper",
	PREFIX       = "!",
	ALT_PREFIX   = ":",
	COOLDOWN     = 1.5,
	MAX_WARNINGS = 3,
}

local RANKS      = { Player=0, Mod=1, Admin=2, Owner=3 }
local RANK_NAMES = { [0]="Player",[1]="Mod",[2]="Admin",[3]="Owner" }

-- ================================================================
--  EVENTS SECTION
--  Add event models to ReplicatedStorage named exactly as "model"
-- ================================================================
local EVENTS = {
	{ name="Taco Rain",       model="TacoRain",       desc="Tacos fall from the sky!",           duration=60 },
	{ name="Lightning Storm", model="LightningStorm", desc="A fierce lightning storm rolls in!", duration=60 },
	-- { name="EventName", model="ModelName", desc="Description", duration=60 },
}

-- ── SESSION DATA ─────────────────────────────────────────────────
local bannedPlayers  = {}
local playerRanks    = {}
local playerWarnings = {}
local mutedPlayers   = {}
local frozenPlayers  = {}
local godPlayers     = {}
local commandLogs    = {}
local chatLogs       = {}
local cooldowns      = {}
local serverLocked   = false

-- ── REMOTES ──────────────────────────────────────────────────────
local remotes = Instance.new("Folder")
remotes.Name   = "AdminRemotes"
remotes.Parent = ReplicatedStorage

local function mkEvent(n)
	local e = Instance.new("RemoteEvent"); e.Name=n; e.Parent=remotes; return e
end
local function mkFunc(n)
	local f = Instance.new("RemoteFunction"); f.Name=n; f.Parent=remotes; return f
end

local RE_Execute    = mkEvent("ExecuteCommand")
local RE_Feedback   = mkEvent("Feedback")
local RE_Event      = mkEvent("ExecuteEvent")
local RF_GetRank    = mkFunc("GetRank")
local RF_GetEvents  = mkFunc("GetEvents")

-- MessageEvent for styled announcements (matches the announcement script)
local MessageEvent = Instance.new("RemoteEvent")
MessageEvent.Name   = "MessageEvent"
MessageEvent.Parent = ReplicatedStorage

-- ── HELPERS ──────────────────────────────────────────────────────
local function getRank(userId)
	if playerRanks[userId] then return playerRanks[userId] end
	local p = Players:GetPlayerByUserId(userId)
	if p and p.Name == CONFIG.OWNER then return RANKS.Owner end
	return RANKS.Player
end

local function hasPerm(player, rank)
	return getRank(player.UserId) >= rank
end

local function fb(player, msg, isErr)
	RE_Feedback:FireClient(player, msg, isErr or false)
end

local function logCmd(player, cmd)
	table.insert(commandLogs, {player=player.Name, cmd=cmd, time=os.date("%H:%M:%S")})
	if #commandLogs > 200 then table.remove(commandLogs, 1) end
end

local function findPlayers(name, sender)
	name = name:lower()
	if name == "all"    then return Players:GetPlayers() end
	if name == "me"     then return {sender} end
	if name == "others" then
		local t = {}
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= sender then table.insert(t, p) end
		end
		return t
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Name:lower():find(name,1,true) or p.DisplayName:lower():find(name,1,true) then
			return {p}
		end
	end
	return {}
end

local function findOne(name, sender)
	return findPlayers(name, sender)[1]
end

local function checkCooldown(player)
	local now = tick()
	if (cooldowns[player.UserId] or 0) + CONFIG.COOLDOWN > now then return false end
	cooldowns[player.UserId] = now
	return true
end

local function rankCheck(sender, target)
	return getRank(target.UserId) >= getRank(sender.UserId) and target ~= sender
end

-- ================================================================
--  COMMANDS
-- ================================================================
local CMD = {}

-- ── MODERATION ───────────────────────────────────────────────────
CMD["kick"] = { rank=RANKS.Mod, exec=function(s,a)
	local reason = table.concat(a," ",2) or "No reason"
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if rankCheck(s,p) then fb(s,"Cannot kick "..p.Name.." (equal/higher rank).",true)
		else p:Kick("Kicked by "..s.Name..": "..reason); logCmd(s,"kick "..p.Name) end
	end
	fb(s,"✅ Kicked.")
end}

CMD["ban"] = { rank=RANKS.Admin, exec=function(s,a)
	local p = findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	if rankCheck(s,p) then return fb(s,"Cannot ban equal/higher rank.",true) end
	local reason = table.concat(a," ",2) or "No reason"
	bannedPlayers[p.UserId] = {reason=reason,by=s.Name,permanent=true}
	logCmd(s,"ban "..p.Name); p:Kick("Permanently banned: "..reason)
	fb(s,"🚫 Banned "..p.Name..".")
end}

CMD["tempban"] = { rank=RANKS.Admin, exec=function(s,a)
	local p = findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	local dur = tonumber(a[2]) or 3600
	local reason = table.concat(a," ",3) or "No reason"
	bannedPlayers[p.UserId] = {reason=reason,by=s.Name,expires=os.time()+dur}
	logCmd(s,"tempban "..p.Name)
	p:Kick("Temp banned for "..dur.."s: "..reason)
	fb(s,"⏱️ Temp banned "..p.Name.." for "..dur.."s.")
end}

CMD["unban"] = { rank=RANKS.Admin, exec=function(s,a)
	local name = (a[1] or ""):lower()
	for uid,_ in pairs(bannedPlayers) do
		local ok,n = pcall(function() return Players:GetNameFromUserIdAsync(uid) end)
		if ok and n:lower():find(name,1,true) then
			bannedPlayers[uid]=nil; logCmd(s,"unban "..n)
			return fb(s,"✅ Unbanned "..n..".")
		end
	end
	fb(s,"Player not in ban list.",true)
end}

CMD["mute"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		mutedPlayers[p.UserId]=true; logCmd(s,"mute "..p.Name)
		fb(p,"🔇 You have been muted by "..s.Name..".",true)
	end
	fb(s,"🔇 Muted.")
end}

CMD["unmute"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		mutedPlayers[p.UserId]=nil; logCmd(s,"unmute "..p.Name)
		fb(p,"🔊 You have been unmuted.",false)
	end
	fb(s,"🔊 Unmuted.")
end}

CMD["warn"] = { rank=RANKS.Mod, exec=function(s,a)
	local p = findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	local reason = table.concat(a," ",2) or "No reason"
	playerWarnings[p.UserId] = playerWarnings[p.UserId] or {}
	table.insert(playerWarnings[p.UserId],{reason=reason,by=s.Name,time=os.date("%H:%M")})
	local total = #playerWarnings[p.UserId]
	logCmd(s,"warn "..p.Name)
	fb(p,"⚠️ Warning "..total..": "..reason.." (by "..s.Name..")",true)
	fb(s,"⚠️ Warned "..p.Name.." ("..total.."/"..CONFIG.MAX_WARNINGS..")")
	if total >= CONFIG.MAX_WARNINGS then p:Kick("Auto-kicked: Too many warnings.") end
end}

CMD["warnings"] = { rank=RANKS.Mod, exec=function(s,a)
	local p = findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	local w = playerWarnings[p.UserId] or {}
	if #w==0 then return fb(s,p.Name.." has no warnings.") end
	local msg = p.Name.." has "..#w.." warning(s):\n"
	for i,wn in ipairs(w) do msg=msg.."["..i.."] "..wn.reason.." — by "..wn.by.." at "..wn.time.."\n" end
	fb(s,msg)
end}

CMD["clearwarnings"] = { rank=RANKS.Admin, exec=function(s,a)
	local p = findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	playerWarnings[p.UserId]={}; logCmd(s,"clearwarnings "..p.Name)
	fb(s,"✅ Cleared warnings for "..p.Name..".")
end}

CMD["logs"] = { rank=RANKS.Admin, exec=function(s,a)
	if #commandLogs==0 then return fb(s,"No logs yet.") end
	local msg="=== COMMAND LOGS (last 20) ===\n"
	for i=math.max(1,#commandLogs-19),#commandLogs do
		local l=commandLogs[i]; msg=msg.."["..l.time.."] "..l.player..": "..l.cmd.."\n"
	end
	fb(s,msg)
end}

CMD["chatlogs"] = { rank=RANKS.Admin, exec=function(s,a)
	if #chatLogs==0 then return fb(s,"No chat logs yet.") end
	local msg="=== CHAT LOGS (last 20) ===\n"
	for i=math.max(1,#chatLogs-19),#chatLogs do
		local l=chatLogs[i]; msg=msg.."["..l.time.."] "..l.player..": "..l.msg.."\n"
	end
	fb(s,msg)
end}

-- ── PLAYER CONTROL ───────────────────────────────────────────────
CMD["kill"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("Humanoid") then
			p.Character.Humanoid.Health=0 end
		logCmd(s,"kill "..p.Name)
	end; fb(s,"💀 Killed.")
end}

CMD["respawn"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		p:LoadCharacter(); logCmd(s,"respawn "..p.Name)
	end; fb(s,"✅ Respawned.")
end}

CMD["heal"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("Humanoid") then
			local h=p.Character.Humanoid; h.Health=h.MaxHealth end
		logCmd(s,"heal "..p.Name)
	end; fb(s,"💚 Healed.")
end}

CMD["damage"] = { rank=RANKS.Mod, exec=function(s,a)
	local p=findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	local amt=tonumber(a[2]) or 10
	if p.Character and p.Character:FindFirstChild("Humanoid") then
		p.Character.Humanoid:TakeDamage(amt) end
	logCmd(s,"damage "..p.Name.." "..amt); fb(s,"🗡️ Dealt "..amt.." damage.")
end}

CMD["god"] = { rank=RANKS.Admin, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		godPlayers[p.UserId]=true
		if p.Character and p.Character:FindFirstChild("Humanoid") then
			p.Character.Humanoid.MaxHealth=math.huge
			p.Character.Humanoid.Health=math.huge end
		logCmd(s,"god "..p.Name)
	end; fb(s,"⭐ God mode ON.")
end}

CMD["ungod"] = { rank=RANKS.Admin, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		godPlayers[p.UserId]=nil
		if p.Character and p.Character:FindFirstChild("Humanoid") then
			p.Character.Humanoid.MaxHealth=100
			p.Character.Humanoid.Health=100 end
		logCmd(s,"ungod "..p.Name)
	end; fb(s,"God mode OFF.")
end}

CMD["freeze"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		frozenPlayers[p.UserId]=true
		if p.Character then
			for _,part in ipairs(p.Character:GetDescendants()) do
				if part:IsA("BasePart") then part.Anchored=true end end end
		logCmd(s,"freeze "..p.Name)
	end; fb(s,"🧊 Froze.")
end}

CMD["unfreeze"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		frozenPlayers[p.UserId]=nil
		if p.Character then
			for _,part in ipairs(p.Character:GetDescendants()) do
				if part:IsA("BasePart") then part.Anchored=false end end end
		logCmd(s,"unfreeze "..p.Name)
	end; fb(s,"Unfroze.")
end}

CMD["speed"] = { rank=RANKS.Mod, exec=function(s,a)
	local spd=tonumber(a[2]) or 16
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("Humanoid") then
			p.Character.Humanoid.WalkSpeed=spd end
		logCmd(s,"speed "..p.Name.." "..spd)
	end; fb(s,"⚡ Speed set to "..spd..".")
end}

CMD["jump"] = { rank=RANKS.Mod, exec=function(s,a)
	local pwr=tonumber(a[2]) or 50
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("Humanoid") then
			p.Character.Humanoid.JumpPower=pwr end
		logCmd(s,"jump "..p.Name.." "..pwr)
	end; fb(s,"🦘 Jump set to "..pwr..".")
end}

CMD["sit"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("Humanoid") then
			p.Character.Humanoid.Sit=true end
		logCmd(s,"sit "..p.Name)
	end; fb(s,"Seated.")
end}

CMD["unsit"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("Humanoid") then
			p.Character.Humanoid.Sit=false end
		logCmd(s,"unsit "..p.Name)
	end; fb(s,"Unseated.")
end}

-- ── TELEPORT ─────────────────────────────────────────────────────
CMD["bring"] = { rank=RANKS.Mod, exec=function(s,a)
	if not s.Character then return fb(s,"No character.",true) end
	local pos=s.Character.HumanoidRootPart.CFrame
	for i,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
			p.Character.HumanoidRootPart.CFrame=pos*CFrame.new(i*3,0,0) end
		logCmd(s,"bring "..p.Name)
	end; fb(s,"📍 Brought.")
end}

CMD["goto"] = { rank=RANKS.Mod, exec=function(s,a)
	local p=findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	if not s.Character then return fb(s,"No character.",true) end
	if p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
		s.Character.HumanoidRootPart.CFrame=p.Character.HumanoidRootPart.CFrame*CFrame.new(3,0,0) end
	logCmd(s,"goto "..p.Name); fb(s,"🚀 Went to "..p.Name..".")
end}

CMD["teleport"] = { rank=RANKS.Admin, exec=function(s,a)
	local p1=findOne(a[1] or "",s); local p2=findOne(a[2] or "",s)
	if not p1 or not p2 then return fb(s,"Player(s) not found.",true) end
	if p1.Character and p2.Character
		and p1.Character:FindFirstChild("HumanoidRootPart")
		and p2.Character:FindFirstChild("HumanoidRootPart") then
		p1.Character.HumanoidRootPart.CFrame=p2.Character.HumanoidRootPart.CFrame*CFrame.new(3,0,0) end
	logCmd(s,"tp "..p1.Name.." -> "..p2.Name); fb(s,"Teleported.")
end}

CMD["tpall"] = { rank=RANKS.Admin, exec=function(s,a)
	if not s.Character then return fb(s,"No character.",true) end
	local pos=s.Character.HumanoidRootPart.CFrame
	for i,p in ipairs(Players:GetPlayers()) do
		if p~=s and p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
			p.Character.HumanoidRootPart.CFrame=pos*CFrame.new(i*3,0,0) end
	end
	logCmd(s,"tpall"); fb(s,"🌐 Teleported everyone to you.")
end}

CMD["tpto"] = { rank=RANKS.Admin, exec=function(s,a)
	local id=tonumber(a[1])
	if not id then return fb(s,"Invalid place ID.",true) end
	game:GetService("TeleportService"):Teleport(id,s)
	logCmd(s,"tpto "..id); fb(s,"Teleporting to "..id.."...")
end}

-- ── SERVER ───────────────────────────────────────────────────────
CMD["shutdown"] = { rank=RANKS.Owner, exec=function(s,a)
	logCmd(s,"shutdown")
	for _,p in ipairs(Players:GetPlayers()) do p:Kick("Server shut down by "..s.Name..".") end
end}

CMD["restart"] = { rank=RANKS.Owner, exec=function(s,a)
	logCmd(s,"restart")
	for _,p in ipairs(Players:GetPlayers()) do p:Kick("Server is restarting...") end
end}

CMD["rejoin"] = { rank=RANKS.Admin, exec=function(s,a)
	local TS=game:GetService("TeleportService")
	for _,p in ipairs(findPlayers(a[1] or "me",s)) do
		TS:Teleport(game.PlaceId,p); logCmd(s,"rejoin "..p.Name)
	end
end}

CMD["lockserver"] = { rank=RANKS.Admin, exec=function(s,a)
	serverLocked=true; logCmd(s,"lockserver"); fb(s,"🔒 Server locked.")
end}

CMD["unlockserver"] = { rank=RANKS.Admin, exec=function(s,a)
	serverLocked=false; logCmd(s,"unlockserver"); fb(s,"🔓 Server unlocked.")
end}

CMD["announce"] = { rank=RANKS.Mod, exec=function(s,a)
	local msg=table.concat(a," ")
	if msg=="" then return fb(s,"No message provided.",true) end
	-- Fire the styled MessageEvent to all players
	for _,p in ipairs(Players:GetPlayers()) do
		MessageEvent:FireClient(p, { username=s.Name, text=msg })
	end
	logCmd(s,"announce: "..msg)
	fb(s,"📢 Announced.")
end}

CMD["hint"] = { rank=RANKS.Mod, exec=function(s,a)
	local msg=table.concat(a," ")
	local h=Instance.new("Hint"); h.Text=msg
	h.Parent=game.Workspace; Debris:AddItem(h,5)
	logCmd(s,"hint: "..msg); fb(s,"Hint shown.")
end}

CMD["time"] = { rank=RANKS.Mod, exec=function(s,a)
	local v=tonumber(a[1])
	if not v then return fb(s,"Usage: time <0-24>",true) end
	Lighting.ClockTime=v; logCmd(s,"time "..v); fb(s,"🕐 Time set to "..v..".")
end}

CMD["day"] = { rank=RANKS.Mod, exec=function(s,a)
	Lighting.ClockTime=14; logCmd(s,"day"); fb(s,"☀️ Day.")
end}

CMD["night"] = { rank=RANKS.Mod, exec=function(s,a)
	Lighting.ClockTime=0; logCmd(s,"night"); fb(s,"🌙 Night.")
end}

CMD["gravity"] = { rank=RANKS.Admin, exec=function(s,a)
	local g=tonumber(a[1]) or 196.2
	game.Workspace.Gravity=g; logCmd(s,"gravity "..g); fb(s,"🌍 Gravity: "..g..".")
end}

-- ── ITEMS ────────────────────────────────────────────────────────
CMD["give"] = { rank=RANKS.Admin, exec=function(s,a)
	local toolName=a[2]
	if not toolName then return fb(s,"Usage: give <player> <tool>",true) end
	local tool=ReplicatedStorage:FindFirstChild(toolName)
	if not tool then return fb(s,"Tool '"..toolName.."' not in ReplicatedStorage.",true) end
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Backpack then tool:Clone().Parent=p.Backpack end
		logCmd(s,"give "..p.Name.." "..toolName)
	end; fb(s,"🎁 Gave "..toolName..".")
end}

CMD["giveall"] = { rank=RANKS.Admin, exec=function(s,a)
	local toolName=a[1]
	if not toolName then return fb(s,"Usage: giveall <tool>",true) end
	local tool=ReplicatedStorage:FindFirstChild(toolName)
	if not tool then return fb(s,"Tool not in ReplicatedStorage.",true) end
	for _,p in ipairs(Players:GetPlayers()) do
		if p.Backpack then tool:Clone().Parent=p.Backpack end
	end
	logCmd(s,"giveall "..toolName); fb(s,"🎁 Gave "..toolName.." to everyone.")
end}

CMD["removetools"] = { rank=RANKS.Admin, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Backpack then p.Backpack:ClearAllChildren() end
		if p.Character then
			for _,t in ipairs(p.Character:GetChildren()) do
				if t:IsA("Tool") then t:Destroy() end end end
		logCmd(s,"removetools "..p.Name)
	end; fb(s,"🗑️ Tools removed.")
end}

CMD["forcefield"] = { rank=RANKS.Admin, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character then Instance.new("ForceField").Parent=p.Character end
		logCmd(s,"forcefield "..p.Name)
	end; fb(s,"🛡️ ForceField on.")
end}

CMD["unforcefield"] = { rank=RANKS.Admin, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character then
			for _,f in ipairs(p.Character:GetChildren()) do
				if f:IsA("ForceField") then f:Destroy() end end end
		logCmd(s,"unforcefield "..p.Name)
	end; fb(s,"ForceField off.")
end}

-- ── FUN ──────────────────────────────────────────────────────────
CMD["fly"] = { rank=RANKS.Admin, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		RE_Feedback:FireClient(p,"FLY_ENABLE",false); logCmd(s,"fly "..p.Name)
	end; fb(s,"✈️ Fly on.")
end}

CMD["unfly"] = { rank=RANKS.Admin, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		RE_Feedback:FireClient(p,"FLY_DISABLE",false); logCmd(s,"unfly "..p.Name)
	end; fb(s,"Fly off.")
end}

CMD["invisible"] = { rank=RANKS.Admin, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character then
			for _,d in ipairs(p.Character:GetDescendants()) do
				if d:IsA("BasePart") or d:IsA("Decal") then d.Transparency=1 end end end
		logCmd(s,"invisible "..p.Name)
	end; fb(s,"👻 Invisible.")
end}

CMD["visible"] = { rank=RANKS.Admin, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character then
			for _,d in ipairs(p.Character:GetDescendants()) do
				if d:IsA("BasePart") then d.Transparency=0
				elseif d:IsA("Decal") then d.Transparency=0 end end end
		logCmd(s,"visible "..p.Name)
	end; fb(s,"👁️ Visible.")
end}

CMD["sparkles"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
			Instance.new("Sparkles").Parent=p.Character.HumanoidRootPart end
		logCmd(s,"sparkles "..p.Name)
	end; fb(s,"✨ Sparkles on.")
end}

CMD["unsparkles"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
			for _,v in ipairs(p.Character.HumanoidRootPart:GetChildren()) do
				if v:IsA("Sparkles") then v:Destroy() end end end
		logCmd(s,"unsparkles "..p.Name)
	end; fb(s,"Sparkles off.")
end}

CMD["fire"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
			Instance.new("Fire").Parent=p.Character.HumanoidRootPart end
		logCmd(s,"fire "..p.Name)
	end; fb(s,"🔥 Fire on.")
end}

CMD["unfire"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
			for _,v in ipairs(p.Character.HumanoidRootPart:GetChildren()) do
				if v:IsA("Fire") then v:Destroy() end end end
		logCmd(s,"unfire "..p.Name)
	end; fb(s,"Fire off.")
end}

CMD["explode"] = { rank=RANKS.Admin, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
			local exp=Instance.new("Explosion")
			exp.Position=p.Character.HumanoidRootPart.Position
			exp.Parent=game.Workspace end
		logCmd(s,"explode "..p.Name)
	end; fb(s,"💥 Boom!")
end}

CMD["dance"] = { rank=RANKS.Mod, exec=function(s,a)
	for _,p in ipairs(findPlayers(a[1] or "",s)) do
		if p.Character and p.Character:FindFirstChild("Humanoid") then
			local anim=Instance.new("Animation")
			anim.AnimationId="rbxassetid://507770239"
			p.Character.Humanoid:LoadAnimation(anim):Play() end
		logCmd(s,"dance "..p.Name)
	end; fb(s,"🕺 Dance!")
end}

-- ── ADMIN MANAGEMENT ─────────────────────────────────────────────
CMD["admin"] = { rank=RANKS.Owner, exec=function(s,a)
	local p=findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	playerRanks[p.UserId]=RANKS.Admin; logCmd(s,"admin "..p.Name)
	fb(p,"👑 You are now Admin!",false); fb(s,"✅ "..p.Name.." is Admin.")
end}

CMD["unadmin"] = { rank=RANKS.Owner, exec=function(s,a)
	local p=findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	playerRanks[p.UserId]=RANKS.Player; logCmd(s,"unadmin "..p.Name)
	fb(s,p.Name.." demoted.")
end}

CMD["mod"] = { rank=RANKS.Admin, exec=function(s,a)
	local p=findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	playerRanks[p.UserId]=RANKS.Mod; logCmd(s,"mod "..p.Name)
	fb(p,"🛡️ You are now Mod!",false); fb(s,"✅ "..p.Name.." is Mod.")
end}

CMD["unmod"] = { rank=RANKS.Admin, exec=function(s,a)
	local p=findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	playerRanks[p.UserId]=RANKS.Player; logCmd(s,"unmod "..p.Name)
	fb(s,p.Name.." demoted.")
end}

CMD["owner"] = { rank=RANKS.Owner, exec=function(s,a)
	if s.Name~=CONFIG.OWNER then return fb(s,"Only the true Owner can do this.",true) end
	local p=findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	playerRanks[p.UserId]=RANKS.Owner; logCmd(s,"owner "..p.Name)
	fb(p,"👑 You have Owner rank!",false); fb(s,"✅ Done.")
end}

CMD["unowner"] = { rank=RANKS.Owner, exec=function(s,a)
	local p=findOne(a[1] or "",s)
	if not p then return fb(s,"Player not found.",true) end
	playerRanks[p.UserId]=RANKS.Player; fb(s,"Done.")
end}

CMD["rank"] = { rank=RANKS.Owner, exec=function(s,a)
	local p=findOne(a[1] or "",s); local lvl=tonumber(a[2])
	if not p then return fb(s,"Player not found.",true) end
	if not lvl or lvl<0 or lvl>3 then return fb(s,"Rank must be 0-3.",true) end
	playerRanks[p.UserId]=lvl; logCmd(s,"rank "..p.Name.." "..lvl)
	fb(s,"✅ "..p.Name.." → "..RANK_NAMES[lvl]..".")
end}

CMD["perms"] = { rank=RANKS.Mod, exec=function(s,a)
	local p=findOne(a[1] or "me",s) or s
	local r=getRank(p.UserId)
	fb(s,p.Name.."'s rank: "..RANK_NAMES[r].." (Level "..r..")")
end}

-- ── EVENTS PANEL ─────────────────────────────────────────────────
CMD["events"] = { rank=RANKS.Mod, exec=function(s,a)
	RE_Feedback:FireClient(s,"OPEN_EVENTS",false); logCmd(s,"events")
end}

-- ── EVENT (typed command: !event global Taco Rain) ───────────────
CMD["event"] = { rank=RANKS.Admin, exec=function(s,a)
	if #a < 2 then
		return fb(s,"Usage: event <global|server> <event name>\nEx: !event global Taco Rain",true)
	end

	local scope = nil
	local nameParts = {}

	if a[1]:lower()=="global" or a[1]:lower()=="server" then
		scope = a[1]:lower()=="global" and "Global" or "Server"
		for i=2,#a do table.insert(nameParts,a[i]) end
	elseif a[#a]:lower()=="global" or a[#a]:lower()=="server" then
		scope = a[#a]:lower()=="global" and "Global" or "Server"
		for i=1,#a-1 do table.insert(nameParts,a[i]) end
	else
		return fb(s,"Specify 'global' or 'server'.\nEx: !event global Taco Rain",true)
	end

	local evtName = table.concat(nameParts," ")
	local evtData
	for _,e in ipairs(EVENTS) do
		if e.name:lower()==evtName:lower() then evtData=e; break end
	end
	if not evtData then
		for _,e in ipairs(EVENTS) do
			if e.name:lower():find(evtName:lower(),1,true) then evtData=e; break end
		end
	end
	if not evtData then
		local list="Available events:\n"
		for _,e in ipairs(EVENTS) do list=list.."  • "..e.name.."\n" end
		return fb(s,"Event '"..evtName.."' not found.\n"..list,true)
	end

	local model=ReplicatedStorage:FindFirstChild(evtData.model)
	if not model then
		return fb(s,"Model '"..evtData.model.."' not in ReplicatedStorage!",true)
	end
	local clone=model:Clone(); clone.Parent=game.Workspace
	Debris:AddItem(clone,evtData.duration)
	logCmd(s,"event: "..evtData.name.." ["..scope.."]")
	if scope=="Global" then
		for _,p in ipairs(Players:GetPlayers()) do
			RE_Feedback:FireClient(p,"🎉 EVENT: "..evtData.name.."!",false)
		end
	else
		fb(s,"🎉 Event '"..evtData.name.."' started (server only)!",false)
	end
end}

-- ── SMART HELP (OWNER ONLY) ──────────────────────────────────────
CMD["help"] = { rank=RANKS.Owner, exec=function(s,a)
	local query = table.concat(a," "):lower():gsub("^%s+",""):gsub("%s+$","")

	local DETAILS = {
		kick="kick <player> <reason>\nKicks a player from the server.\nRank: Mod+",
		ban="ban <player> <reason>\nPermanently bans a player.\nRank: Admin+",
		tempban="tempban <player> <seconds> <reason>\nBans for set seconds.\nEx: !tempban Player1 3600 reason\nRank: Admin+",
		unban="unban <player>\nRemoves player from ban list.\nRank: Admin+",
		mute="mute <player>\nPrevents player from chatting.\nRank: Mod+",
		unmute="unmute <player>\nRestores player chat.\nRank: Mod+",
		warn="warn <player> <reason>\nIssues a warning. Auto-kicks at "..CONFIG.MAX_WARNINGS..".\nRank: Mod+",
		warnings="warnings <player>\nLists all warnings for a player.\nRank: Mod+",
		clearwarnings="clearwarnings <player>\nClears all warnings.\nRank: Admin+",
		logs="logs\nShows last 20 admin commands.\nRank: Admin+",
		chatlogs="chatlogs\nShows last 20 chat messages.\nRank: Admin+",
		kill="kill <player>\nSets player health to 0.\nRank: Mod+",
		respawn="respawn <player>\nForce-respawns a player.\nRank: Mod+",
		heal="heal <player>\nFully restores player health.\nRank: Mod+",
		damage="damage <player> <amount>\nDeals damage to player.\nRank: Mod+",
		god="god <player>\nMakes player invincible.\nRank: Admin+",
		ungod="ungod <player>\nRemoves god mode.\nRank: Admin+",
		freeze="freeze <player>\nAnchors all player body parts.\nRank: Mod+",
		unfreeze="unfreeze <player>\nUnanchors player body parts.\nRank: Mod+",
		speed="speed <player> <number>\nSets WalkSpeed. Default 16.\nRank: Mod+",
		jump="jump <player> <number>\nSets JumpPower. Default 50.\nRank: Mod+",
		sit="sit <player>\nForces player to sit.\nRank: Mod+",
		unsit="unsit <player>\nUnsits a player.\nRank: Mod+",
		bring="bring <player>\nTeleports player(s) to you.\nRank: Mod+",
		goto="goto <player>\nTeleports you to player.\nRank: Mod+",
		teleport="teleport <p1> <p2>\nTeleports p1 to p2.\nRank: Admin+",
		tpall="tpall\nTeleports everyone to you.\nRank: Admin+",
		tpto="tpto <placeId>\nTeleports you to another place.\nRank: Admin+",
		shutdown="shutdown\nKicks all players, closes server.\nRank: Owner only",
		restart="restart\nKicks everyone with restart msg.\nRank: Owner only",
		rejoin="rejoin <player>\nForce-rejoins player into server.\nRank: Admin+",
		lockserver="lockserver\nBlocks players below Mod from joining.\nRank: Admin+",
		unlockserver="unlockserver\nOpens server to all players.\nRank: Admin+",
		announce="announce <message>\nSends styled banner to all players.\nRank: Mod+",
		hint="hint <message>\nShows a Roblox hint bar.\nRank: Mod+",
		time="time <0-24>\nSets Lighting clock time.\nRank: Mod+",
		day="day\nSets time to 14 (daytime).\nRank: Mod+",
		night="night\nSets time to 0 (midnight).\nRank: Mod+",
		gravity="gravity <number>\nSets workspace gravity. Default 196.2\nRank: Admin+",
		give="give <player> <tool>\nGives tool from ReplicatedStorage.\nRank: Admin+",
		giveall="giveall <tool>\nGives tool to every player.\nRank: Admin+",
		removetools="removetools <player>\nClears player backpack.\nRank: Admin+",
		forcefield="forcefield <player>\nAdds ForceField to player.\nRank: Admin+",
		unforcefield="unforcefield <player>\nRemoves ForceField.\nRank: Admin+",
		fly="fly <player>\nEnables fly mode.\nRank: Admin+",
		unfly="unfly <player>\nDisables fly mode.\nRank: Admin+",
		invisible="invisible <player>\nMakes player transparent.\nRank: Admin+",
		visible="visible <player>\nRestores player visibility.\nRank: Admin+",
		sparkles="sparkles <player>\nAdds sparkle effect.\nRank: Mod+",
		unsparkles="unsparkles <player>\nRemoves sparkles.\nRank: Mod+",
		fire="fire <player>\nAdds fire effect.\nRank: Mod+",
		unfire="unfire <player>\nRemoves fire effect.\nRank: Mod+",
		explode="explode <player>\nCreates explosion at player.\nRank: Admin+",
		dance="dance <player>\nPlays dance animation.\nRank: Mod+",
		admin="admin <player>\nPromotes player to Admin.\nRank: Owner only",
		unadmin="unadmin <player>\nDemotes Admin to Player.\nRank: Owner only",
		mod="mod <player>\nPromotes player to Mod.\nRank: Admin+",
		unmod="unmod <player>\nDemotes Mod to Player.\nRank: Admin+",
		owner="owner <player>\nGrants Owner rank.\nRank: Owner only",
		unowner="unowner <player>\nRemoves Owner rank.\nRank: Owner only",
		rank="rank <player> <0-3>\n0=Player 1=Mod 2=Admin 3=Owner\nRank: Owner only",
		perms="perms <player>\nShows player's current rank.\nRank: Mod+",
		events="events\nOpens the events panel.\nRank: Mod+",
		event="event <global|server> <name>\nStarts a named event directly.\nEx: !event global Taco Rain\nRank: Admin+",
		help="help [command]\nShows help or details for a command.\nEx: !help kick\nRank: Owner only",
	}

	if query ~= "" then
		local detail = DETAILS[query]
		if detail then
			return fb(s,"=== !"..query:upper().." ===\n"..detail)
		end
		-- Fuzzy match
		local suggestions = {}
		for k,_ in pairs(DETAILS) do
			if k:find(query,1,true) then table.insert(suggestions,k) end
		end
		if #suggestions > 0 then
			table.sort(suggestions)
			return fb(s,"No exact match for '"..query.."'.\nDid you mean: "..table.concat(suggestions,", ").."?",true)
		else
			return fb(s,"No command found matching '"..query.."'.\nType !help for full list.",true)
		end
	end

	fb(s,[[
╔══ ADMIN PANEL HELP ══╗
  Owner: unknowPerson_237
  Prefix: ! or :
  Targets: me / all / others / name
  Tip: !help <command> for details
╚═══════════════════════╝
 
[MOD]     kick ban tempban unban
          mute unmute warn warnings
          clearwarnings logs chatlogs
 
[PLAYER]  kill respawn heal damage
          god ungod freeze unfreeze
          speed jump sit unsit
 
[TELEPORT] bring goto teleport tpall tpto
 
[SERVER]  shutdown restart rejoin
          lockserver unlockserver
          announce hint time day night gravity
 
[ITEMS]   give giveall removetools
          forcefield unforcefield
 
[FUN]     fly unfly invisible visible
          sparkles unsparkles fire unfire
          explode dance
 
[ADMIN]   admin unadmin mod unmod
          owner unowner rank perms
 
[EVENTS]  events
          event <global|server> <name>
 
!help <command> for detailed usage.]])
end}

-- ================================================================
--  COMMAND EXECUTOR
-- ================================================================
local function runCommand(sender, raw)
	if type(raw)~="string" or #raw>300 then return end
	raw=raw:gsub("^%s+",""):gsub("%s+$","")
	if raw=="" then return end
	if not checkCooldown(sender) then
		return fb(sender,"⏱️ Please wait before running another command.",true)
	end
	local parts=raw:split(" ")
	local name=parts[1]:lower()
	table.remove(parts,1)
	local cmd=CMD[name]
	if not cmd then return fb(sender,"❌ Unknown: "..name..". Try !help",true) end
	if not hasPerm(sender,cmd.rank) then
		return fb(sender,"🚫 No permission. Need: "..RANK_NAMES[cmd.rank],true)
	end
	local ok,err=pcall(cmd.exec,sender,parts)
	if not ok then
		fb(sender,"⚠️ Error: "..tostring(err),true)
		warn("[Admin] '"..name.."': "..tostring(err))
	end
end

-- ================================================================
--  REMOTE HANDLERS
-- ================================================================
RE_Execute.OnServerEvent:Connect(function(player, cmd)
	runCommand(player, cmd)
end)

RF_GetRank.OnServerInvoke = function(player)
	return getRank(player.UserId)
end

RF_GetEvents.OnServerInvoke = function(player)
	if not hasPerm(player, RANKS.Mod) then return {} end
	return EVENTS
end

RE_Event.OnServerEvent:Connect(function(player, evtName, scope)
	if not hasPerm(player, RANKS.Admin) then
		return fb(player,"Need Admin rank to start events.",true)
	end
	if type(evtName)~="string" or type(scope)~="string" then return end
	local evtData
	for _,e in ipairs(EVENTS) do
		if e.name==evtName then evtData=e; break end
	end
	if not evtData then return fb(player,"Event not found.",true) end
	local model=ReplicatedStorage:FindFirstChild(evtData.model)
	if not model then
		return fb(player,"Model '"..evtData.model.."' not in ReplicatedStorage!",true)
	end
	local clone=model:Clone(); clone.Parent=game.Workspace
	Debris:AddItem(clone,evtData.duration)
	logCmd(player,"event: "..evtName.." ["..scope.."]")
	if scope=="Global" then
		for _,p in ipairs(Players:GetPlayers()) do
			RE_Feedback:FireClient(p,"🎉 EVENT: "..evtName.."!",false)
		end
	else
		fb(player,"🎉 Event '"..evtName.."' started (server only)!",false)
	end
end)

-- ================================================================
--  PLAYER JOIN / LEAVE
-- ================================================================
Players.PlayerAdded:Connect(function(player)
	if player.Name==CONFIG.OWNER then
		playerRanks[player.UserId]=RANKS.Owner
	end
	task.wait(0.5)

	local ban=bannedPlayers[player.UserId]
	if ban then
		if ban.permanent then
			player:Kick("Permanently banned: "..ban.reason); return
		elseif ban.expires and os.time()<ban.expires then
			player:Kick("Temp banned for "..(ban.expires-os.time()).."s more."); return
		else
			bannedPlayers[player.UserId]=nil
		end
	end

	if serverLocked and getRank(player.UserId)<RANKS.Mod then
		player:Kick("Server is locked."); return
	end

	player.Chatted:Connect(function(msg)
		table.insert(chatLogs,{player=player.Name,msg=msg,time=os.date("%H:%M:%S")})
		if #chatLogs>500 then table.remove(chatLogs,1) end
		if mutedPlayers[player.UserId] then
			RE_Feedback:FireClient(player,"🔇 You are muted.",true)
		end
		local prefix=msg:sub(1,1)
		if prefix==CONFIG.PREFIX or prefix==CONFIG.ALT_PREFIX then
			runCommand(player, msg:sub(2))
		end
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	cooldowns[player.UserId]=nil
end)

print("[AdminPanel] ✅ Loaded. Owner: "..CONFIG.OWNER)