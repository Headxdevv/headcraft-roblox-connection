return {
	Name = "fly",
	Aliases = {"flight", "soar"},
	Description = "Enables or disables flying for target player(s).",
	Group = "Admin",
	Args = {
		{
			Type = "players",
			Name = "Targets",
			Description = "The player(s) to enable/disable fly for",
		},
		{
			Type = "boolean",
			Name = "Toggle",
			Description = "true to enable fly, false to disable",
			Default = true,
		},
		{
			Type = "number",
			Name = "Speed",
			Description = "Fly speed (default: 50)",
			Default = 50,
		},
	},
}