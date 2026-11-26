--!strict
local Constants = {}
Constants.Version = "1.0.0"
Constants.Events = {
	PlayerJoined = "PlayerJoined", PlayerLeft = "PlayerLeft", Detection = "Detection", ModerationAction = "ModerationAction",
	CommandExecuted = "CommandExecuted", RankChanged = "RankChanged", SecurityAlert = "SecurityAlert", ServerEvent = "ServerEvent", ConfigChanged = "ConfigChanged",
}
Constants.Permissions = {
	PlayerKick = "Player.Kick", PlayerBan = "Player.Ban", PlayerTeleport = "Player.Teleport", PlayerManage = "Player.Manage",
	ModerationWarn = "Moderation.Warn", ModerationMute = "Moderation.Mute", ModerationViewHistory = "Moderation.ViewHistory",
	AntiCheatViewDetections = "AntiCheat.ViewDetections", AntiCheatManage = "AntiCheat.Manage", AdminManageRanks = "Admin.ManageRanks",
	AdminManagePermissions = "Admin.ManagePermissions", AdminPanel = "Admin.Panel", ServerManage = "Server.Manage", ServerAnnounce = "Server.Announce",
	ServerShutdown = "Server.Shutdown", LogsView = "Logs.View", LogsManage = "Logs.Manage", PlayerWildcard = "Player.*", All = "*",
}
Constants.Severity = { Information = 0, Low = 1, Medium = 2, High = 3, Critical = 4 }
Constants.Channels = { Toast = "Toast", Detection = "Detection", Activity = "Activity", PermissionsChanged = "PermissionsChanged", Announcement = "Announcement", Spectate = "Spectate", Freeze = "Freeze", Mute = "Mute" }
Constants.RemoteNames = { Command = "Command", Request = "Request", Push = "Push", ClientReport = "ClientReport", Autocomplete = "Autocomplete" }
Constants.DefaultRoles = {
	Player = { Name = "Player", Priority = 0, Permissions = {}, Color = "#9CA3AF" },
	TrialModerator = { Name = "TrialModerator", Priority = 40, Inherits = { "Player" }, Permissions = { "Moderation.Warn", "Moderation.Mute", "Moderation.ViewHistory" }, Color = "#60A5FA" },
	Moderator = { Name = "Moderator", Priority = 50, Inherits = { "TrialModerator" }, Permissions = { "Player.Kick", "Player.Teleport", "AntiCheat.ViewDetections", "Admin.Panel" }, Color = "#34D399" },
	Developer = { Name = "Developer", Priority = 60, Inherits = { "Player" }, Permissions = { "Admin.Panel", "Logs.View", "AntiCheat.ViewDetections", "Server.Announce" }, Color = "#A78BFA" },
	Admin = { Name = "Admin", Priority = 70, Inherits = { "Moderator" }, Permissions = { "Player.Ban", "Player.Manage", "AntiCheat.Manage", "Server.Manage", "Server.Announce", "Logs.View" }, Color = "#FBBF24" },
	HeadAdmin = { Name = "HeadAdmin", Priority = 80, Inherits = { "Admin" }, Permissions = { "Admin.ManageRanks", "Admin.ManagePermissions", "Logs.Manage" }, Color = "#FB923C" },
	CoOwner = { Name = "CoOwner", Priority = 90, Inherits = { "HeadAdmin" }, Permissions = { "Server.Shutdown" }, Color = "#F87171" },
	Owner = { Name = "Owner", Priority = 100, Inherits = { "CoOwner" }, Permissions = { "*" }, Color = "#FDE047" },
}
return Constants
