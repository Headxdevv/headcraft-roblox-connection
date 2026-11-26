return {
	Name = "transparency",
	Aliases = {"invis", "invisible"}, -- "trans"를 제거하여 자동완성 중복 방지!
	Description = "Sets the transparency of the target player(s) character.",
	Group = "Admin",
	Args = {
		{
			Type = "players",
			Name = "Targets",
			Description = "The player(s) to change transparency for",
		},
		{
			Type = "number",
			Name = "Value",
			Description = "Transparency value from 0 (solid) to 1 (invisible)",
			Default = 1,
		},
	},
}