return {
	Name = "neon",
	Aliases = {"glow"},
	Description = "Turns the target player(s) into glowing neon.",
	Group = "Admin",
	Args = {
		{
			Type = "players",
			Name = "Targets",
			Description = "The player(s) to turn into neon",
		},
		{
			Type = "string",
			Name = "Color",
			Description = "Color (cyan, red, green, blue, yellow, pink, white) or 'off'/'false' to reset",
			Default = "cyan",
		},
	},
}