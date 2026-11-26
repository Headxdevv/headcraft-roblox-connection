--!strict
-- Serverseitige Konfiguration. Diese Tabelle wird nie an Clients repliziert.
return {
	ProjectId = "YOUR_PROJECT_ID",
	Credentials = {
		SecretName = "headcraft_api_key",
		FallbackApiKey = nil,
	},
	Backend = {
		Enabled = true,
		BaseURL = "https://api.headcraft.cloud/roblox",
		Version = "v1",
		TimeoutSeconds = 10,
		MaxRetries = 3,
		SyncIntervalSeconds = 60,
		HeartbeatSeconds = 120,
		DetectionBatchSize = 25,
		MaxQueue = 500,
	},
	AntiCheat = {
		Enabled = true,
		DetectionMode = "Monitor",
		AutomaticActions = false,
		RiskDecayPerMinute = 2,
		Thresholds = {
			Log = 0,
			NotifyAdmin = 10,
			Warn = 20,
			Kick = 40,
			TempBan = 70,
			Ban = 100,
		},
		Actions = {
			Log = { Enabled = true },
			NotifyAdmin = { Enabled = true, CooldownSeconds = 15 },
			Warn = { Enabled = true, CooldownSeconds = 60 },
			Kick = { Enabled = true, CooldownSeconds = 120 },
			TempBan = { Enabled = true, CooldownSeconds = 300, DurationSeconds = 86400 },
			Ban = { Enabled = true, CooldownSeconds = 600 },
		},
		Modules = {
			Speed = { Enabled = true },
			Fly = { Enabled = true },
			Noclip = { Enabled = true },
			Teleport = { Enabled = true },
			Jump = { Enabled = true },
			Humanoid = { Enabled = true },
			Physics = { Enabled = true },
			Remote = { Enabled = true },
			Tool = { Enabled = true },
			Character = { Enabled = true },
			Pattern = { Enabled = true },
			Instance = { Enabled = true },
		},
	},
	Admin = {
		Enabled = true,
		Prefix = ";",
	},
	Interface = {
		Enabled = true,
		Theme = "Dark",
	},
	Logging = {
		Level = "Info",
		MaxEntries = 1000,
	},
}
