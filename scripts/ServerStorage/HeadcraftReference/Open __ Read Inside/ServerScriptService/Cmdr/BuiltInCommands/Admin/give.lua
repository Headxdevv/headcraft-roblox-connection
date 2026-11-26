return {
	Name = "give",
	Aliases = {"item", "tool"},
	Description = "Gives a Tool from ServerStorage or ReplicatedStorage to player(s).",
	Group = "DefaultAdmin",
	Args = {
		{
			Type = "players",
			Name = "targets",
			Description = "The player(s) to give the tool to.",
		},
		{
			Type = "string",
			Name = "toolName",
			Description = "The exact or partial name of the Tool.",
		},
	},
}