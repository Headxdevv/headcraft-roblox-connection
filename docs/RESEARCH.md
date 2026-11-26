# Headcraft Roblox Connection – Recherche der Ausgangssysteme

Stand: 26.11.2026
Paket: E_research
Zweck: Analyse der Systeme, deren Konzepte als Inspiration für Headcraft dienen, inklusive
Lizenzbewertung und Zuordnung der übernommenen **Konzepte** (nicht des Codes) zu Headcraft.

---

## 1. Methode und Quellenlage

Alle harten Metadaten (Lizenz, Sterne, Forks, letzter Commit, Releases) wurden über die
GitHub-REST-API (`api.github.com`) am 26.11.2026 abgerufen, nicht aus HTML-Seiten abgeleitet.
Architektur-Aussagen stammen aus dem jeweils gelesenen Quelltext des Repositories
(Lese-Zugriff über die GitHub-Contents-/Raw-Endpunkte); sie sind keine Vermutungen über
Verhalten, das nicht im Code steht.

Grundsätze dieser Recherche:

- Es wird **kein Code** aus Cmdr, BitAntiCheat, Adonis, Kohl's Admin oder HD Admin
  übernommen. Untersucht werden Architektur, Datenmodell und Schnittstellenideen.
- Wo eine Aussage nicht belegbar war, steht ausdrücklich „nicht verifiziert“.
- Zahlen (Sterne, Forks) sind Momentaufnahmen vom 26.11.2026 und dienen nur der Einordnung
  von Verbreitung und Wartungsintensität, nicht als Qualitätsmaß.

### 1.1 Abweichung von der Aufgabenstellung

Die Aufgabe nennt `https://github.com/BitdancerStudios/BitAntiCheat`. Dieses Repository
existiert nicht: der Aufruf liefert HTTP 404, ebenso `https://api.github.com/users/BitdancerStudios`.
Es gibt kein Konto dieses Namens. Die Suche nach „BitAntiCheat“ auf GitHub liefert genau
einen Treffer: `Madonox/BitAntiCheat` mit der Beschreibung „BitAntiCheat (V2) is a
general-purpose Roblox anticheat.“ Dieser Treffer wurde als das gemeinte System behandelt.
Ob `Madonox/BitAntiCheat` tatsächlich die in der Aufgabe gemeinte Codebasis ist, lässt sich
nicht abschließend belegen – der Name und die Selbstbezeichnung „V2“ passen, ein Fork- oder
Herkunftsnachweis zu „BitdancerStudios“ existiert im Repository nicht. Das ist der einzige
Punkt, an dem diese Recherche auf einer Annahme steht; er ist in §9 aufgeführt.

### 1.2 Nicht gefundene Systeme

„Basic Admin Essentials“ wurde gesucht, aber kein passendes öffentliches Repository gefunden
(0 Treffer mit belastbarer Zuordnung). Die geforderten drei Vergleichssysteme sind daher
Adonis, Kohl's Admin und HD Admin. Zusammen mit den beiden Ausgangssystemen Cmdr und
BitAntiCheat wurden fünf Systeme untersucht.

---

## 2. Übersicht: Erreichbarkeit, Lizenz, Wartung

| System | Repository | Erreichbar | Lizenz (SPDX) | Letzter Commit | Letztes Release | Aktivität |
|---|---|---|---|---|---|---|
| Cmdr | `evaera/Cmdr` | ja | `MIT` | `ba4f0ff`, 2026-10-10 | `v1.13.1`, 2026-09-30 | aktiv gepflegt |
| BitAntiCheat | `Madonox/BitAntiCheat` | ja | **keine Lizenzdatei** (`null`) | `f7fbfa4`, 2025-10-25 | kein Release | 4 Commits gesamt, faktisch eingefroren |
| Adonis | `Epix-Incorporated/Adonis` | ja | `MIT` | `8c3b5f6`, 2026-11-20 | `v286`, 2026-11-14 | sehr aktiv, Release-Kadenz ~1/Monat |
| Kohl's Admin | `kohls-admin/kohls-admin` | ja | `MIT` | `a183475`, 2026-11-23 | `v0.20.0`, 2026-11-21 | aktiv, Vor-1.0 |
| HD Admin | `nanoblox/hd-admin` | ja | **`NOASSERTION`** – HD Admin Source-Available License 1.0 (August 2026) | `b1505c4`, 2026-09-24 | kein Git-Release | aktiv, aber Lizenz restriktiv |

Zusätzliche Kennzahlen (26.11.2026):

| System | Sterne | Forks | Erstellt am | Archiviert |
|---|---|---|---|---|
| Cmdr | 553 | 157 | 2018-05-29 | nein |
| BitAntiCheat | 2 | 0 | 2025-10-11 | nein |
| Adonis | 519 | 243 | 2016-04-03 | nein |
| Kohl's Admin | 53 | 53 | 2024-07-04 | nein |
| HD Admin | 84 | 35 | 2020-04-11 | nein |

Anmerkung zu Cmdr: `pushed_at` des Repositories ist 2026-11-26, der jüngste Commit auf dem
Standardbranch `master` ist jedoch `ba4f0ff` vom 2026-10-10. Der jüngere Push betrifft
folglich einen anderen Branch; für die Wartungsbewertung wurde der Standardbranch herangezogen.

---

## 3. Cmdr (`evaera/Cmdr`)

### 3.1 Kennzahlen und Lizenz

- Lizenz: MIT, Datei `LICENSE`, Copyright-Zeile „Copyright (c) 2018 Eryn L. K.“
- Standardbranch: `master`
- Letztes Release: `v1.13.1` (2026-09-30), davor `v1.13.0` (2026-09-03)
- Beschreibung: „Extensible command console for Roblox developers“
- Reifegrad: acht Jahre Entwicklung, breite Nutzung (553 Sterne, 157 Forks), dokumentierte
  Typ- und Permission-Erweiterung, eigenes Docs-Verzeichnis im Repository.

### 3.2 Architektur

Cmdr ist in zwei Ladepfade geteilt, die sich gemeinsame Module teilen:

```
Cmdr/                 – serverseitig (Ladepunkt, BuiltInTypes, Registry-Instanziierung)
CmdrClient/           – clientseitig (Interface, Dispatcher, gemeinsame Klassen)
  Shared/Registry, Dispatcher, Command, Argument, Util
  CmdrInterface/AutoComplete, Window, CreateGui
```

Kernbausteine:

- **Registry** – zentrale Ablage für Typen, Commands und Gruppen. Commands werden mit
  Metadaten registriert (Name, Aliase, Gruppe, Beschreibung, Argumentliste) und über eine
  Map plus Alias-Index aufgelöst.
- **Command / Argument** – objektorientierte Hüllen. Ein `Command` kennt seine
  Argumentdefinitionen und führt die Parse-Kette aus; ein `Argument` hält Typ, Name,
  Pflicht-/Optionalstatus und optionalen Standardwert.
- **Typsystem** – ein Typ ist eine Tabelle mit `Transform`, `Validate`, `Parse` und optional
  `Default`, `Autocomplete`, `ArgumentOperatorAliases`. Registrierung erfolgt über
  `registry:RegisterType(name, tbl)` innerhalb einer Funktion, die die Registry erhält –
  dadurch bleiben Typdefinitionen testbar und ohne globalen Zustand.
- **Argument-Operatoren** – Cmdr löst Kurzformen wie `me` (`.`) und `all` (`*`) bereits auf
  Typebene auf, bevor der eigentliche Parser den Wert sieht. Weitere Aliase sind pro Typ
  definierbar (`others` = `**`, `random` = `?`).
- **Dispatcher** – nimmt den Rohtext, trennt Command und Argumente, führt pro Argument die
  Typ-Parse-Funktion aus und baut die Fehlermeldung, wenn ein Argument nicht validiert.
- **Autocomplete** – speist sich aus zwei Quellen: Command-/Alias-Namen aus der Registry und
  die `Autocomplete`-Funktion des jeweiligen Argumenttyps. Der Client fragt damit
  kontextabhängig (welches Argument ist gerade dran) Vorschläge ab.
- **Interface** – eigenständige GUI (Fenster, Autocomplete-Popup, Ausgabehistorie), die über
  `CreateGui` aufgebaut wird. Die GUI ist kein Pflichtteil: Cmdr funktioniert auch rein
  serverseitig bzw. über eine eigene Oberfläche.
- **Permissions** – es gibt kein eingebautes Rollenmodell. Statt dessen existiert ein
  `BeforeRun`-Hook pro Command. Ohne konfigurierten Hook blockiert Cmdr die Ausführung
  außerhalb von Studio mit der Meldung „Command blocked for security as no BeforeRun hook is
  configured.“ Hooks laufen client- und serverseitig; verbindlich ist der Server-Hook, weil
  der Client beliebig manipuliert werden kann.
- **History** – die Command-Historie wird über
  `TeleportService:GetTeleportSetting("CMDR_COMMAND_HISTORY")` gehalten, also über eine
  Roblox-eigene, teleportübergreifende Ablage statt über einen DataStore.

### 3.3 Stärken

- Sauberes, erweiterbares Typsystem mit klarer Trennung von `Parse` (Rohtext → Wert) und
  `Validate` (Wert → gültig?) sowie `Transform` (Wert → Anzeige-/Nutzform).
- Argument-Operatoren (`me`, `all`, `others`, `random`) auf Typebene – dadurch erben alle
  Commands, die einen Spielertyp nutzen, die Kurzformen automatisch.
- Autocomplete ist Teil des Typvertrags, nicht der GUI. Ein neuer Typ liefert Vorschläge
  mit, ohne dass die Oberfläche angepasst werden muss.
- Permission-Entscheidung liegt bewusst beim Integrator (`BeforeRun`), nicht im Framework –
  das erzwingt eine explizite Entscheidung statt eines stillen Defaults.
- Fail-closed-Default: ohne Hook wird geblockt, nicht erlaubt.

### 3.4 Schwächen

- Kein Rollen-/Vererbungsmodell. Wer Permissions braucht, baut sie selbst; jede Integration
  sieht anders aus, Vergleichbarkeit und Auditierbarkeit leiden.
- Die Trennung Server/Client ist über zwei Wurzelordner gelöst, was bei Rojo-Projekten
  zusätzliche Pflege bedeutet.
- Die Command-Historie über ein Teleport-Setting ist elegant, aber an Teleport gebunden und
  nicht persistierend über Sessions hinweg.
- Die GUI ist eng an das mitgelieferte Interface gekoppelt; ein vollständig eigener
  UI-Aufbau bedeutet, die Interface-Schicht zu umgehen und den Dispatcher direkt zu nutzen.

### 3.5 Was davon für Headcraft taugt

Das Typsystem (Vertrag aus `Parse`/`Suggest` je Typ, Registry-basierte Erweiterung), die
Argument-Operatoren als Typebene und das fail-closed-Prinzip bei Permissions. Headcraft
übernimmt diese Konzepte, ergänzt aber ein eigenes Rollenmodell mit Vererbung und
Prioritätsvergleich (§7).

---

## 4. BitAntiCheat (`Madonox/BitAntiCheat`)

### 4.1 Kennzahlen und Lizenz

- **Keine Lizenz.** GitHub meldet `license: null`; im Wurzelverzeichnis existiert keine
  `LICENSE`-Datei. Damit gilt rechtlich „alle Rechte vorbehalten“ – es ist keinerlei Nutzung,
  Veränderung oder Weitergabe gestattet, auch nicht in Teilen. Das ist der wichtigste Befund
  dieser Recherche und wird in §8 ausgeführt.
- 4 Commits insgesamt, alle am 2025-10-11 und 2025-10-25; Commit-Titel u. a. „release 1.0“
  und „fix test logic“. Keine Releases, keine Tags.
- 2 Sterne, 0 Forks. Das System ist praktisch unbeachtet und nicht erprobt.

### 4.2 Architektur

```
src/server/BitAntiCheat/
  init.luau            – Einstiegspunkt, lädt Checks dynamisch aus script.Checks
  BitPlayer.luau       – Pro-Spieler-Zustand und Zustandsmaschine
  Patch.luau           – Hook-System (PatchFunction)
  Checks/VelocityCheck.luau
  Checks/StateCheck.luau
src/server/BitAntiCheat/Client.client.luau – Client-Gegenstück
```

Ablauf:

- `init.luau` liest die Kinder von `script.Checks`, lädt jedes als Modul und registriert es.
  Anschließend werden Registry und Instanz eingefroren (`table.freeze` bzw. äquivalent), damit
  nachträgliche Manipulation zur Laufzeit nicht greift.
- `BitPlayer` hält pro Spieler den letzten bekannten Zustand (Position, Velocity, HumanoidState)
  und entscheidet anhand dessen, ob eine Abweichung plausibel ist. Die Prüfungen laufen
  zustandsabhängig, nicht global.
- `VelocityCheck` vergleicht die horizontale Geschwindigkeit
  `(AssemblyLinearVelocity * Vector3.new(1,0,1)).Magnitude` gegen `WalkSpeed * 1.02` – nur in
  den Zuständen `Running`, `RunningNoPhysics`, `StrafingNoPhysics`, `Swimming`, `Freefall`.
  Bei Überschreitung wird die Velocity auf 0 gesetzt und die Figur auf
  `memory.lastPosition` zurückgesetzt.
- `StateCheck` erkennt `Climbing` ohne `TrussPart`/Leiter in Reichweite sowie `Seated` ohne
  tatsächlichen `Seat`. Die Umgebung wird über `workspace:GetPartBoundsInRadius` mit
  `OverlapParams` geprüft. Die Strafe ist `PlatformStand` plus 180°-Drehung – eine
  „Verwirrungs“-Strafe, kein Kick.
- Beide Checks zählen auf ein Strike-System: `strikesNeeded` (Standard 10) erreicht → Kick.
- `Patch.PatchFunction` erlaubt das Verketten von Hooks über `+=`/`-=`, also mehrere
  unabhängige Erweiterungen an derselben Funktion.
- Der Client (`Client.client.luau`) betreibt Anti-Tamper: `debug.info`-Prüfungen,
  Vergleich von `CFunction`-Referenzen, ein `CollectionService`-Tag `BACTag0x0` als
  Kennzeichen, `script.Name = "\0"` gegen naive Suchen. Bei erkanntem Eingriff läuft eine
  Selbstzerstörungsroutine, die in einer Schleife `Instance.new("BloomEffect", workspace)`
  erzeugt (im Code als „Pipebomb“ bezeichnet).

### 4.3 Stärken

- Zustandsabhängige Prüfung statt reiner Schwellwertvergleich: eine Geschwindigkeitsprüfung
  im Zustand `Freefall` bedeutet etwas anderes als im Zustand `Running`. Das ist konzeptionell
  richtig und vermeidet viele Falschpositive.
- Strike-System mit Eskalation statt Sofort-Kick: einzelne Ausreißer (Latenz, Physikglitch)
  führen nicht sofort zur Entfernung.
- `Patch.PatchFunction` als Hook-Kette ist ein sauberes Erweiterungsmuster für ein System,
  das ursprünglich nur zwei Checks hatte.
- Einfrieren der Registry nach dem Laden verhindert nachträgliche Manipulation von außen.

### 4.4 Schwächen

- **Keine Lizenz** – das schließt jede Nutzung aus, auch als Vorlage für kopierten Code.
- Nur zwei Checks. Kein Flug-, Noclip-, Teleport-, Remote- oder Tool-Check; für ein
  produktives Anti-Cheat deutlich zu wenig.
- Der Client-Anti-Tamper ist aggressiv und fragwürdig: das Erzeugen von `BloomEffect`-
  Instanzen in einer Schleife im `workspace` ist ein Performance-Risiko und kann bei
  Falschpositiv das Spiel für den Spieler unbrauchbar machen. `script.Name = "\0"` bricht
  Werkzeuge, die auf Namen angewiesen sind.
- Die Prüfungen sind pro Spieler organisiert; bei vielen Spielern entsteht eine Vielzahl
  paralleler Aktualisierungen ohne gemeinsamen Takt.
- Die Rückführung auf `lastPosition` bei Geschwindigkeitsüberschreitung ist hart und kann bei
  legitimen Physikinteraktionen (Fahrzeuge, Konveyoren, Explosionen) sichtbar stören – es
  fehlt ein Ausnahmemechanismus.
- Keine Tests im Repository, keine Releases, keine Dokumentation über die README hinaus.
  „fix test logic“ als Commit-Titel deutet auf Testcode hin, der nicht im Repository liegt –
  **nicht verifiziert**, welche Tests gemeint sind.

### 4.5 Was davon für Headcraft taugt

Die zustandsabhängige Bewertung (eine Bewegung ist nur im passenden HumanoidState verdächtig),
das Strike-/Eskalationsprinzip und die Hook-Kette als Erweiterungspunkt. Ausdrücklich **nicht**
übernommen: der Client-Selbstzerstörungsmechanismus, das Umbenennen von Skripten und die harte
Positionsrückführung ohne Ausnahmen. Headcraft ersetzt Letzteres durch
`MovementExceptions` (§7).

---

## 5. Vergleichssysteme

### 5.1 Adonis (`Epix-Incorporated/Adonis`)

**Lizenz:** MIT, Copyright-Zeile nennt „2016-2026 Sceleratis … Epix Incorporated, and the
Adonis Community“. Sehr aktive Pflege (Release `v286` am 2026-11-14, letzter Commit
2026-11-20, 519 Sterne, 243 Forks, seit 2016).

**Architektur:**

```
Loader/                        – Bootstrap in das Spiel
MainModule/
  Shared/                      – von Client und Server genutzt
  Client/                      – Client-Oberfläche und Client-Logik
  Server/
    Core/                      – Admin, Anti, ChatTransport, Commands, Core, Functions,
                                 HTTP, Logs, Process, Remote, Variables
    Commands/                  – Command-Definitionen
    Plugins/                   – Erweiterungen
    Dependencies/              – externe Module
```

**Rollenmodell:** numerische Levels. Prüfungen laufen der Form
`Admin.GetLevel(plr) >= Settings.Ranks.Moderators.Level` – also ein flacher Vergleich, keine
Vererbung. Ränge und Rechte werden in `Settings` gepflegt.

**Anti-Cheat (`Core/Anti.luau`):** ein Client-Check-Loop mit 30-Sekunden-Intervall und
`ClientTimeoutLimit` 300. Bei Erkennung sind die Aktionen Kick, Kill, Crash und Log
konfigurierbar. Studio ist ausgenommen. Das ist ein Heartbeat-/Timeout-Modell, kein
Bewegungs-Anti-Cheat: es prüft, ob der Client noch antwortet und ob der erwartete Client-Code
läuft, nicht ob die Spielfigur sich regelkonform bewegt.

**Bemerkenswerte Details:** `Settings.DataStoreKey` muss vom Betreiber auf einen zufälligen
Wert gesetzt werden; `DebugMode` ist in Release-Snapshots standardmäßig aktiv. Beides sind
Betriebsrisiken, die Headcraft vermeidet (Konfiguration über ServerConfig, Debug standardmäßig
aus).

**Stärken:** ausgereift, riesiger Command-Umfang, echte Plugin-Schnittstelle, lange
Betriebserfahrung, MIT-Lizenz erlaubt Studium und Wiederverwendung mit Copyright-Hinweis.

**Schwächen:** flaches Rangmodell ohne Vererbung; sehr großer, historisch gewachsener Code-
Bestand; das Anti-Cheat ist im Kern eine Client-Liveness-Prüfung und ersetzt keine
serverseitige Bewegungsvalidierung.

**Taugt für Headcraft:** die Trennung von `Core`/`Commands`/`Plugins`, die Idee eines
einzelnen Client-Check-Heartbeats mit Timeout, und die Erkenntnis, dass ein Rangvergleich
allein („Level ≥ X“) für Zielschutz nicht reicht – Headcraft braucht `CanTarget` mit strikt
höherer Priorität (§7).

### 5.2 Kohl's Admin (`kohls-admin/kohls-admin`)

**Lizenz:** MIT. 53 Sterne, 53 Forks, Release `v0.20.0` am 2026-11-21, letzter Commit
2026-11-23. Versionierung vor 1.0, also noch in Entwicklung.

**Architektur:** basiert auf Flux und Z (zwei verbreitete Roblox-Bibliotheken für
reaktiven Zustand bzw. UI). Aufbau:

```
src/Client/    – Oberfläche
src/Server/    – Logik
src/Shared/    – Auth, Registry, Type, Hook, Chat
src/Shared/DefaultTypes/  – mitgelieferte Argumenttypen
```

`Shared/Type.luau` definiert `ArgumentType` und `CommandDefinition` als Typen – also ein
explizit typisiertes Command-Modell, ähnlich Cmdr, aber mit Luau-Typen statt reiner Tabellen.

**Rollenmodell:** mehrere Quellen pro Spieler – UserId, Group-Rank, GamePass, Asset,
Subscription – mit Cross-Server-Synchronisation über DataStore. Zielauswahl über Präfixe:
`@role`, `%team`, `$friends`.

**Stärken:** das reichhaltigste Rollenmodell der untersuchten Systeme (mehrere
Berechtigungsquellen, die sich ergänzen statt sich auszuschließen); typisierte
Command-Definitionen; explizite Hook-Schicht; Zielauswahl über semantische Präfixe statt nur
Namenssuche.

**Schwächen:** Vor-1.0, API-Änderungen zu erwarten; Abhängigkeit von Flux und Z erhöht die
Einstiegshürde und den Fremdcode-Anteil; Cross-Server-Sync über DataStore bringt
Konsistenz- und Budgetfragen mit.

**Taugt für Headcraft:** die Mehrquellen-Idee bei Rollen (UserId, Gruppe, individuelle
Grants) und die semantischen Zielpräfixe. Headcraft setzt beides um, aber ohne externe
Bibliotheken und mit eigener Prioritätslogik: Revoke > Grant > Rolle > Gruppenrang.

### 5.3 HD Admin (`nanoblox/hd-admin`)

**Lizenz:** GitHub meldet `NOASSERTION`, Datei `LICENSE.md` enthält die **HD Admin
Source-Available License 1.0 (August 2026)**. Das ist **keine** Open-Source-Lizenz. Sie
gestattet das Lesen des Quelltextes, verbietet aber die Weiterverbreitung und die Nutzung des
Kerncodes in anderen Produkten. 84 Sterne, 35 Forks, letzter Commit 2026-09-24, kein
Git-Release (Auslieferung erfolgt über das Roblox-Modell, nicht über GitHub-Releases).

**Funktionsumfang laut README:** über 200 Commands, Rollen, Dashboard, und die Aussage
„Every command is a typed Luau module“. Öffentliche APIs: `ServerAPI`, `ClientAPI`,
`CommandAPI`.

**Stärken:** der größte Command-Umfang der untersuchten Systeme; konsistent typisierte
Commands; klare Trennung von Server- und Client-API; ausgereifte Oberfläche.

**Schwächen:** die Lizenz ist für Wiederverwendung ein Ausschlusskriterium (siehe §8); der
Code ist nicht öffentlich entwickelbar, Pull Requests sind nur im Rahmen der Lizenz möglich;
die Dokumentation liegt überwiegend außerhalb des Repositories (hdadmin.com), was die
Nachvollziehbarkeit erschwert. Die Seite `hdadmin.com/custom-commands/` ist
JavaScript-gerendert und liefert beim direkten Abruf kein verwertbares Markup – die dort
beschriebenen Command-Felder konnten daher **nicht verifiziert** werden.

**Taugt für Headcraft:** ausschließlich als konzeptioneller Vergleich – Command-Umfang,
Typisierung, API-Dreiteilung. Kein Code, keine Textübernahme.

---

## 6. Querschnittsvergleich

| Merkmal | Cmdr | BitAntiCheat | Adonis | Kohl's Admin | HD Admin |
|---|---|---|---|---|---|
| Lizenz | MIT | keine | MIT | MIT | Source-Available |
| Command-Typsystem | ja, erweiterbar | nein | ja, einfach | ja, typisiert | laut README ja, nicht geprüft |
| Autocomplete | ja, im Typvertrag | nein | ja | ja | nicht verifiziert |
| Rollenvererbung | nein (Hooks) | nein | nein (flach) | teilweise (Mehrquellen) | laut README ja, nicht geprüft |
| Serverseitige Bewegungsprüfung | nein | ja, zustandsbasiert | nein (Client-Liveness) | nein | nicht verifiziert |
| Movement-Ausnahmen | nein | nein | nein | nein | nicht verifiziert |
| Risk-Scoring | nein | Strikes (Zähler) | nein | nein | nicht verifiziert |
| Remote-Validierung | teilweise (Parse) | nein | teilweise | teilweise | nicht verifiziert |
| Persistenz | Teleport-Setting | keine | DataStore | DataStore | DataStore (vermutet) |
| Reifegrad | hoch | sehr niedrig | sehr hoch | mittel | hoch |

„nicht verifiziert“ bedeutet: im gelesenen Quelltext nicht belegt, keine belastbare Aussage
möglich.

---

## 7. Konzept → Quelle → Headcraft-Umsetzung

Alle Einträge sind **eigene Implementierungen**. Die Spalte „Quelle“ nennt, wo das Konzept
beobachtet wurde, nicht woher Code stammt.

| Konzept | Quelle | Headcraft-Umsetzung (eigene Implementierung) |
|---|---|---|
| **Command-Typsystem** | Cmdr (`Parse`/`Validate`/`Transform`, Registry-Registrierung); Kohl's Admin (`ArgumentType`-Typen) | `Commands/TypeRegistry.luau`: Typen sind Tabellen mit `Parse(raw, context) -> (ok, value\|err)` und `Suggest(partial, context) -> {Suggestion}`. Registrierung über `TypeRegistry:Register(name, definition)`, Nachschlag über `TypeRegistry:Get(name)` (case-insensitiv). Mitgeliefert: `string, number, integer, boolean, player, players, duration, rank, permission, command, detectionId`. Anders als Cmdr ist `Validate` nicht separat – die Prüfung steckt in `Parse`, weil jeder Typ genau eine Fehlerstelle haben soll. |
| **Autocomplete** | Cmdr (Autocomplete als Teil des Typvertrags, kontextabhängig pro Argument) | `TypeRegistry`-Typen liefern `Suggest` selbst; der Client erhält Vorschläge über `Remotes.Autocomplete` (`(text) -> {suggestions: {Suggestion}}`), serverseitig geraten durch `RemoteService:OnAutocomplete`, Rate-Limit 20/5 s. Der Server weiß, welches Argument an welcher Position steht, und fragt nur den zuständigen Typ – der Client sieht nie die gesamte Registry. |
| **Permission-Vererbung** | HD Admin (Rollen mit Vererbung); Kohl's Admin (Mehrquellen); Adonis (flacher Level-Vergleich als Gegenbeispiel) | `Core/PermissionService.luau`: Rollen `{Name, Priority, Inherits?, Permissions, Color}` mit Auflösung über `Inherits`; Quellen in Priorität Backend-Sync > DataStore (`Headcraft_Ranks`) > `Configuration/Ranks.luau`; individuelle Grants/Revokes pro UserId mit Regel **Revoke > Grant > Rolle**. Wildcards `Player.*` und `*` werden beim Auflösen expandiert. `CanTarget` verlangt **strikt** höhere Priorität – das ist die Lücke, die der flache Adonis-Vergleich offenlässt. |
| **Serverseitige Bewegungsprüfung** | BitAntiCheat (zustandsabhängig: `VelocityCheck` nur in bestimmten HumanoidStates, `StateCheck` für Climbing/Seated) | `AntiCheat/Detections/*`: Module als Tabellen `{Name, Category, Init(ctx), OnHeartbeat?(dt), OnCharacter?, OnRemote?}`. Ein **zentraler Heartbeat** mit Sampling-Intervall 0.25 s prüft alle Spieler – kein Loop pro Spieler (bewusste Abkehr von BitAntiCheats Pro-Spieler-Struktur). Zustandsabhängigkeit wird übernommen: eine Geschwindigkeitsprüfung greift nur in Zuständen, in denen sie sinnvoll ist. Server ist autoritativ; `ClientReport` ist nur Indiz mit `Confidence ≤ 0.3`. |
| **Movement-Ausnahmen** | keine der untersuchten Quellen hat das – Lücke in allen fünf Systemen | `AntiCheat/MovementExceptions.luau`: `Grant(player, kind, seconds, data?)` mit `kind ∈ {Teleport, Launch, Vehicle, Knockback, Custom}`, Dauer begrenzt auf ≤ 120 s, Ablauf über `os.clock()`. Zusätzlich als Attribut `HeadcraftMovementException` (Zahl = Ablaufzeitpunkt) am Character, damit Spielcode ohne Service-Zugriff eine Ausnahme setzen kann. `Teleport(player, cframe)` setzt eine 2-Sekunden-Ausnahme und verschiebt die Figur – legitimer Teleport ohne Fehlalarm. Einträge werden bei `PlayerRemoving` verworfen. |
| **Risk-Scoring** | BitAntiCheat (Strike-Zähler mit `strikesNeeded`); kein System hat ein verfallendes Score-Modell | `AntiCheat/RiskManager.luau`: `Add/Get/Reset/Set`, Score 0…10000, **Verfall über Zeit** (`RiskDecayPerMinute`, Standard 2). Gewichtung je Severity (`Information 1, Low 3, Medium 8, High 18, Critical 40`) mal Confidence. Aktionen werden nach Schwellwert in fester Reihenfolge geprüft (Ban → TempBan → Kick → Warn → NotifyAdmin → Log) und nur ausgeführt, wenn `DetectionMode == "Enforce"` **und** `AutomaticActions == true`. Jede Aktion hat einen Cooldown (5…3600 s), damit ein Ausreißer nicht mehrfach straft. |
| **Remote-Validierung** | Cmdr (Parse vor Ausführung); Adonis/Kohl's (teilweise); keine Quelle prüft Größe und Rate zentral | `Core/RemoteService.luau`: jeder Remote-Eingang prüft Typen aller Argumente, Größenlimits (Strings ≤ 500 Zeichen, Tabellen ≤ 50 Einträge, Tiefe ≤ 3) und ein Rate-Limit pro Spieler (Command 10/10 s, Request 30/10 s, Autocomplete 20/5 s, ClientReport 20/10 s). Verstöße lösen `SecurityAlert` aus und werden als Remote-Missbrauch an `DetectionManager:Report(...)` gemeldet (über `TryGetService`, damit das Paket auch ohne Anti-Cheat lädt). Permissions werden **serverseitig vor** dem Handler geprüft, nie im Client. |

### 7.1 Bewusst nicht übernommene Konzepte

| Konzept | Quelle | Grund der Ablehnung |
|---|---|---|
| Client-Selbstzerstörung („Pipebomb“, `BloomEffect`-Schleife) | BitAntiCheat | Performance-Risiko im `workspace`, trifft bei Falschpositiv den falschen Spieler, kein Sicherheitsgewinn |
| Umbenennen von Skripten (`script.Name = "\0"`) | BitAntiCheat | bricht Debugging und Werkzeuge, ohne echten Schutz |
| Harte Positionsrückführung ohne Ausnahme | BitAntiCheat | erzeugt Fehlalarme bei Fahrzeugen, Konveyoren, Explosionen – ersetzt durch `MovementExceptions` |
| Flacher Rangvergleich (`Level >= X`) | Adonis | erlaubt Zielangriffe auf Gleichrangige – ersetzt durch `CanTarget` mit strikter Priorität |
| Debug-Modus standardmäßig an | Adonis | Informationsleck im Betrieb |
| Command-Historie über Teleport-Setting | Cmdr | an Teleport gebunden, nicht sessionsübergreifend – Headcraft nutzt Ringpuffer plus Backend-Sync |

---

## 8. Lizenzbewertung

**Grundsatz: Aus keinem der untersuchten Projekte wird Code übernommen.** Die folgenden
Aussagen beschreiben, was bei einer Übernahme zu beachten *wäre* – sie sind keine
Handlungsanweisung, sondern die Begründung, warum Headcraft eigenständig implementiert.

### 8.1 MIT (Cmdr, Adonis, Kohl's Admin)

MIT ist die freizügigste der gängigen Lizenzen. Bei einer Übernahme wäre zwingend:

- die Copyright-Zeile und der Lizenztext vollständig mitzuführen (bei Cmdr:
  „Copyright (c) 2018 Eryn L. K.“; bei Adonis: die im `LICENSE` genannte Zeile für
  2016–2026; bei Kohl's Admin die dortige Copyright-Zeile),
- der Hinweis, dass der Code verändert wurde, falls das der Fall ist,
- keine Nutzung der Namen der Urheber zur Bewerbung des eigenen Produkts ohne Erlaubnis.

MIT verlangt **keine** Offenlegung des eigenen Quelltextes. Für Headcraft bedeutet das: Selbst
bei einer Übernahme bliebe der eigene Code geschlossen – aber die Kennzeichnungspflicht in
Dokumentation und Quelltext wäre nicht optional. Da Headcraft ohnehin eigenständig
implementiert, entfällt der Punkt; die Copyright-Hinweise der Vorbilder erscheinen nicht im
Projekt, weil kein Material übernommen wurde.

### 8.2 Apache-2.0

Im Untersuchungsset nicht vertreten. Relevant für die Bewertung, weil Apache-2.0 – anders als
MIT – eine ausdrückliche Patentlizenz, eine Änderungskennzeichnungspflicht und die Pflicht zur
Mitlieferung der `NOTICE`-Datei enthält. Wer Apache-2.0-Code übernimmt, muss zusätzlich
darauf achten, dass keine `NOTICE`-Inhalte verloren gehen. Für Headcraft derzeit ohne
Auswirkung.

### 8.3 GPL / AGPL

Im Untersuchungsset nicht vertreten. Wichtig für die Entscheidung: GPL-Code in ein Roblox-
Projekt zu übernehmen, würde bei Weitergabe des Spiels die Offenlegung des abgeleiteten Werks
auslösen. Bei Roblox ist „Weitergabe“ bereits das Veröffentlichen des Spiels auf der Plattform,
also ein sehr realer Fall. Headcraft verwendet deshalb bewusst keine GPL-Bausteine.

### 8.4 Keine Lizenz (BitAntiCheat)

Ohne Lizenzdatei gilt urheberrechtlich „alle Rechte vorbehalten“: Es besteht **kein** Recht zur
Nutzung, Vervielfältigung, Veränderung oder Weitergabe – auch nicht von einzelnen Funktionen,
auch nicht mit Quellenangabe. Ein Repository ohne Lizenz ist öffentlich lesbar, aber nicht
nutzbar. Das ist der entscheidende Grund, warum BitAntiCheat in dieser Recherche ausschließlich
als **Studienobjekt für Konzepte** behandelt wird: Ideen (zustandsabhängige Prüfung,
Strike-Eskalation) sind urheberrechtlich nicht geschützt, konkrete Codeausdrücke schon.

Praktische Konsequenz für Headcraft: kein BitAntiCheat-Code, keine übernommenen Kommentare,
keine übernommenen Bezeichner, keine Zeile-für-Zeile-Portierung. Die Headcraft-Checks sind
eigenständig gegen den Vertrag in `docs/CONTRACT.md` §8 geschrieben.

### 8.5 HD Admin Source-Available License 1.0 (HD Admin)

`NOASSERTION` bei GitHub ist korrekt: Die Lizenz ist keine OSI-Lizenz. Sie erlaubt das Lesen
des Quelltextes, untersagt aber die Weiterverbreitung und die Verwendung des Kerncodes in
anderen Produkten. Für Headcraft bedeutet das: HD Admin darf als Verhaltensreferenz gelesen
werden (welche Commands existieren, wie ist eine Admin-Oberfläche aufgebaut), aber es darf
weder Code noch wesentliche Gestaltungselemente übernommen werden. Auch das Einbetten des
Modells in ein eigenes Spiel wäre eine Nutzung im Sinne der Lizenz und damit nicht gestattet,
sofern keine gesonderte Erlaubnis vorliegt.

### 8.6 Zusammenfassung

| Lizenz | Nutzung erlaubt | Kennzeichnung nötig | Eigener Code muss offen | Für Headcraft geeignet |
|---|---|---|---|---|
| MIT | ja | ja (Copyright) | nein | ja, mit Kennzeichnung |
| Apache-2.0 | ja | ja (Copyright + NOTICE) | nein | ja, mit Kennzeichnung |
| GPL/AGPL | ja | ja | ja bei Weitergabe | nein (Roblox-Veröffentlichung = Weitergabe) |
| keine Lizenz | nein | – | – | nein |
| Source-Available (HD Admin) | nur Lesen | – | – | nein |

Headcraft selbst enthält keinen Fremdcode. Alle in §7 genannten Umsetzungen sind gegen
`docs/CONTRACT.md` neu geschrieben.

---

## 9. Nicht verifiziert / offene Punkte

Ehrlich benannt, weil diese Punkte die Belastbarkeit der Aussagen begrenzen:

1. **Identität von BitAntiCheat.** `BitdancerStudios/BitAntiCheat` existiert nicht (HTTP 404,
   auch das Konto nicht). Verwendet wurde `Madonox/BitAntiCheat`. Dass dies das in der Aufgabe
   gemeinte System ist, ist eine Annahme, kein Nachweis.
2. **HD Admin Command-Felder.** `https://hdadmin.com/custom-commands/` ist
   JavaScript-gerendert; der direkte Abruf liefert kein verwertbares Markup. Die dort
   beschriebenen Felder und Argumente eines Custom-Commands konnten nicht geprüft werden. Die
   README-Aussagen („Every command is a typed Luau module“, 200+ Commands, `ServerAPI`,
   `ClientAPI`, `CommandAPI`) sind übernommen, aber nicht gegen die Laufzeit geprüft.
3. **BitAntiCheat-Tests.** Ein Commit heißt „fix test logic“, im Repository liegt jedoch kein
   Testverzeichnis. Welche Tests gemeint sind, ist unklar.
4. **Basic Admin Essentials.** Kein belastbares öffentliches Repository gefunden; nicht
   untersucht.
5. **HD Admin Persistenz.** Ob und wie HD Admin Daten persistiert, wurde nicht im Quelltext
   geprüft (Lizenz und Umfang der Einsicht); die Tabelle in §6 markiert das als „vermutet“.
6. **Verhalten zur Laufzeit.** Keines der Systeme wurde ausgeführt. Alle Aussagen zu Verhalten
   stammen aus dem Quelltext, nicht aus Beobachtung. Das gilt insbesondere für die Wirkung der
   BitAntiCheat-Strafen und die Adonis-Client-Prüfung.
7. **Reichweite der Adonis-Anti-Cheat.** Die Aussage „Client-Liveness statt
   Bewegungsvalidierung“ beruht auf `MainModule/Server/Core/Anti.luau`. Ob Plugins darüber
   hinaus Bewegungsprüfungen mitbringen, wurde nicht flächendeckend geprüft.

---

## 10. Quellen

Alle am 26.11.2026 abgerufen.

| Quelle | Verwendung |
|---|---|
| `https://api.github.com/repos/evaera/Cmdr` | Lizenz, Sterne, Forks, letzter Push |
| `https://api.github.com/repos/evaera/Cmdr/commits`, `/releases`, `/tags` | Commit- und Release-Daten |
| `https://github.com/evaera/Cmdr` (Quelltext: `Cmdr/`, `CmdrClient/`, `docs/06-permissions.md`, `docs/07-types.md`, `LICENSE`) | Architektur, Typsystem, Permissions |
| `https://api.github.com/repos/Madonox/BitAntiCheat` | Lizenz (`null`), Metadaten |
| `https://github.com/Madonox/BitAntiCheat` (Quelltext: `src/server/BitAntiCheat/*`, `README.md`) | Architektur, Checks, Client-Anti-Tamper |
| `https://api.github.com/repos/Epix-Incorporated/Adonis` | Lizenz, Metadaten |
| `https://github.com/Epix-Incorporated/Adonis` (Quelltext: `Loader/`, `MainModule/Server/Core/*`) | Architektur, Rollen, `Anti.luau` |
| `https://api.github.com/repos/kohls-admin/kohls-admin` | Lizenz, Metadaten |
| `https://github.com/kohls-admin/kohls-admin` (Quelltext: `src/Shared/{Auth,Registry,Type,Hook,Chat}.luau`) | Architektur, Rollen, Typen |
| `https://api.github.com/repos/nanoblox/hd-admin` | Lizenz (`NOASSERTION`), Metadaten |
| `https://github.com/nanoblox/hd-admin` (`LICENSE.md`, `README.md`) | Lizenztext, Funktionsumfang |
| `https://hdadmin.com/custom-commands/` | nur teilweise auswertbar (JS-gerendert) |
| `docs/CONTRACT.md` (dieses Projekt) | Zielbild für die Zuordnungstabelle in §7 |
