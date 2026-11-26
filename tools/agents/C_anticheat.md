PAKET: C_anticheat

Deine Pfade:
- src/ServerScriptService/Headcraft/AntiCheat/**  (DetectionManager, RiskManager, MovementExceptions, DetectionLogger, Detections/*)
- docs/packages/C_anticheat.md

Umfang (CONTRACT §8, §10 Aktionen von Paket C), komplett serverseitig autoritativ:
Detections (je eigene Datei unter Detections/, vom DetectionManager geladen):
 Speed (horizontale Distanz/Zeit vs. erlaubter WalkSpeed + Toleranz), Fly (Zeit in der Luft ohne Boden per Raycast nach unten,
 Y-Geschwindigkeit, Humanoid-State; Schwimmen/Klettern/Sitzen ausgenommen), Noclip (Raycast zwischen letzter und aktueller Position
 gegen CanCollide-Geometrie, ausgenommen Character/ignorierte Tags `HeadcraftNoclipIgnore`), Teleport (Sprung > X Studs in einem Sample
 ohne MovementException), Jump (Infinite Jump: Höhengewinn in der Luft ohne Bodenkontakt; JumpPower/JumpHeight-Manipulation:
 serverseitige Werte vs. erwartete Werte), Humanoid (WalkSpeed/JumpPower/HipHeight/PlatformStand/MaxHealth/Health-Regeneration:
 Server merkt sich erwartete Werte, die Spielentwickler über API `DetectionManager:SetExpectedHumanoid(player, props)` ändern;
 Abweichung der physikalisch beobachteten Bewegung zählt, da Client-Property-Änderungen nicht replizieren!), Physics (unerwartete
 AssemblyLinearVelocity/AngularVelocity, Fling-Erkennung, Network-Ownership-Missbrauch an ungesicherten Parts), Remote
 (API `DetectionManager:WatchRemote(remote, schema, rateLimit)` für Spiel-Remotes + Meldungen von RemoteService über
 `Report(..., "RemoteAbuse"/"InvalidRemoteArguments", ...)`), Tool (Tools im Character/Backpack, die nicht vom Server
 vergeben wurden: Server tagt vergebene Tools, `DetectionManager:AllowTool(player, toolName)`), Character (fehlende/umbenannte
 Teile, Root gelöscht, ungewöhnliche Größe/Scale, Motor6D-Manipulation), Pattern (statistische Auffälligkeit über Zeit:
 Häufung kleiner Verstöße), Instance (serverseitig beobachtbare, von Clients erzeugte Instanzen in Character/Workspace – z. B.
 BodyMovers/LinearVelocity/VectorForce/AlignPosition im Character, die der Server nicht erzeugt hat).
Robustheit gegen False Positives:
 - Sampling über einen zentralen Heartbeat (Akkumulator, z. B. alle 0.25 s, Spieler in Batches), keine Loops pro Spieler.
 - Ping-Toleranz (player:GetNetworkPing()), Spawn-/Respawn-Grace (3 s), Sitzen/Fahrzeuge (Humanoid.SeatPart → Vehicle-Ausnahme),
   Knockback/Launch-Pads über MovementExceptions, Physik-Zustände (Ragdoll/FallingDown/Physics) toleriert,
   Plattformen: Bewegung relativ zum Boden-Part (AssemblyLinearVelocity des Bodens abziehen).
 - Mehrere Verstöße in kurzer Zeit nötig für höhere Severity; Confidence wächst mit Wiederholung.
 - Bei Verstößen im Monitor-Modus nur Report; im Enforce-Modus optional sanfte Korrektur (Rückversetzen an letzte gültige Position)
   – konfigurierbar `AntiCheat.Modules.<Name>.Correct`.
MovementExceptions: Grant/Teleport/IsExempt(player, kind?) + Attribut `HeadcraftMovementException` am Character.
RiskManager: Risk-Score je Detection = Basis(Severity) * Confidence; Zerfall pro Minute (Config), Schwellwerte → Actions
 (Log/NotifyAdmin/Warn/Kick/TempBan/Ban) über Moderation-Services via TryGetService, Quelle "AntiCheat", nur wenn
 DetectionMode=="Enforce" und AutomaticActions==true; Cooldown pro Aktion; Whitelist schützt.
DetectionLogger: Ringpuffer + framework.Log Kategorie "Security", EventService "Detection", Push `Detection` an
 AntiCheat.ViewDetections-Spieler, Upload über SyncManager (TryGetService("SyncManager"):QueueDetection(d)).
 Drosselung: gleiche Kategorie/Spieler max. 1 Event pro 2 s an UI/Backend (zusammenfassen mit Zähler).
ClientReport: `RemoteService:OnClientReport` – Client-Indizien (z. B. ungewöhnliche CoreGui-Kinder) nur mit Confidence ≤ 0.3, nie Strafe allein.
Konfigurierbare Defaults: Lies `framework.Config.AntiCheat` und ergänze fehlende Werte mit eigenen Defaults (in DetectionManager
 als `DEFAULTS` dokumentiert, Thresholds, Modules mit Enabled/Tolerances).
Request-Aktionen: GetDetections, GetRiskScores, GetWhitelist, SetWhitelist.
Commands-Paket ruft u. a. auf: DetectionManager:GetRecent, :GetById, :SetWhitelisted, :IsWhitelisted, :GetMode/:SetMode(mode),
 :SetEnabled(bool), :GetStatus(); RiskManager:Get/Set/Reset. Diese Funktionen müssen existieren.
