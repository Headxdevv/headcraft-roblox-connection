--!strict
-- Serverseitige Konfiguration. Diese Tabelle wird nie an Clients repliziert.
return {
	-- Projekt-ID aus /setuproblox bzw. dem Headcraft-Dashboard (Format prj_ + 12 Hex-Zeichen).
	-- Die Projekt-ID ist kein Geheimnis und allein kein Zugangsnachweis.
	ProjectId = "YOUR_PROJECT_ID",
	Credentials = {
		-- API-Key (hcr_…) gehört in den Roblox Secrets Store (Creator Hub → Experience → Secrets),
		-- NIE in ein Skript. Hier steht nur der Name des Secrets.
		SecretName = "headcraft_api_key",
		-- Nur für Tests in Studio, wird außerhalb von Studio ignoriert. Vor dem Veröffentlichen leeren.
		FallbackApiKey = nil,
		-- Signing Secret (hcs_…) – nur nötig, wenn im Dashboard "Signatur erzwingen" aktiv ist.
		-- Bleibt serverseitig (diese Datei wird nie repliziert). Leer lassen, wenn nicht benötigt.
		SigningSecret = nil,
	},
	Backend = {
		Enabled = true,
		-- Alternative: "https://headcraft.cloud/headcraft-bot/api/roblox/v1"
		BaseURL = "https://api.headcraft.cloud/roblox/v1",
		-- Pfad, unter dem hc-api die Routen intern sieht (Teil der X-Signature-Berechnung).
		SignaturePathPrefix = "/api/roblox/v1",
		TimeoutSeconds = 10,
		MaxRetries = 3,
		SyncIntervalSeconds = 15, -- Queues (Moderation, Detections, Events, Sessions) senden
		HeartbeatSeconds = 30,
		CommandPollSeconds = 10, -- Remote-Commands aus dem Dashboard abholen
		ConfigRefreshSeconds = 300,
		DetectionBatchSize = 25, -- maximale Einträge je Queue und Durchlauf
		MaxQueue = 500,
		-- Welche der 11 Event-Typen zusätzlich an POST /events gehen. Join/Leave, Moderation und
		-- Detections meldet das Framework bereits über eigene Routen – dort nur bei Bedarf aktivieren.
		Events = {
			ServerStarted = true, ServerShutdown = true, ConfigurationUpdated = true, ProjectConnected = true,
			PlayerJoined = false, PlayerLeft = false, PlayerBanned = false, PlayerWarned = false,
			PlayerKicked = false, PlayerDetected = false, AntiCheatTriggered = false,
		},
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
			-- Strict = true erst aktivieren, wenn das Spiel jede Tool-Vergabe über
			-- DetectionManager:AllowTool(player, toolName) meldet – sonst Fehlalarme bei StarterPack-Tools.
			Tool = { Enabled = true, Strict = false },
			Character = { Enabled = true },
			Pattern = { Enabled = true },
			-- StrictMovers = true nur, wenn das Spiel eigene BodyMover/Constraints im Character mit
			-- InstanceDetection:Authorize markiert. Der Netzwerk-Ownership-Scan ist immer aktiv.
			Instance = { Enabled = true, StrictMovers = false },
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
