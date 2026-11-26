return {
	Name = "health",
	Aliases = {"hp", "sethealth", "sethp"},
	Description = "Sets the health of the target player(s).",
	Group = "DefaultAdmin",
	Args = {
		{
			Type = "players",
			Name = "targets",
			Description = "The player(s) to set health for.",
		},
		{
			Type = "number",
			Name = "amount",
			Description = "The amount of health to set (e.g. 100, 50, 0).",
			Default = 100,
		},
	},
}