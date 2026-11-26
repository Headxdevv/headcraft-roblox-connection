return {
	Name = "unban",
	Aliases = { "pardon" },
	Description = "Unbans a previously banned player using their Username or UserId.",
	Group = "Admin",
	Args = {
		{
			Type = "string",
			Name = "target",
			Description = "Username or UserId of the player to unban"
		},
		{
			Type = "string",
			Name = "reason",
			Description = "Reason for unbanning",
			Default = "Unbanned by admin."
		}
	}
}