PAKET: A_core_backend

Deine Pfade:
- src/ReplicatedStorage/Headcraft/Shared/**  (Types, Constants, Configuration, Utilities/*)
- src/ServerScriptService/Headcraft/Bootstrap.server.luau
- src/ServerScriptService/Headcraft/Configuration/**  (init.luau = ServerConfig, Ranks.luau)
- src/ServerScriptService/Headcraft/Core/**  (Framework, ModuleLoader, PermissionService, PlayerService, EventService, DataService, RemoteService)
- src/ServerScriptService/Headcraft/Backend/**  (APIClient, Authentication, RequestManager, SyncManager, UpdateManager)
- docs/BACKEND_API.md  (exakte Spezifikation aller Routen aus CONTRACT §9 inkl. Request/Response-JSON, Statuscodes, Auth-Fluss,
  Rate-Limits, Discord-Eventnamen – damit das Backend-Team das umsetzen kann)
- docs/packages/A_core_backend.md

Umfang (CONTRACT §2, §3, §4, §5, §9, §10 Aktionen von Paket A, §10b, §11):
- Framework + ModuleLoader: lädt Services aus Core, Backend, Commands, Moderation, AntiCheat (Ordner dürfen fehlen),
  topologische Sortierung, Zyklen-Erkennung, Status pro Service, idempotenter Start.
- Alle Shared Utilities exakt nach §10b, Constants vollständig (alle Events, Permissions, Channels, RemoteNames, DefaultRoles mit
  sinnvoller Vererbung: TrialModerator < Moderator < Admin < HeadAdmin < CoOwner < Owner; Developer eigene Rechte inkl. Logs.View, AntiCheat.ViewDetections).
- RemoteService mit Validierung, Größenlimits, Rate-Limits, Permission-Gate, Push-APIs.
- PermissionService vollständig inkl. Group-Ranks (GetRankInGroup mit Cache + pcall), Custom Roles, Grants/Revokes,
  Persistenz über DataService, Backend-Sync-Merge, `Changed`-Signal → Push `PermissionsChanged` an betroffenen Spieler.
- PlayerService, EventService, DataService wie spezifiziert.
- Backend: Secret über HttpService:GetSecret (pcall; ohne Secret → Backend deaktiviert, Status "NoCredentials"),
  Handshake, Token-Erneuerung vor Ablauf, Circuit-Breaker, Queues, BindToClose-Flush, Heartbeat (Remote-Kommandos vom Backend:
  `announce`, `kick`, `ban`, `unban`, `reloadPermissions`, `shutdown` – nur über die zuständigen Services, via TryGetService),
  Versionscheck. HttpService.HttpEnabled==false → klar loggen, Backend aus, Spiel läuft weiter.
- Request-Aktionen: GetBootstrap, GetOverview, GetPlayers, GetRoles, GetLogs, GetSettings, UpdateSetting.
- Activity-Feed: Ringpuffer (200) aus Events (Join/Leave/ModerationAction/Detection/CommandExecuted) → Push `Activity` an Admin.Panel.
- Discord: EventService leitet PlayerJoined, PlayerLeft, Detection (≥ Medium), ModerationAction, CommandExecuted,
  ServerEvent, SecurityAlert an SyncManager:QueueEvent weiter. Keine Webhooks/Tokens im Roblox-Code.
- Test-Hooks: Framework._resetForTests() ist NICHT nötig; aber jeder Service soll ohne Spieler und ohne Backend laden.
