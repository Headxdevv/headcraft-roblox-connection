return {
	Name = "char",
	Aliases = {"character", "become"},
	Description = "Changes a player's avatar appearance to another user's avatar.",
	Group = "DefaultAdmin",
	Args = {
		{
			Type = "players",
			Name = "victims",
			Description = "The players to change appearance.",
		},
		{
			Type = "string",
			Name = "targetUser",
			Description = "The username or UserId of the target character.",
		},
	},
}