return {
	Name = "announce",
	Aliases = {"globalnotice", "m", "notice"},
	Description = "Displays a bold GUI announcement on all players' screens.",
	Group = "DefaultAdmin",
	Args = {
		{
			Type = "string",
			Name = "message",
			Description = "The announcement message to display.",
		},
	},
}