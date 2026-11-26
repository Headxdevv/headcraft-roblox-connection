# Paket E_research – Abschlussbericht

Stand: 26.11.2026
Aufgabe: Recherche der Ausgangssysteme (Cmdr, BitAntiCheat) und von mindestens drei weiteren
Roblox-Admin-/Anti-Cheat-Systemen, inklusive Lizenzbewertung und Konzeptzuordnung zu Headcraft.

---

## 1. Dateien

| Datei | Art | Inhalt |
|---|---|---|
| `docs/RESEARCH.md` | neu erstellt | Vollständige Recherche: Metadaten, Architektur, Stärken/Schwächen je System, Querschnittsvergleich, Zuordnungstabelle, Lizenzbewertung, Nicht-verifiziert-Liste, Quellen |

Es wurden **keine** anderen Dateien angelegt oder geändert. Insbesondere wurden weder
`src/`-Dateien noch `docs/CONTRACT.md` berührt. Es wurde kein Code aus den untersuchten
Projekten übernommen – weder vollständig noch in Auszügen, weder als Text noch als
Kommentar.

## 2. Öffentliche Schnittstellen

Dieses Paket liefert **keine Laufzeit-API**. Es sind keine Luau-Module, Remotes oder
Konfigurationswerte entstanden. Die einzige Ausgabe ist Dokumentation.

Die in `docs/RESEARCH.md` §7 beschriebenen Ziel-Schnittstellen sind **bestehende oder
geplante** APIs anderer Pakete gemäß `docs/CONTRACT.md`; sie werden hier nur referenziert:

- `Commands/TypeRegistry` – `Register(name, definition)`, `Get(name)`
- `AntiCheat/MovementExceptions` – `Grant`, `IsExempt`, `Teleport`
- `AntiCheat/RiskManager` – `Add`, `Get`, `Set`, `Reset`, `GetAll`, `ScoreFor`, `Evaluate`
- `Core/PermissionService` – Rollen mit `Inherits`, `Has`, `CanTarget`, `Grant`, `Revoke`
- `Core/RemoteService` – `OnRequest`, `OnCommand`, `OnAutocomplete`, `OnClientReport`, `Push*`

## 3. Untersuchte Systeme

| System | Repository | Lizenz | Rolle in der Recherche |
|---|---|---|---|
| Cmdr | `evaera/Cmdr` | MIT | Ausgangssystem (Command-Engine) |
| BitAntiCheat | `Madonox/BitAntiCheat` | keine | Ausgangssystem (Anti-Cheat) |
| Adonis | `Epix-Incorporated/Adonis` | MIT | Vergleichssystem |
| Kohl's Admin | `kohls-admin/kohls-admin` | MIT | Vergleichssystem |
| HD Admin | `nanoblox/hd-admin` | Source-Available | Vergleichssystem |

## 4. Annahmen

1. **BitAntiCheat-Identität.** Die Aufgabe nennt `BitdancerStudios/BitAntiCheat`. Dieses
   Repository und das zugehörige Konto existieren nicht (HTTP 404). Als das gemeinte System
   wurde `Madonox/BitAntiCheat` behandelt – einziger Suchtreffer, Selbstbezeichnung „V2“.
   Diese Zuordnung ist eine Annahme und in `docs/RESEARCH.md` §9 als solche gekennzeichnet.
2. **Basic Admin Essentials** wurde ersetzt. Ein belastbares öffentliches Repository war
   nicht auffindbar; statt dessen wurden Adonis, Kohl's Admin und HD Admin untersucht – die
   geforderte Anzahl von drei Vergleichssystemen ist damit erfüllt.
3. **Metadaten sind Momentaufnahmen** vom 26.11.2026. Sterne, Forks und Commit-Daten ändern
   sich; sie dienen der Einordnung, nicht als Qualitätsurteil.
4. **Verhaltensaussagen stammen aus dem Quelltext**, nicht aus Ausführung. Keines der Systeme
   wurde in Roblox Studio geladen oder betrieben.

## 5. Bekannte Grenzen

1. **Keine Laufzeitprüfung.** Alle Aussagen zu Verhalten sind aus dem gelesenen Code
   abgeleitet. Abweichungen zwischen Code und tatsächlichem Verhalten (etwa durch
   Versionsunterschiede zwischen Repository und ausgeliefertem Modell) sind möglich.
2. **HD Admin nur teilweise auswertbar.** `LICENSE.md` und `README.md` wurden gelesen, die
   Dokumentationsseite `hdadmin.com/custom-commands/` ist JavaScript-gerendert und lieferte
   beim direkten Abruf kein verwertbares Markup. Die dort beschriebenen Command-Felder sind
   nicht verifiziert. Der HD-Admin-Quelltext wurde wegen der restriktiven Lizenz nicht
   inhaltlich ausgewertet.
3. **BitAntiCheat-Tests nicht auffindbar.** Ein Commit trägt den Titel „fix test logic“, im
   Repository liegt jedoch kein Testverzeichnis.
4. **Adonis-Anti-Cheat nur an einer Stelle geprüft.** Die Aussage „Client-Liveness statt
   Bewegungsvalidierung“ beruht auf `MainModule/Server/Core/Anti.luau`. Ob Plugins zusätzliche
   Prüfungen mitbringen, wurde nicht flächendeckend untersucht.
5. **Keine Aussage zu Marktverbreitung.** Sterne und Forks sind kein Maß für Verbreitung in
   Roblox-Erfahrungen; belastbare Nutzungszahlen sind für keines der Systeme öffentlich
   verfügbar.
6. **Rechtliche Bewertung ist keine Rechtsberatung.** §8 in `docs/RESEARCH.md` beschreibt
   Lizenzpflichten so, wie sie in den Lizenztexten stehen. Eine verbindliche juristische
   Prüfung ersetzt das nicht.

## 6. Ergebnis in einem Satz

Headcraft übernimmt aus den untersuchten Systemen ausschließlich **Konzepte** – das
Cmdr-Typsystem mit Autocomplete im Typvertrag, die zustandsabhängige Bewegungsprüfung und
Strike-Eskalation aus BitAntiCheat, die Rollenvererbung aus HD Admin und die
Mehrquellen-Berechtigung aus Kohl's Admin – und implementiert sie eigenständig gegen
`docs/CONTRACT.md`, ergänzt um zwei Punkte, die in keinem der fünf Systeme existieren:
`MovementExceptions` als öffentliche Ausnahme-API für Spielentwickler und ein zeitlich
verfallendes Risk-Scoring mit Cooldown pro Aktion.

## 7. Selbstprüfung

- `docs/RESEARCH.md` wurde nach dem Schreiben vollständig gegengelesen: Umlaute (ä, ö, ü, ß)
  durchgehend korrekt, UTF-8, keine ASCII-Ersatzschreibweisen.
- Alle Datumsangaben, Lizenznamen und Kennzahlen stammen aus den in §10 genannten Abrufen;
  keine Schätzung, keine Erfindung.
- Jede Aussage, die nicht belegbar war, ist in `docs/RESEARCH.md` §9 als „nicht verifiziert“
  geführt.
- Es sind keine Codeblöcke aus Fremdprojekten enthalten; die einzigen Codeblöcke in
  `docs/RESEARCH.md` sind Verzeichnisbäume und Signaturen aus `docs/CONTRACT.md`.
