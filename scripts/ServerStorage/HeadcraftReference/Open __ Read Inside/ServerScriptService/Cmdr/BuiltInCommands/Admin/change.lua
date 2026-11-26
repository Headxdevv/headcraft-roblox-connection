return {
	Name = "change",
	Aliases = { "setstat", "setleaderstat" },
	Description = "Changes a player's leaderstat value.",
	Group = "Admin",
	Args = {
		{
			Type = "players",
			Name = "players",
			Description = "The player(s) to change stats for"
		},
		{
			Type = "string",
			Name = "stat",
			Description = "The name of the leaderstat (e.g. Gold, Coins, Kills)"
		},
		{
			Type = "number",
			Name = "value",
			Description = "The new value to set"
		}
	}
}