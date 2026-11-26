--!strict
-- Rangquellen der Serverkonfiguration.
-- Priorität bei der Auflösung: Backend-Sync > DataStore (Headcraft_Ranks) > diese Datei.
-- Der Platzbesitzer (game.CreatorId bzw. Gruppenbesitzer) ist unabhängig davon immer Owner.
--
-- Beispiele:
--   UserIds = { [1234567] = "Admin" },
--   Groups = { { GroupId = 123456, MinRank = 250, Rank = "HeadAdmin" } },
--   Roles = {
--       { Name = "Builder", Priority = 55, Inherits = { "Player" }, Permissions = { "Admin.Panel" }, Color = "#38BDF8" },
--   },

type GroupRankRule = {
	GroupId: number,
	MinRank: number,
	Rank: string,
}

type RoleDefinition = {
	Name: string,
	Priority: number,
	Inherits: { string }?,
	Permissions: { string },
	Color: string,
}

local Ranks = {
	-- Feste UserId-Zuweisungen. Schlüssel dürfen Zahl oder String sein.
	UserIds = {} :: { [any]: string },

	-- Gruppen-Ränge: erreicht ein Spieler mindestens MinRank, erhält er Rank.
	Groups = {} :: { GroupRankRule },

	-- Zusätzliche benutzerdefinierte Rollen (werden beim Start geladen und persistiert).
	Roles = {} :: { [string]: RoleDefinition },
}

return Ranks
