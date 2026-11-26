# Paket C_anticheat — Teilpaket C2 (Detections Physics/Remote/Tool/Character/Pattern/Instance)

Dieses Dokument beschreibt das gesamte Paket C. Der hier dokumentierte C2-Anteil
umfasst ausschließlich die sechs unten mit „C2“ markierten Detektionsmodule und
diese Datei. Alle anderen Dateien wurden von anderen Agenten nach `CONTRACT.md`
geschrieben und nicht verändert.

## Dateien

### In diesem Auftrag geschrieben (C2)

| Datei | Zweck |
|---|---|
| `src/ServerScriptService/Headcraft/AntiCheat/Detections/Physics.luau` | Assembly-Linearity/-Angular, Fling-Spitzen, Netzwerk-Ownership-Missbrauch |
| `src/ServerScriptService/Headcraft/AntiCheat/Detections/Remote.luau` | Häufung von `SecurityAlert`-Meldungen, optionale Überwachung von Spiel-Remotes |
| `src/ServerScriptService/Headcraft/AntiCheat/Detections/Tool.luau` | Nicht vom Server vergebene Tools in Character und Backpack |
| `src/ServerScriptService/Headcraft/AntiCheat/Detections/Character.luau` | Fehlende Teile, Root-Verlust, Größe/Scale, veränderte Motor6D-Verbindungen |
| `src/ServerScriptService/Headcraft/AntiCheat/Detections/Pattern.luau` | Statistische Häufung kleiner Verstöße über Zeit |
| `src/ServerScriptService/Headcraft/AntiCheat/Detections/Instance.luau` | Vom Client erzeugte BodyMover/Constraints und netzwerkbesessene Teile |
| `docs/packages/C_anticheat.md` | Diese Paketdokumentation |

### Übrige Dateien des Pakets (C1 und Parallelagenten, nicht verändert)

| Datei | Rolle laut Vertrag |
|---|---|
| `AntiCheat/DetectionManager.luau` | Zentraler Heartbeat (0,25 s, Batches à 25), Modul-Lader, `Report`, Ringpuffer (1000), Whitelist, Modus, Korrektur, Request-Aktionen, `WatchRemote` |
| `AntiCheat/RiskManager.luau` | Risikoscore, Zerfall, Schwellwerte und Aktionen (Log/NotifyAdmin/Warn/Kick/TempBan/Ban) |
| `AntiCheat/MovementExceptions.luau` | `Grant`/`Teleport`/`IsExempt`, Attribut `HeadcraftMovementException` am Character |
| `AntiCheat/DetectionLogger.luau` | Ringpuffer, `framework.Log`-Kategorie `Security`, Event `Detection`, Push, Sync, 2-s-Drosselung |
| `Detections/{Speed,Fly,Noclip,Teleport,Jump,Humanoid}.luau` | Klassische Bewegungs-, Flug-, Noclip-, Teleport-, Jump- und Humanoid-Erkennung |

## Modulvertrag (exakt wie vom DetectionManager aufgerufen)

```lua
local Modul = { Name = "Physics", Category = "Physics" }
function Modul:Init(ctx) end
function Modul:OnCharacter(player, character) end
function Modul:OnHeartbeat(ctx, state, dt) end
return Modul
```

- `ctx.Report(userId, category, severity, confidence, metadata)` — wird als normale
  Funktion aufgerufen (kein Doppelpunkt); der DetectionManager erhöht Confidence bei
  Wiederholung, prüft Whitelist, berechnet RiskScore und führt ggf. Korrekturen aus.
- `ctx.Framework`, `ctx.Config` (gemergte Defaults + ServerConfig), `ctx.MovementExceptions`,
  `ctx.Players`.
- `state` enthält `Player`, `UserId`, `Character`, `Root`, `Humanoid`, `LastPosition`,
  `LastTime`, `LastGoodPosition`, `OnGround`, `GroundPart`, `GroundY`, `GroundVelocity`,
  `Ping`, `GraceUntil`, `ExpectedHumanoid`, `Violations`. Modulinterne Felder tragen
  vorangestellte Modulnamen (z. B. `_PhysicsLastVelocity`).
- Jedes Modul hat eine lokale `DEFAULTS`-Tabelle, weil `Config.Modules.<Name>` in der
  Serverkonfiguration nur `{ Enabled = true }` enthält. `Severity` fällt auf
  `ctx.Config.Severity.<Name>` und dann auf einen harten Wert zurück.
- Alle Module respektieren `Enabled == false`, die 3-s-Spawn-Grace, Whitelist (über
  `ctx.Report`), `MovementExceptions:IsExempt` (wo Bewegung gemeint ist), `SeatPart`
  sowie Ragdoll-/Physik-/Fall-Zustände. Es gibt keine Loops pro Spieler; alle Samples
  laufen im zentralen Heartbeat.

## Öffentliche APIs (C2)

### Physics

- `Physics:Init(ctx)`, `Physics:OnCharacter(player, character)`, `Physics:OnHeartbeat(ctx, state, dt)`
- Meldungen: `Reason = "ExcessiveVelocity"`, `"Fling"`, `"NetworkOwnership"`.
- Konfiguration (`AntiCheat.Modules.Physics`): `MaxLinearSpeed` (120), `MaxAngularSpeed`
  (25), `SpeedSamples` (3), `FlingDelta` (140), `MinFlingSpeed` (60), `NetworkRadius` (28),
  `NetworkMaxParts` (8), `NetworkMaxSpeed` (90), `ScanInterval` (1), `ReportInterval` (1,5),
  `Severity`.
- Geschwindigkeit wird gegen die erwartete `WalkSpeed` (mindestens das 3-Fache) und
  gegen den Boden-Offset `GroundPart.AssemblyLinearVelocity` geprüft.

### Remote

- `Remote:Init(ctx)`, `Remote:OnHeartbeat(ctx, state, dt)`
- `Remote:ReportAbuse(playerOrUserId, kind, metadata)` — für Spielcode; akzeptiert
  `RemoteAbuse` und `InvalidRemoteArguments`. Drei Meldungen im Fenster (Standard 10 s)
  ergeben eine Detection mit `Reason = "RepeatedRemoteAbuse"`.
- `Remote:WatchRemote(remote, schema, rateLimit)` — optional, für Spiel-Remotes.
  `schema = { MaxArgs = n, [1] = {type="string", max=500}, ... }`,
  `rateLimit = { Limit = 30, Window = 10, Passthrough = false }`.
  Bei `RemoteFunction` wird ein bestehender `OnServerInvoke`-Handler eingepackt und
  nur bei gültigen Argumenten aufgerufen.
- `Remote:StopWatching(remote)`, `Remote:Destroy()` — erzeugen keine hängenden Handler.
- Meldungen aus `WatchRemote`: `Reason = "RateLimit"`, `"TooManyArguments"`,
  `"InvalidRemoteArguments"`.
- Konfiguration: `AlertWindow` (10), `AlertThreshold` (3), `ReportInterval` (2),
  `MaxArgs` (32), `MaxAlerts` (200), `RateLimit`.

### Tool

- `Tool:Grant(player, tool)` — taggt ein Tool mit `HeadcraftServerTool = true` und
  `HeadcraftServerToolOwner = <UserId>` und gibt den Namen frei.
- `Tool:Allow(player, toolName)` — gibt einen Toolnamen pro Spieler frei (ruft zusätzlich
  `DetectionManager:AllowTool` auf, wenn verfügbar).
- `Tool:_isAuthorized` priviligiert: Attribut `HeadcraftServerTool`, Attribut
  `HeadcraftServerToolOwner`, Tag `HeadcraftServerTool`, freigegebener Name,
  `Config.Modules.Tool.AllowedNames`.
- Meldung: `Reason = "UnauthorizedTool"` mit `Tool`, `Class`, `Location`.
- Konfiguration: `CheckInterval` (1), `MinAgeSeconds` (1,5), `MaxTools` (32),
  `AllowedNames`, `Severity`.

### Character

- `Character:OnCharacter(player, character)` legt die Baseline an (`RootSize`, `Scale`,
  Motor6D-C0/C1 und Part0/Part1, Pflichtteile).
- Meldungen: `RootMissing`, `HumanoidMissing`, `PartMissing`, `RootScale`,
  `CharacterScale`, `JointRemoved`, `JointReattached`, `JointModified`, `JointAdded`.
- Konfiguration: `CheckInterval` (1), `MaxSizeFactor` (1,4), `MaxScaleFactor` (1,5),
  `JointTolerance` (0,15), `MaxJoints` (40), `Severity`.

### Pattern

- Nutzt `DetectionManager:GetRecent(limit, userId)` (TryGetService, kein direkter
  Zugriff auf Private-Felder). Zählt nur Detection-Einträge mit `Confidence <=
  MaxConfidence` im Zeitfenster; `Pattern` und `ClientReport` sind ausgeschlossen.
- Meldung: `Reason` entfällt; `Metadata = { WindowSeconds, Violations, Categories, Top }`.
- Konfiguration: `CheckInterval` (5), `WindowSeconds` (90), `Lookback` (200),
  `MinViolations` (4), `MinCategories` (2), `MaxConfidence` (0,6), `ReportInterval` (30),
  `Severity`.

### Instance

- `Instance:Authorize(instance)` — setzt `HeadcraftServerInstance = true` (auch
  `HeadcraftServerOwned` oder `HeadcraftNetworkOwnerAllowed` als Tag/Attribut wirken).
- Meldungen: `Reason = "ClientBodyMover"` (BodyMover/Constraint im Character) und
  `Reason = "ClientPart"` (netzwerkbesessenes, ungesichertes Teil in Spielernähe).
- Überwachte Klassen: `BodyVelocity`, `BodyGyro`, `BodyPosition`, `BodyForce`,
  `BodyAngularVelocity`, `BodyThrust`, `RocketPropulsion`, `LinearVelocity`,
  `AngularVelocity`, `VectorForce`, `AlignPosition`, `AlignOrientation`, `Torque`.
- Konfiguration: `CheckInterval` (1), `MinAgeSeconds` (0,75), `MaxDescendants` (100),
  `MaxParts` (10), `Radius` (25), `MinSpeed` (60), `ReportInterval` (3),
  `MaxTrackedParts` (200), `PruneInterval` (5), `Severity`.

### DetectionManager / RiskManager (C1, hier nur konsumiert)

```lua
DetectionManager:Report(userId, category, severity, confidence, metadata) -> Detection?
DetectionManager:GetRecent(limit?, userId?) -> {Detection}
DetectionManager:GetById(id) -> Detection?
DetectionManager:GetStatus() -> table
DetectionManager:SetExpectedHumanoid(player, props) -> (boolean, string?)
DetectionManager:AllowTool(player, toolName) -> boolean
DetectionManager:WatchRemote(remote, schema, rateLimit) -> (boolean, string?)
DetectionManager:SetWhitelisted(userId, bool) -> (boolean, string?)
DetectionManager:IsWhitelisted(userId) -> boolean
DetectionManager:GetMode() / :SetMode(mode) / :SetEnabled(bool)
RiskManager:Add / :Get / :Set / :Reset / :ScoreFor / :Evaluate / :GetAll
```

Request-Aktionen: `GetDetections`, `GetRiskScores`, `GetWhitelist`, `SetWhitelist`.
Commands nutzen `GetRecent`, `GetById`, `SetWhitelisted`, `IsWhitelisted`, `GetMode`,
`SetMode`, `SetEnabled`, `GetStatus` sowie `RiskManager:Get/Set/Reset`.

## Annahmen

- `Framework.Config.AntiCheat` existiert und enthält (mindestens) `Modules`; fehlende
  Werte werden in `DetectionManager.DEFAULTS` ergänzt. `Modules.<Name>` darf leer sein.
- `ctx.Config.Severity` liefert für jede hier verwendete Kategorie einen Wert; C2 fällt
  sonst auf `High`/`Medium`/`Low` zurück.
- Der Server vergibt Tools über `Tool:Grant`, `DetectionManager:AllowTool`, das Attribut
  `HeadcraftServerTool` oder den gleichnamigen CollectionService-Tag. Server erzeugte
  Physik-Instanzen werden über `Instance:Authorize` oder einen der dokumentierten
  Tags/Attribute freigezeichnet.
- `EventService:Connect("SecurityAlert", fn)` liefert Payloads mit `userId`, `kind` und
  `message` (so wie `RemoteService` sie feuert). Fehlt der Service, wird die Verbindung
  im nächsten Heartbeat erneut versucht.
- `workspace:GetPartBoundsInRadius` und `BasePart:GetNetworkOwner()` sind auf dem Server
  verfügbar; beide Aufrufe sind in `pcall` gekapselt.
- `Detection.Timestamp` ist `workspace:GetServerTimeNow()`; `Pattern` vergleicht mit
  derselben Uhr. `os.clock()` wird nur für Intervalle und Drosselung benutzt.
- Alle sechs C2-Module laden allein (kein `require` von C1-Modulen); optionale Dienste
  werden ausschließlich über `framework:TryGetService` geholt.
- Keine Secrets, kein `loadstring`, kein `require(assetId)`, keine Client-Seiten-Logik.

## Bekannte Grenzen

- Der Heartbeat sampelt alle 0,25 s und verarbeitet pro Tick nur 25 Spieler. Sehr kurze
  Verstöße zwischen zwei Samples können übersehen werden. Eine einzelne Erkennung
  erhöht zunächst nur Confidence und Risikowert; schärfere Aktionen verlangen
  mehrere Verstöße und den Modus `Enforce`.
- Client-Property-Änderungen an `Humanoid` replizieren nicht. `Humanoid`-Manipulation
  wird daher nur aus beobachteter Bewegung abgeleitet (C1-Modul); direkter Beweis ist
  nicht möglich.
- Die Netzwerk-Ownership-Prüfung von `Physics` und `Instance` ist auf einen Radius
  (28 bzw. 25 Studs) und eine maximale Anzahl Teile pro Sample begrenzt. Entfernte
  oder sehr viele Teile werden nicht in dieser Runde geprüft; `GetPartBoundsInRadius`
  unterliegt zusätzlich einem Engine-Limit.
- `Instance` findet keine Instanzen außerhalb des Characters und des Nahbereichs. Es
  werden nur Bewegungsinstanzen erkannt, keine beliebigen vom Client erzeugten Deko-Teile.
- `Tool:Allow` ist namensbasiert: Ein anderes Tool mit demselben Namen ist ebenfalls
  freigegeben. Attribut/Tag-Vergabe ist die genauere Variante.
- `Character` nimmt die Motor6D-Baseline beim Spawn auf. Legitime serverseitige Änderungen
  an C0/C1 nach dem Spawn werden als `JointModified` gemeldet (Confidence 0,5); Admins
  können den Spieler über die Whitelist schützen.
- `Remote:WatchRemote` und `DetectionManager:WatchRemote` dürfen nicht auf demselben
  Remote kombiniert werden, sonst entstehen doppelte Meldungen. Wird `OnServerInvoke`
  nach dem Registrieren von einem anderen System überschrieben, verliert die Überwachung
  ihre Wirkung.
- `Pattern` ist wirkungslos, wenn `DetectionManager` nicht als Service erreichbar ist
  oder dessen Ringpuffer geleert wurde. Es reproduziert keine alten Erkennungen.
- Im Modus `Monitor` erzeugen alle Module nur Meldungen; automatische Aktionen laufen
  ausschließlich im Modus `Enforce` mit `AutomaticActions = true` (RiskManager, C1).
- `luau-analyze` und `selene` sind in dieser Umgebung nicht installiert. Die Dateien
  wurden manuell gelesen und einer mechanischen Prüfung auf ausgeglichene
  `function`/`if`/`for`/`while`/`end`-Blöcke unterzogen; ein echter Compilerlauf fand
  nicht statt.
