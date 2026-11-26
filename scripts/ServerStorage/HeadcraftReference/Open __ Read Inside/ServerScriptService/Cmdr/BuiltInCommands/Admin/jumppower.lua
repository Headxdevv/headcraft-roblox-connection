return {
	Name = "jumppower",
	Aliases = {"setjumppower", "jumpheight", "jp"},
	Description = "Sets the jump power or height for a player or set of players.",
	Group = "DefaultAdmin",
	Args = {
		{
			Type = "players",
			Name = "victims",
			Description = "The players to modify.",
		},
		{
			Type = "number",
			Name = "power",
			Description = "The jump power to set (Default is 50).",
		},
	},
}