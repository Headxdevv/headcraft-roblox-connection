return {
	Name = "color",
	Aliases = {"paint", "dye", "색상"},
	Description = "Changes the body color of target player(s).",
	Group = "Admin",
	Args = {
		{
			Type = "players",
			Name = "Targets",
			Description = "The player(s) to change color for",
		},
		{
			Type = "string",
			Name = "Color",
			Description = "Color name (red, blue, green, yellow, pink, purple, black, white, orange, cyan, magenta) or 'reset'",
			Default = "red",
		},
	},
}