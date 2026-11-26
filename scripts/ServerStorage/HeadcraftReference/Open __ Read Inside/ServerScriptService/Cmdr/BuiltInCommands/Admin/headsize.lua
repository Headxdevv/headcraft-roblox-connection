return {
	Name = "headsize",
	Aliases = {"hs", "smallhead", "bighead"},
	Description = "Changes the head size of the target player(s) (Range: 0.2 ~ 5).",
	Group = "Admin",
	Args = {
		{
			Type = "players",
			Name = "Targets",
			Description = "The player(s) whose head size you want to change",
		},
		{
			Type = "number",
			Name = "Scale",
			Description = "Head size scale (0.2 = Small, 1 = Reset, 5 = Max)",
			Default = 1,
		},
	},
}