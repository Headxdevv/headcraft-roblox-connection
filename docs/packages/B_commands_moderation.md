# Paket B — Commands & Moderation

Status: Die Moderationsdienste (B2), die Command-Engine anderer Dateien und die
sechs Command-Definitionsmodule (B3) sind umgesetzt. Dieses Dokument beschreibt
die öffentlichen APIs und die vom B3-Teilauftrag gelieferten Dateien.

## Dateiliste

Geliefert vom B3-Teilauftrag (Pfad relativ zur Projektwurzel):

| Datei | Inhalt |
|---|---|
| `src/ServerScriptService/Headcraft/Commands/Definitions/Player.luau` | Kick, Ban, Warn, Mute, Freeze, Teleport, Spectate |
| `src/ServerScriptService/Headcraft/Commands/Definitions/Server.luau` | Ankündigung, Serverinfo, Spielerliste, Shutdown, Log-Leerung |
| `src/ServerScriptService/Headcraft/Commands/Definitions/AntiCheat.luau` | Modus, Detections, Whitelist/Blacklist, Risikowert |
| `src/ServerScriptService/Headcraft/Commands/Definitions/Moderation.luau` | History, Verwarnungen, Profil, Moderationskategorien |
| `src/ServerScriptService/Headcraft/Commands/Definitions/Permissions.luau` | Rang, Rechte, Grant und Revoke |
| `src/ServerScriptService/Headcraft/Commands/Definitions/Utility.luau` | Hilfe und Command-Liste |

Weitere Dateien des Pakets (andere Teilaufträge, hier nicht verändert):

- `src/ServerScriptService/Headcraft/Commands/CommandRegistry.luau`
- `src/ServerScriptService/Headcraft/Commands/CommandParser.luau`
- `src/ServerScriptService/Headcraft/Commands/CommandExecutor.luau`
- `src/ServerScriptService/Headcraft/Commands/PermissionChecker.luau`
- `src/ServerScriptService/Headcraft/Commands/TypeRegistry.luau`
- `src/ServerScriptService/Headcraft/Moderation/*.luau`

## Öffentliche APIs der Moderationsdienste

Alle Methoden geben `(boolean, string)` zurück, sofern nicht anders angegeben.
`moderatorId = 0` kennzeichnet eine Systemaktion (Backend/AntiCheat) und umgeht
die Spielerrechteprüfung; alle anderen Moderatoren werden gegen
`PermissionService:Has` und `PermissionService:CanTarget` geprüft.

### BanService

```lua
BanService:Ban(moderatorId, userId, reason, durationSeconds?, source?) -> (boolean, string)
BanService:Unban(moderatorId, userId, reason, source?) -> (boolean, string)
BanService:CheckBan(userId) -> ModerationRecord?
BanService:GetActiveBans() -> { ModerationRecord }
BanService:GetBans(userId) -> { ModerationRecord }
```

`durationSeconds = nil` bedeutet permanent. Gespeichert wird in
`Headcraft_Bans` unter der UserId als Key. Zusätzlich wird – falls vorhanden –
`Players:BanAsync` mit `ApplyToUniverse = true` und `Players:UnbanAsync` in `pcall`
aufgerufen. Scheitert nur die Roblox-API, bleibt der lokale Ban aktiv und wird
geloggt. `CheckBan` ignoriert abgelaufene TempBans und wird von `PlayerService`
beim Join verwendet.

### WarnService

```lua
WarnService:Warn(moderatorId, userId, reason, source?) -> (boolean, string)
WarnService:GetWarnings(userId) -> { ModerationRecord }
WarnService:GetWarnedUsers() -> { number }
WarnService:GetAllWarnings() -> { ModerationRecord }
WarnService:ClearWarnings(moderatorId, userId, source?) -> (boolean, string)
```

Gespeichert wird in `Headcraft_Warnings` (maximal 200 Einträge pro UserId).
`GetAllWarnings` liefert nur UserIds, die in dieser Session verwarnt wurden.

### KickService

```lua
KickService:Kick(moderatorId, userId, reason, source?) -> (boolean, string)
```

Der `ModerationRecord` wird vor `player:Kick` erzeugt und in die History
geschrieben. Offline-Ziele werden abgelehnt.

### MuteService

```lua
MuteService:Mute(moderatorId, userId, durationSeconds?, reason?, source?) -> (boolean, string)
MuteService:Unmute(moderatorId, userId, reason?, source?) -> (boolean, string)
MuteService:IsMuted(userId) -> boolean
MuteService:GetMutes() -> { ModerationRecord }
```

`durationSeconds = nil` bedeutet dauerhaft; ein String an Position 3 wird als
Grund interpretiert. Mutes liegen in `Headcraft_Settings` unter dem Key `Mutes`.
`ShouldDeliverCallback` wird auf allen vorhandenen und später erstellten
`TextChannel`s installiert und blendet Nachrichten von gemuteten Spielern sowie
Präfix-Nachrichten von Spielern mit `Admin.Panel` aus. Bestehende Callbacks
werden verkettet und in `Destroy` wiederhergestellt.

### HistoryService

```lua
HistoryService:Add(record) -> boolean
HistoryService:Get(userId, limit?) -> { ModerationRecord }
HistoryService:GetRecent(limit?) -> { ModerationRecord }
HistoryService:Clear(moderatorId) -> boolean
```

Ringpuffer mit 1000 Einträgen im Speicher, 500 Einträge in
`Headcraft_History` / `Recent`. `Clear` verlangt `Logs.Manage` (außer bei
Systemaufruf mit `moderatorId = 0`).

### Request-Aktionen (in `HistoryService:Start` registriert)

| Aktion | Permission | Antwort |
|---|---|---|
| `GetPlayerProfile` | `Admin.Panel` | `{ session, rank, warnings, bans, history, detections, riskScore, muted }` oder `{ ok=false, error }` |
| `GetModeration` | `Moderation.ViewHistory` | `{ kind, records }` für `Bans`, `Warnings`, `Mutes`, `History` oder `{ ok=false, error }` |

`GetCommands` und `GetCommandHistory` gehören zur Command-Engine und werden
dort registriert.

## Command-Definitionen (B3)

Jedes Definitionsmodul gibt ein Array zurück. Ein Eintrag hat die Form:

```lua
{
	Name = "kick",
	Aliases = { "k" },
	Category = "Player",
	Description = "…",
	Permission = "Player.Kick",
	Args = {
		{ Name = "targets", Type = "players", Required = true, Description = "Zielspieler" },
		{ Name = "reason", Type = "string", Required = false, Default = "Kein Grund angegeben", Rest = true },
	},
	Run = function(context, args) -> (boolean, string, any?) end,
}
```

`context` enthält `Executor`, `ExecutorId`, `Framework`, `Reply`, `Source` und
`PermissionChecker`. `CommandExecutor` führt `Run` in `pcall` aus und verpackt
die drei Rückgabewerte als `CommandResult { success, message, data }`. Dienste
werden ausschließlich in `Run` über `context.Framework:TryGetService` geholt.

### Player.luau

| Command | Alias | Permission | Argumente |
|---|---|---|---|
| `kick` | `k` | `Player.Kick` | `targets: players`, `reason?: string (Rest)` |
| `ban` | `b` | `Player.Ban` | `targets: players`, `duration?: duration`, `reason?: string (Rest)` |
| `unban` | `ub` | `Player.Ban` | `target: player`, `reason?: string (Rest)` |
| `tempban` | `tb` | `Player.Ban` | `targets: players`, `duration: duration`, `reason?: string (Rest)` |
| `warn` | `w` | `Moderation.Warn` | `targets: players`, `reason: string (Rest)` |
| `mute` | `m` | `Moderation.Mute` | `targets: players`, `duration?: duration`, `reason?: string (Rest)` |
| `unmute` | `um` | `Moderation.Mute` | `targets: players`, `reason?: string (Rest)` |
| `freeze` | `fz` | `Player.Manage` | `targets: players` |
| `unfreeze` | `ufz` | `Player.Manage` | `targets: players` |
| `bring` | `br` | `Player.Teleport` | `targets: players` |
| `goto` | `gt` | `Player.Teleport` | `target: player` |
| `teleport` | `tp` | `Player.Teleport` | `target: player`, `destination: string (Rest)` |
| `respawn` | `rs` | `Player.Manage` | `targets: players` |
| `spectate` | `spec` | `Admin.Panel` | `target?: string (Rest)` |

Freeze speichert den ursprünglichen `Anchored`-, `WalkSpeed`- und
`JumpPower`-Wert pro UserId im Modul. Ein `CharacterAdded`-Listener wendet den
Freeze auf neue Charaktere erneut an; `PlayerRemoving` und `unfreeze` trennen die
Verbindung und entfernen den Eintrag. Teleporte nutzen
`MovementExceptions:Teleport` und fallen auf `HumanoidRootPart:PivotTo` zurück.

### Server.luau

| Command | Alias | Permission | Argumente |
|---|---|---|---|
| `announce` | `say` | `Server.Announce` | `message: string (Rest)` |
| `serverinfo` | `si` | `Admin.Panel` | – |
| `players` | `pl` | `Admin.Panel` | `limit?: integer` (1–100) |
| `shutdown` | `sd` | `Server.Shutdown` | – |
| `clearlogs` | `cl` | `Logs.Manage` | – |

### AntiCheat.luau

| Command | Alias | Permission | Argumente |
|---|---|---|---|
| `anticheat` | `ac` | `AntiCheat.Manage` | `mode?: string`, `enabled?: boolean` |
| `detections` | `dets` | `AntiCheat.ViewDetections` | `target?: player`, `limit?: integer` (1–200) |
| `detectioninfo` | `di` | `AntiCheat.ViewDetections` | `id: detectionId` |
| `whitelist` | `wl` | `AntiCheat.Manage` | `target: player`, `whitelisted?: boolean` |
| `blacklist` | `bl` | `AntiCheat.Manage` | `target: player`, `blacklisted?: boolean` |
| `setrisk` | `sr` | `AntiCheat.Manage` | `target: player`, `score: integer` (0–10000) |
| `resetrisk` | `rr` | `AntiCheat.Manage` | `target: player` |

`anticheat` akzeptiert nur `Monitor` und `Enforce` als Modus. `blacklist` ist die
Umkehrung der Whitelist, weil `DetectionManager` nur `SetWhitelisted` anbietet.

### Moderation.luau

| Command | Alias | Permission | Argumente |
|---|---|---|---|
| `viewhistory` | `vh` | `Moderation.ViewHistory` | `target: player`, `limit?: integer` (1–200) |
| `viewwarnings` | `vw` | `Moderation.ViewHistory` | `target: player` |
| `viewprofile` | `vp` | `Admin.Panel` | `target: player` |
| `moderationhistory` | `mh` | `Moderation.ViewHistory` | `kind?: string` (`Bans`, `Warnings`, `Mutes`, `History`) |

`viewprofile` bündelt öffentliche APIs: Sitzung, Rang, Ban, Verwarnungen,
History, Detections, Risikowert und Mute-Status. Es ruft nicht die private
`_getPlayerProfile`-Methode von `HistoryService` auf.

### Permissions.luau

| Command | Alias | Permission | Argumente |
|---|---|---|---|
| `setrank` | `rank` | `Admin.ManageRanks` | `target: player`, `rank: rank` |
| `removerank` | `derank` | `Admin.ManageRanks` | `target: player` |
| `permissions` | `perms` | `Admin.Panel` | `target?: player` |
| `grantpermission` | `grant` | `Admin.ManagePermissions` | `target: player`, `permission: permission` |
| `revokepermission` | `revoke` | `Admin.ManagePermissions` | `target: player`, `permission: permission` |

`permissions` zeigt ohne Ziel die eigenen Rechte. Alle Rang-/Rechteänderungen
übergeben die serverseitig ermittelte `ExecutorId` an `PermissionService`;
 eigene Range und Ziele mit höherer Priorität werden vom Service abgelehnt.

### Utility.luau

| Command | Alias | Permission | Argumente |
|---|---|---|---|
| `help` | `h` | – | `command?: command` |
| `cmds` | `commands` | – | `category?: string` |

Beide Commands lesen `CommandRegistry:GetForUser(executorId)`. `help` zeigt
Details nur für Commands, die der Spieler tatsächlich ausführen darf.

## Öffentliche API für Spielentwickler: Custom Commands

`CommandRegistry:Register(def)` nimmt eine Definition nach Vertrag §7 an und
gibt `(boolean, string?)` zurück. Der Name wird kleingeschrieben, Aliase werden
auf den kanonischen Namen abgebildet.

```lua
local ServerScriptService = game:GetService("ServerScriptService")
local framework = require(ServerScriptService.Headcraft.Core.Framework)
local registry = framework:GetService("CommandRegistry")

local ok, err = registry:Register({
	Name = "mycommand",
	Aliases = { "mc" },
	Category = "Allgemein",
	Description = "Beispielbefehl",
	Permission = "Admin.Panel",
	Args = {
		{ Name = "text", Type = "string", Required = true, Description = "Text" },
	},
	Run = function(context, args)
		context.Reply("Eingabe: " .. args.text)
		return true, "Befehl ausgeführt."
	end,
})

if not ok then
	framework.Log:Warn("MyCommands", "Registrierung fehlgeschlagen", { reason = err })
end
```

Mit `CommandRegistry:Unregister(name)` wird ein Befehl wieder entfernt.

## Annahmen

- `DataService`, `EventService`, `PermissionService` und `HistoryService` sind
  über `framework:TryGetService` erreichbar; fehlende Dienste führen zu klaren
  Fehlermeldungen statt zu stillen Erfolgsmeldungen.
- `moderatorId = 0` ist das von `SyncManager` und `RiskManager` verwendete
  Systemkennzeichen (siehe deren Aufrufe: `Ban(0, ...)`, `Warn(0, ...)`,
  `Kick(0, ...)`).
- Offline-Ziele werden über `Players:GetUserIdFromNameAsync` aufgelöst; die
  Namenauflösung kann yielden und ist in `pcall` eingepackt.
- `Constants.Permissions` liefert die Rechtestrings; `Log:Write("Admin", …)`
  schreibt in die Log-Kategorie `Admin`.
- Die Services laufen ausschließlich serverseitig; es gibt keine Secrets in
  ReplicatedStorage oder StarterPlayer.
- `TypeRegistry` liefert für `player` und `players` entweder Online-`Player`-
  Instanzen oder Offline-Deskriptoren mit `UserId`, `Name`, `DisplayName` und
  `IsOffline`. Definitionen greifen deshalb nur auf diese Felder zu.
- `duration` wird vor `Run` in Sekunden aufgelöst; `nil` bedeutet `perm`.
- Chat-Befehle mit Präfix und `TextChatCommand` werden von `CommandRegistry`
  verdrahtet; B3 ändert keine Chat- oder UI-Dateien.

## Bekannte Grenzen

- DataStore kann keine Keys auflisten. `GetAllWarnings` kennt daher nur die in
  dieser Session verwarnte Nutzer; `GetPlayerProfile` liefert die Warnungen
  eines einzelnen Users auch aus früheren Sessions.
- `GetActiveBans` ist der Cache der laufenden Session. Bans einzelner offline
  Spieler werden erst bei `CheckBan` (Join oder Profilabfrage) in den Cache
  geladen.
- Die Roblox-Ban-API ist nicht auf jeder Experience verfügbar. Ist sie es
  nicht, greift nur der lokale Ban über `CheckBan`.
- Legacy-ChatService (`ChatVersion = LegacyChatService`) bietet keinen
  serverseitigen Zustell-Hook. Der Fallback beobachtet `player.Chatted`,
  benachrichtigt Moderatoren und loggt – er kann die Nachricht nicht
  zurückhalten.
- `ClearWarnings` erzeugt einen `Warn`-Record mit dem Grund „Verwarnungen
  wurden zurückgesetzt.“, weil der `ModerationRecord`-Typ keine eigene
  `Clear`-Variante besitzt.
- Die History speichert auf Platte nur die letzten 500 Einträge; ältere
  Einträge bleiben bis zum nächsten Neustart nur im 1.000er-Ringpuffer.
- Freeze-Zustände werden nicht in DataStore gespeichert und enden mit der
  Session. Ein Spieler, der den Server verlässt, ist nach dem Rejoin frei.
- `teleport` akzeptiert nur `x,y,z` oder einen eindeutigen Spielernamen; kein
  `NameOfService`-Pfad und keine Rotationsargumente.
- `blacklist` entfernt nur den Whitelist-Eintrag. Es gibt keine separate
  Blacklist im `DetectionManager`, daher werden alle Spieler ohne Whitelist
  gleich behandelt.
- `Audio`- oder Textausgaben der Commands sind auf 500 Zeichen gekürzt; `data`
  enthält die vollständigen Tabellen für UI-Auswertung.
- Alle sechs Definitionsdateien nutzen `--!nonstrict`, weil Framework-Dienste
  zur Laufzeit dynamisch über `TryGetService` aufgelöst werden. `luau-analyze`,
  `selene` und `luac` sind in dieser Umgebung nicht installiert; die Syntax
  wurde durch vollständiges Lesen aller Dateien geprüft.
- Kein Lauf gegen Roblox Studio oder einen echten DataStore: Die Dateien
  sind nicht in Studio geladen und nicht gegen einen Live-Server getestet
  worden.
