return {
	Name = "gold",
	Aliases = {"golden"},
	Description = "Turns the target player(s) into solid gold.",
	Group = "Admin",
	Args = {
		{
			Type = "players",
			Name = "Targets",
			Description = "The player(s) to turn into gold",
		},
		{
			Type = "boolean",
			Name = "Toggle",
			Description = "true to activate gold mode, false to reset",
			Default = true,
		},
	},
}