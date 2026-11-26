PAKET: D_client_ui

Deine Pfade:
- src/ReplicatedStorage/Headcraft/Client/**  (AdminUI/*, CommandClient/*, Notifications/*, Interface/*)
- src/StarterPlayer/StarterPlayerScripts/HeadcraftClient.client.luau
- docs/packages/D_client_ui.md

Umfang (CONTRACT §3 Remotes/Push-Kanäle, §10 Request-Aktionen, §1 "kein StarterGui"):
HeadcraftClient.client.luau: wartet auf `ReplicatedStorage.Headcraft.Remotes` (WaitForChild mit Timeout + Retry), ruft
 `Request("GetBootstrap")`. Nicht-Admins bekommen nur Notifications (Toast/Announcement) und Freeze/Spectate-Handling.
 Admins (permissions enthält "Admin.Panel") bekommen die Admin-Oberfläche, aufgebaut per Code in PlayerGui
 (ScreenGui ResetOnSpawn=false, IgnoreGuiInset=true, ZIndexBehavior Sibling). Bei Push `PermissionsChanged` UI auf-/abbauen.
 Optionaler, nicht vertrauenswürdiger ClientReport (kleines Set an Indizien, max. 1 Report/30 s).

Design (professionelles Desktop-Dashboard, kein Roblox-Standard-Look):
 - Design-Tokens zentral in Interface/Theme.luau (Farben: Hintergrund #0E1014, Fläche #161920, Fläche erhöht #1D2129,
   Rand #2A2F3A, Text #E6E8EC, Text sekundär #9AA1AD, Akzent #5B8CFF, Erfolg #3FB950, Warnung #D29922, Fehler #F85149;
   Abstände 4/8/12/16/24; Radien 6/10; Schrift `Font.fromEnum(Enum.Font.GothamMedium)` bzw. BuilderSans via
   Font.new("rbxasset://fonts/families/BuilderSans.json", weight)), Textgrößen 12/14/16/20/24.
 - Dezente Transparenz, UIStroke statt harter Ränder, Schatten über ImageLabel-Slice oder zweite Frame-Ebene, abgerundete Ecken (UICorner),
   TweenService-Animationen (0.15–0.25 s, Quad/Out), Hover-Zustände, keine übertriebenen Gradients, keine Zufallsfarben,
   keine unnötigen Icons (Text-Labels in der Sidebar genügen).
 - Responsive: Fenster 1100x680 max, skaliert mit UIScale nach Viewport (auch Mobile: Sidebar einklappbar, Touch-Toggle-Button).
 - Toggle mit Taste aus Shared/Configuration.Interface.ToggleKey (Standard F2) + kleiner Button oben links.
Komponenten (Interface/Components/*): Button (primary/secondary/danger/ghost), TextInput, SearchField, Select/Dropdown,
 Toggle, Table (Spalten, Sortierung per Klick auf Header, Filter, virtualisiert oder seitenweise bei >100 Zeilen),
 Card/StatTile, Badge (Severity-Farben), Tabs, Dialog (Bestätigung), Toast-Stack, Spinner/Skeleton (Loading), EmptyState, ErrorState.
Seiten (AdminUI/Pages/*) – alle mit echten Daten über `Remotes.Request`, Loading/Error/Empty-States:
 Overview (GetOverview + Live-Activity über Push `Activity`/`Detection`), Players (GetPlayers, Suche, Sortierung, Detailansicht über
 GetPlayerProfile, Aktionen kick/warn/mute/freeze/teleport/ban/tempban mit Bestätigungsdialog + Grund-Eingabe, ausgeführt über
 `Remotes.Command` mit gebautem Command-Text, z. B. `kick 12345 "Grund"`; Ziele immer per UserId, Werte mit Anführungszeichen escapen),
 Moderation (Tabs Bans/Warnings/Mutes/History via GetModeration, Unban-Aktion), Anti-Cheat (Live-Detections via Push + GetDetections,
 Filter nach Kategorie/Severity, Risk Scores via GetRiskScores, Detail-Panel, Whitelist via GetWhitelist/SetWhitelist),
 Commands (GetCommands-Browser mit Suche/Kategorien, Konsole mit Autocomplete über `Remotes.Autocomplete` (Tab übernimmt Vorschlag,
 Pfeiltasten wählen), History via GetCommandHistory + lokale Pfeil-hoch-Historie), Permissions (GetRoles, Rollenliste,
 Permission-Matrix, Spielerzuordnung; Änderungen über Commands setrank/removerank/grantpermission/revokepermission),
 Logs (GetLogs mit Tabs Admin/Security/System, Filter), Settings (GetSettings, Toggles/Selects → UpdateSetting, Backend-Status, Version).
 Buttons/Seiten, für die die Permission fehlt, werden ausgeblendet oder deaktiviert (UI-Komfort – der Server prüft ohnehin).
Notifications: Toast-Stack unten rechts, Announcement-Banner oben mittig (Push `Announcement`), Freeze-Hinweis.
Spectate: Push `Spectate` setzt Camera.CameraSubject auf Humanoid des Ziels (nil → zurück zu eigenem).
Performance: keine Heartbeat-Loops für UI, Verbindungen via Maid aufräumen, Seiten lazy aufbauen, Tabellenzeilen wiederverwenden,
 Live-Listen begrenzen (max 200 Einträge).
Nutze Shared/Utilities (Signal, Maid, Util) gemäß CONTRACT §10b.
