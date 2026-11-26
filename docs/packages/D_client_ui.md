# Paket D_client_ui

## Dateien

### D1 (bestehend)
| Datei | Zweck |
|---|---|
| `src/StarterPlayer/StarterPlayerScripts/HeadcraftClient.client.luau` | Client-Einstieg: Remotes, Bootstrap, Nicht-Admin-Benachrichtigungen, Freeze/Spectate, ClientReport |
| `src/ReplicatedStorage/Headcraft/Client/CommandClient/init.luau` | Remote-Wrapper: `Request`, `Command`, `Autocomplete`, `OnPush`, `Report` |
| `src/ReplicatedStorage/Headcraft/Client/Notifications/init.luau` | Toast-Stack, Ank�ndigungsbanner, Freeze-Hinweis |
| `src/ReplicatedStorage/Headcraft/Client/AdminUI/init.luau` | Fenster, Sidebar, Seitenwechsel, Toggle, Mobile-Layout, Seiten-Ladeerror |
| `src/ReplicatedStorage/Headcraft/Client/Interface/Components/init.luau` | UI-Bausteine (bestehende Signaturen erhalten, erweitert) |
| `src/ReplicatedStorage/Headcraft/Client/Interface/Theme.luau` | Design-Tokens (von anderem Agenten, nicht verändert) |

### D2 (dieser Auftrag)
| Datei | Zweck |
|---|---|
| `src/ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Overview.luau` | Übersicht: Serverstatus, Live-Aktivität, letzte Erkennungen |
| `src/ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Players.luau` | Spielerliste, Profil, Moderations-/Teleport-Aktionen |
| `src/ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Moderation.luau` | Bans/Warnungen/Mutes/History, Unban |
| `src/ReplicatedStorage/Headcraft/Client/AdminUI/Pages/AntiCheat.luau` | Live-Erkennungen, Filter, Risikowerte, Details, Whitelist |
| `src/ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Commands.luau` | Command-Browser, Konsole mit Autocomplete, History |
| `src/ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Permissions.luau` | Rollen, Matrix, Zuweisungen, Rang-/Permission-Änderungen |
| `src/ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Logs.luau` | Admin/Security/System-Protokolle mit Filter |
| `src/ReplicatedStorage/Headcraft/Client/AdminUI/Pages/Settings.luau` | Status, Backend, Anti-Cheat- und erlaubte Einstellungen |

## Öffentliche APIs

### `CommandClient`

```lua
CommandClient.WaitForRemotes(timeout: number?, attempts: number?): Folder?
CommandClient.new(remotes: Folder): CommandClient?

client:Request(action: string, args: table?, timeout: number?): (boolean, any)
client:Command(text: string): CommandResult
client:Autocomplete(text: string): { suggestions: {Suggestion} }
client:OnPush(channel: string, fn: (payload: table) -> ()): { Disconnect: () -> () }
client:Report(kind: string, data: table?): boolean
client:Destroy()
```

Erlaubte Report-Arten: `UiError`, `InputAnomaly`, `DetectionSeen`. Pro Client maximal ein Report pro 30 Sekunden. Argumente werden vor dem Senden begrenzt (Strings = 500 Zeichen, Tabellen = 50 Einträge, Tiefe = 3, keine Zyklen). Antworten von `RemoteFunction` haben ein Zeitfenster von 8 Sekunden (`Autocomplete`: 4 Sekunden).

### `Notifications`

```lua
local notifications = Notifications.new(client, playerGui?)
notifications:Toast(kind, title, message)
notifications:Announcement(message, from)
notifications:Dismiss(frame)
notifications:Freeze(frozen: boolean)
notifications:Destroy()
```

Erzeugt zur Laufzeit eine eigene `ScreenGui` (`ResetOnSpawn=false`, `IgnoreGuiInset=true`, `DisplayOrder=30`). Maximal fünf Toasts, automatisches Entfernen nach 5 Sekunden, Ankündigungen nach 9 Sekunden.

### `AdminUI`

```lua
local ui = AdminUI.new(client, bootstrap)
ui:SetNotify(fn)
ui:SetStatus(text)
ui:Has(permission): boolean
ui:HasAny(permissions): boolean
ui:OpenPage(name): boolean
ui:RefreshPermissions(permissions, rank?)
ui:SetVisible(open, instant?)
ui:Toggle()
ui:IsVisible(): boolean
ui:SetSidebar(open)
ui:UpdateLayout()
ui:DestroyPages()
ui:Destroy()
```

Seiten werden lazy aus `Client/AdminUI/Pages/<Name>` geladen und müssen die Signatur erfüllen:

```lua
local Page = {}
function Page.new(parentFrame: Frame, ctx: table)
	-- ...
	return { Destroy = function() end, OnShow = function() end }
end
return Page
```

Seitenamen: `Overview`, `Players`, `Moderation`, `AntiCheat`, `Commands`, `Permissions`, `Logs`, `Settings`.

### Seiten-Kontext `ctx`

Alle Funktionen funktionieren sowohl mit Punkt- als auch mit Doppelpunkt-Aufruf (wie von `AdminUI/init.luau` bereitgestellt).

| Feld | Bedeutung |
|---|---|
| `ctx.Client` | Roher `CommandClient` |
| `ctx:Request(action, args?)` | `(ok, dataOrError)` über `Remotes.Request` |
| `ctx:Command(text)` | `CommandResult` über `Remotes.Command` |
| `ctx:Autocomplete(text)` | `{suggestions=...}` über `Remotes.Autocomplete` |
| `ctx:OnPush(channel, fn)` | Push-Listener mit `Disconnect` |
| `ctx:Report(kind, data?)` | Rate-limitierter ClientReport |
| `ctx:Notify(kind, title, message)` | Toast über die Notification-Instanz |
| `ctx:HasPermission(permission)` / `ctx.Has(permission)` | Clientseitige Komfortprüfung |
| `ctx:OpenPage(name)` | Seitenwechsel |
| `ctx:SetStatus(text)` | Fußzeile der Admin-UI |
| `ctx:Escape(text)` | Escaping für Command-Texte |
| `ctx:BuildCommand(name, userId, reason?)` | Baut einen sicheren Command-Text |
| `ctx.Theme`, `ctx.Components`, `ctx.Constants`, `ctx.Maid`, `ctx.Util`, `ctx.Signal` | Geteilte Module |
| `ctx.Permissions`, `ctx.Rank`, `ctx.Prefix`, `ctx.Version` | Bootstrap-/Kontextdaten |

Ziele für Moderationsaktionen werden immer als numerische UserId in den Command-Text gebaut; der Server prüft Berechtigungen erneut.

### Seiten (D2)

- **Overview**: `GetOverview`, Live-Updates über Push `Activity`/`Detection`, Serverstatus-Kacheln, begrenzte Live-Listen (max. 200).
- **Players**: `GetPlayers`, Suche/Sortierung über Tabelle, Detailansicht über `GetPlayerProfile`, Aktionen `kick/warn/mute/freeze/bring/to/tempban/ban` über `Remotes.Command` mit Bestätigungsdialog und Grund-Eingabe. UserId als Ziel, Gründe über Escaping.
- **Moderation**: Tabs Bans/Warnings/Mutes/History via `GetModeration`, Unban über Command `unban <userId> "<grund>"`.
- **AntiCheat**: `GetDetections`, `GetRiskScores`, `GetWhitelist`, Live-Push `Detection`, Filter nach Kategorie/Schweregrad, Detail-Panel, Whitelist über `SetWhitelist` (nur bei `AntiCheat.Manage`).
- **Commands**: `GetCommands`-Browser mit Suche/Sortierung, Konsole mit `Remotes.Autocomplete` (Tab übernimmt Vorschlag, Pfeiltasten wählen), lokale Pfeil-hoch-Historie, Server-History via `GetCommandHistory`.
- **Permissions**: `GetRoles`, Rollenliste mit Matrixanzeige, Zuweisungen; Änderungen über Commands `setrank`, `removerank`, `grantpermission`, `revokepermission`.
- **Logs**: `GetLogs` mit Tabs Admin/Security/System, Filter über Tabellensuche.
- **Settings**: `GetSettings`, Status/Backend/Version, erlaubte Änderungen über `UpdateSetting`; AntiCheat-Pfade nur mit `AntiCheat.Manage`, sonst `Server.Manage`.

### `Components` (D1, genutzt von D2)

Bestanden bleiben: `Frame`, `Label`, `Button`, `TextInput`, `SearchField`, `Badge`, `Card`, `StatTile`, `EmptyState`, `ErrorState`, `Spinner`, `Skeleton`, `Toggle`, `Select`, `Tabs`, `Table`, `Dialog`.

## Annahmen

- `ReplicatedStorage.Headcraft.Remotes` wird von Paket A erzeugt; die fünf Remote-Namen stammen aus `Shared/Constants.RemoteNames`.
- `GetBootstrap` liefert `{isAdmin, rank, permissions, theme?, prefix, version}`. `theme` wird nicht ausgewertet, weil `Interface/Theme.luau` die Design-Tokens zentral festlegt.
- Push-Payloads entsprechen `Shared/Constants.Channels`; unbekannte oder falsch geformte Payloads werden verworfen.
- `Shared/Configuration.Interface.ToggleKey` ist ein gültiger `Enum.KeyCode`-Name; bei ungültigem Wert wird `F2` verwendet.
- Seiten laden lazy über `AdminUI/init.luau` und erhalten den von AdminUI erzeugten `ctx`. Fehlt ein Seitenmodul oder schlägt Laden fehl, zeigt AdminUI einen ehrlichen Fehlerzustand.
- `GetPlayers` liefert entweder eine Liste von Sessions oder `{players=...}`; die Players-Seite normalisiert beide Formen defensiv.
- `GetRoles` liefert `{roles, assignments}` gemäß CONTRACT; die Permissions-Seite toleriert auch direkte Rollenlisten.
- `GetSettings` liefert Status-/Konfigurationsdaten; die Settings-Seite rendert nur bekannte Felder und nutzt `UpdateSetting` nur für whitelisted Pfade.

## Bekannte Grenzen

- D2-Seiten wurden als Teilpaket erstellt; `StarterPlayerScripts/HeadcraftClient.client.luau`, `CommandClient`, `Notifications`, `AdminUI/init.luau` und `Interface/Components/init.luau` wurden nicht verändert.
- Toasts haben feste Höhe; sehr lange Nachrichten werden gekürzt/umgebrochen (D1-Limit).
- Die Tabelle blättert seitenweise statt zu virtualisieren; Seitengröße 10-500. Sehr große Datensätze sollten serverseitig vorgefiltert werden.
- Das Dropdown begrenzt die sichtbare Liste auf acht Einträge und hat keine eigene Scrollleiste.
- Der ClientReport ist nur ein Indiz, keine Sanktion.
- Es gibt keine Heartbeat-Schleife für UI-Aktualisierungen; Live-Listen werden über Push aktualisiert und auf 200 Einträge begrenzt.
- Settings deaktiviert Controls bei fehlender Permission nur als UI-Komfort; die endgültige Prüfung liegt serverseitig.
- AntiCheat-Whitelist-Darstellung basiert auf `GetWhitelist`/Push-Daten; wenn das Backend nur IDs ohne Status liefert, wird Whitelist-Status konservativ angezeigt.
- `luau-analyze` und `selene` sind in dieser Umgebung nicht installiert. Die Dateien wurden nach dem Schreiben erneut gelesen und manuell auf Syntax, Vorwärtsreferenzen, fehlende `local`-Deklarationen und offensichtliche API-Mismatches geprüft; ein automatisierter Analyse-Lauf fand nicht statt.
