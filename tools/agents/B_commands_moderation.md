PAKET: B_commands_moderation

Deine Pfade:
- src/ServerScriptService/Headcraft/Commands/**  (CommandRegistry, CommandParser, CommandExecutor, PermissionChecker, TypeRegistry, Definitions/*)
- src/ServerScriptService/Headcraft/Moderation/**  (BanService, WarnService, KickService, MuteService, HistoryService)
- docs/packages/B_commands_moderation.md

Umfang (CONTRACT §6, §7, §10 Aktionen von Paket B):
- Eigene Command Engine: Registry mit Aliases + Kategorien + dynamischer Registrierung/Entfernung, Parser (Quotes,
  Escapes, Präfix optional), TypeRegistry mit allen Typen aus §7 inkl. Suggest(), Executor mit Permission-Check,
  Validierung required/optional/default/rest, pcall-Fehlerbehandlung, Logging (Log-Kategorie "Admin" via framework.Log),
  Command-History, Autocomplete-Handler (`RemoteService:OnAutocomplete`: schlägt Command-Namen vor, dann Argumente
  gemäß Typ der aktuellen Position, nur Commands, die der Spieler ausführen darf).
- Registriere `RemoteService:OnCommand` (Quelle "UI") und Chat-Ausführung über TextChatService serverseitig:
  Erstelle einen TextChatCommand? Nein – verwende `TextChatService.TextChannels.RBXGeneral.ShouldDeliverCallback` NICHT für Ausführung.
  Nutze stattdessen `Players.PlayerAdded` → `player.Chatted` (funktioniert serverseitig auch mit TextChatService) für Präfix-Nachrichten;
  Ergebnis per Push `Toast` an den Ausführenden. Befehle aus dem Chat sollen für andere möglichst unsichtbar sein: in MuteService wird
  ShouldDeliverCallback für RBXGeneral gesetzt – dort auch Nachrichten, die mit dem Präfix beginnen UND von Spielern mit Admin.Panel
  stammen, nicht zustellen.
- Alle Commands vollständig (Definitions/Player, Server, AntiCheat, Moderation, Permissions):
  Player: kick, ban, unban, tempban, warn, mute, unmute, freeze, unfreeze, bring, goto, teleport (a zu b), respawn, spectate
  Server: announce, serverinfo, players, shutdown (Kick aller mit Nachricht, nur Server.Shutdown), clearlogs
  AntiCheat: anticheat (status|mode <Monitor|Enforce>|enable|disable), detections [player], detectioninfo <id>,
             whitelist <player>, blacklist <player> (= Whitelist entfernen + Risiko-Flag), setrisk <player> <n>, resetrisk <player>
  Moderation: viewhistory <player>, viewwarnings <player>, viewprofile <player>, moderationhistory [limit]
  Permissions: setrank <player> <rank>, removerank <player>, permissions [player], grantpermission <player> <perm>, revokepermission <player> <perm>
  Zusätzlich: help [command], cmds.
  AntiCheat-Commands nutzen `DetectionManager`/`RiskManager` über TryGetService und melden sauber, wenn AntiCheat nicht geladen ist.
  freeze: Anchored HumanoidRootPart + WalkSpeed/JumpPower serverseitig, Push `Freeze`; Zustand in PlayerService-Session `frozen`.
  bring/goto/teleport: IMMER über `MovementExceptions:Teleport(player, cframe)` (TryGetService; Fallback PivotTo), damit das Anti-Cheat
  das nicht als Exploit wertet. spectate: Push `Spectate {targetUserId}` an Ausführenden.
  Offline-Ziele: ban/unban/tempban/warn/viewhistory akzeptieren auch numerische UserId oder Namen (Players:GetUserIdFromNameAsync mit pcall).
- Moderation-Services exakt nach §6 inkl. DataStore-Persistenz über DataService, Roblox Ban API (Players:BanAsync/UnbanAsync, pcall),
  Mute über TextChatService (ShouldDeliverCallback auf allen TextChannels, auch nachträglich erstellten) + Legacy-Fallback.
  Bans werden beim Join von PlayerService über BanService:CheckBan geprüft (nicht von dir implementieren, nur bereitstellen).
- Request-Aktionen: GetPlayerProfile, GetModeration, GetCommands, GetCommandHistory.
- Öffentliche API für Spielentwickler: `CommandRegistry:Register(def)` dokumentieren (Custom Commands) mit Beispiel in docs.
