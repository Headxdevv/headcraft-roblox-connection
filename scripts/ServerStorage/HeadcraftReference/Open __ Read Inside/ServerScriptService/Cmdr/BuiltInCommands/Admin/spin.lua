return {
	Name = "spin",
	Aliases = {"rotate", "turn"},
	Description = "Rotates a player or makes them spin continuously (speed in degrees/sec, 0 to stop).",
	Group = "DefaultAdmin",
	Args = {
		{
			Type = "players",
			Name = "victims",
			Description = "The players to spin.",
		},
		{
			Type = "number",
			Name = "degreesOrSpeed",
			Description = "Spin speed (deg/sec). Enter 0 to stop spinning.",
			Default = 180,
		},
	},
}