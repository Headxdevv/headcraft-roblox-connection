return {
	Name = "unjail",
	Aliases = {"free", "release"},
	Description = "Releases a player or set of players from jail.",
	Group = "DefaultAdmin",
	Args = {
		{
			Type = "players",
			Name = "victims",
			Description = "The players to unjail.",
		},
	},
}