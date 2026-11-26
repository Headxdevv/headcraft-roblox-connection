return {
	Name = "ban",
	Aliases = { "banplayer" },
	Description = "Bans player(s) permanently, temporarily, or server-only.",
	Group = "Admin",
	Args = {
		{
			Type = "players",
			Name = "players",
			Description = "The player(s) to ban"
		},
		{
			Type = "string",
			Name = "typeOrDuration",
			Description = "Type/Duration: 'perm', 'server' (or 'sv'), '30m', '2h', '1d'",
			Default = "perm"
		},
		{
			Type = "string",
			Name = "reason",
			Description = "Reason for the ban",
			Default = "Banned by administrator."
		}
	}
}