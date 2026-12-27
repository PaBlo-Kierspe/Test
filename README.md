# Finanziell Frei – Einnahmen, Ausgaben, Ersparnisse & Vermögen fürs iPhone

Das Repository enthält zwei Versionen:

| | Native iPhone-App (`ios/`) | Web-App (`index.html`) |
|---|---|---|
| Technik | Swift, SwiftUI, SwiftData, Swift Charts, StoreKit 2 | HTML/JS, als PWA installierbar |
| Vertrieb | App Store (kostenlos + Pro-Kauf) | Safari → „Zum Home-Bildschirm“ |
| Face-ID-Sperre | ja (Pro) | nein |
| Backups | gleiches Format, gegenseitig ladbar | |

## App Store (ohne Mac)

Alles läuft über GitHub Actions auf Mac-Rechnern in der Cloud:

| Workflow | Wann | Ergebnis |
|---|---|---|
| **iOS-App bauen** (`ios-build.yml`) | bei jeder Änderung in `ios/` | Prüf-Build und App-Store-Screenshots (iPhone 6,9 Zoll, unter *Artifacts*) |
| **App Store – hochladen** (`ios-release.yml`) | von Hand (*Run workflow*) | signierter Build in App Store Connect / TestFlight |

Für den Upload braucht das Repository vier Secrets: `APPLE_TEAM_ID`, `ASC_KEY_ID`,
`ASC_ISSUER_ID`, `ASC_KEY_P8` (App-Store-Connect-API-Schlüssel mit Admin-Rechten).

Feste IDs, die in App Store Connect genau so angelegt werden müssen:

- Bundle-ID: `de.finanziellfrei.app`
- In-App-Kauf (nicht verbrauchbar): `finanziellfrei.pro`

Pflichtseiten für den Store-Eintrag: [`support.html`](support.html) (Support-URL, Impressum) und
[`datenschutz.html`](datenschutz.html) (Datenschutz-URL). Name und Anschrift dort vor dem Einreichen eintragen.

### Kostenlos und Pro

| Kostenlos | Pro (einmaliger Kauf) |
|---|---|
| Einnahmen, Ausgaben, Ersparnisse, passive Einnahmen mit Haken | Vermögenswerte (Immobilie mit Restschuld, Gold, Depot …) |
| Übersicht, Diagramme, Jahrestabelle, Suche | Gesamtvermögen mit Verlauf |
| Monatliche Buchungen | Ziele für Gesamtvermögen und passive Einnahmen |
| Ein Sparziel mit Prognose | Unbegrenzt viele Sparziele |
| Umsätze aus dem Online-Banking als CSV importieren | |
| Backup sichern und laden | CSV-Export, Sperre mit Face ID |

### Mit Mac (zum Entwickeln)
`ios/Kassenbuch.xcodeproj` in Xcode 16 öffnen, unter *Signing & Capabilities* ein Team wählen und starten.

---

# Web-App (PWA)

Eine iPhone-App (Web-App/PWA), mit der du alle Einnahmen und Ausgaben übersichtlich erfasst –
inklusive **Zinsen, Mieteinnahmen und Dividenden** (passives Einkommen) und einer eigenen
Spalte für **Ersparnisse**.

## Funktionen

- **Übersicht pro Monat**: frei verfügbarer Betrag, Sparquote, Aufteilung der Einnahmen
  (Ausgaben / Gespart / Übrig), Vergleich zum Vormonat
- **Passives Einkommen**: Zinsen, Mieteinnahmen und Dividenden einzeln, mit Anteil an den Einnahmen
  und Jahressumme
- **Ausgaben nach Kategorie** als Ringdiagramm, **letzte 6 Monate** als Balkendiagramm
- **Buchungen**: Liste nach Tagen, Filter (Einnahmen, Zinsen·Mieten·Dividenden, Ausgaben, Ersparnisse),
  Antippen zum Bearbeiten oder Löschen
- **Jahr**: Tabelle mit den Spalten Einnahmen · davon passiv · Ausgaben · **Ersparnisse** · Saldo
- **Gesamtvermögen** ganz oben auf der Übersicht (Sparguthaben + Vermögenswerte − Verbindlichkeiten) mit **Ziel** und voraussichtlichem Datum
- **Passive Einnahmen** (per Haken pro Einnahme; Zinsen, Dividenden, Mieten und Kindergeld sind vorausgewählt) mit **Ziel pro Monat**, Ø der letzten 12 Monate und nötigem Kapital bei 4 %
- **Vermögenswerte** (beliebig viele): Immobilie mit Wert, Restschuld und Eigenkapital, Gold, Depot, Konto, Krypto u. a.; Nettovermögen mit Aufteilung
- **Sparen**: Sparguthaben mit Verlauf über 12 Monate und **beliebig viele Sparziele** – jeweils mit Fortschritt, **voraussichtlichem Datum bis zum Erreichen** und optionalem Wunschtermin („Im Plan“ / nötige Sparrate pro Monat)
- **Monatliche Buchungen** (Gehalt, Miete, Sparplan …) werden automatisch jeden Monat angelegt
- **Backup** als Datei sichern/laden, Export als CSV für Excel/Numbers
- Hell- und Dunkelmodus, funktioniert offline, Daten bleiben nur auf dem Gerät

## Auf dem iPhone installieren

Die App muss einmal über eine HTTPS-Adresse erreichbar sein, z. B. mit **GitHub Pages**:

1. Auf GitHub im Repository: *Settings → Pages → Branch* auswählen (z. B. `main`, Ordner `/root`) → *Save*.
2. Die angezeigte Adresse (`https://<name>.github.io/<repo>/`) in **Safari** auf dem iPhone öffnen.
3. Auf **Teilen** tippen → **Zum Home-Bildschirm** → *Hinzufügen*.

Danach startet „Finanziell Frei“ wie eine normale App im Vollbild, auch ohne Internet.

> Die Daten werden lokal auf dem iPhone gespeichert. Unter *Mehr → Backup sichern* kannst du sie
> regelmäßig als Datei (z. B. in iCloud Drive) ablegen.

## Dateien

- `index.html` – die komplette App (HTML, CSS, JavaScript, keine Abhängigkeiten)
- `manifest.webmanifest`, `sw.js` – Installation als App und Offline-Betrieb
- `icons/` – App-Icons
