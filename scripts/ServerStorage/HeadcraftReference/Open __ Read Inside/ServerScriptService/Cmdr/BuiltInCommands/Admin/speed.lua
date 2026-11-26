return {
	Name = "speed";
	Aliases = { "slay" };
	Description = "change player's speed";
	Group = "DefaultAdmin";
	Args = {
		{
			Type = "players";
			Name = "victims";
			Description = "The players to change speed.";
		};
		{
			Type = "number";
			Name = "speed";
			Description = "The speed to set";
		};
	};
}
