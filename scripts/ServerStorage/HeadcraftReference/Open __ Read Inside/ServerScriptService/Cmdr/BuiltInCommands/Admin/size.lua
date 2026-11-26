return {
	Name = "size",
	Aliases = {"scale", "resize"},
	Description = "Changes the body size/scale of the target player(s).",
	Group = "Admin",
	Args = {
		{
			Type = "players",
			Name = "Targets",
			Description = "The player(s) whose size you want to change",
		},
		{
			Type = "number",
			Name = "Scale",
			Description = "Size scale (0.2 = Small, 1 = Normal, 5 = Max)",
			Default = 1,
		},
	},
}