return {
	Name = "music",
	Aliases = {"playmusic", "sound", "play"},
	Description = "Plays a music/sound asset in the game by ID.",
	Group = "DefaultAdmin",
	Args = {
		{
			Type = "integer",
			Name = "assetId",
			Description = "The Roblox Sound Asset ID (0 to stop).",
		},
		{
			Type = "number",
			Name = "volume",
			Description = "Sound volume (0 to 10).",
			Default = 1,
		},
		{
			Type = "number",
			Name = "pitch",
			Description = "Sound playback speed / pitch.",
			Default = 1,
		},
	},
}