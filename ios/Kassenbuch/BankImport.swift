import Foundation
import SwiftUI
import SwiftData
import UniformTypeIdentifiers

// MARK: - Umsätze aus dem Online-Banking (CSV) lesen
// Gleiche Logik wie in der Web-App: Trennzeichen, Zeichensatz, Kopfzeile und Spalten
// werden erkannt, Kategorien vorgeschlagen und schon vorhandene Buchungen abgewählt.

struct ImportItem: Identifiable {
    let id = UUID()
    var date: Date
    var amount: Double      // immer positiv
    var incoming: Bool
    var name: String
    var note: String
    var kind: Kind
    var cat: Cat
    var selected: Bool
    var duplicate: Bool
}

enum ImportColumn: String, CaseIterable, Identifiable {
    case date, amount, credit, debit, payee, payer, name, purpose, btext
    var id: String { rawValue }

    var title: String {
        switch self {
        case .date: return "Datum"
        case .amount: return "Betrag"
        case .credit: return "Haben (Eingang)"
        case .debit: return "Soll (Ausgang)"
        case .payee: return "Empfänger"
        case .payer: return "Auftraggeber"
        case .name: return "Name"
        case .purpose: return "Verwendungszweck"
        case .btext: return "Buchungstext"
        }
    }

    /// Muster für die Spaltenüberschrift, in der Reihenfolge der Priorität
    var patterns: [String] {
        switch self {
        case .date: return ["^buchungs?(tag|datum)", "^buchung$", "^booking", "^datum", "^date", "buchungstag", "^valuta|^wertstellung|^value date"]
        case .amount: return ["^betrag", "^umsatz(?! ?art)", "^amount", "^brutto", "betrag"]
        case .credit: return ["^haben|^gutschrift|^eingang|^credit"]
        case .debit: return ["^soll|^lastschrift|^ausgang|^debit"]
        case .payee: return ["beguenstigt|empfaenger|payee|^glaeubiger"]
        case .payer: return ["zahlungspflichtig|auftraggeber|absender|^payer"]
        case .name: return ["^name|partner|gegenseite|counterparty"]
        case .purpose: return ["verwendungszweck", "^zweck", "^beschreibung", "^description", "payment reference|^reference", "^details", "^text"]
        case .btext: return ["^buchungstext", "^vorgang", "^umsatzart|^umsatztyp", "^transaktionstyp|^type$"]
        }
    }
}

enum BankImport {
    enum Failure: LocalizedError {
        case pdf, empty
        var errorDescription: String? {
            switch self {
            case .pdf: return "PDF-Kontoauszüge kann die App nicht zuverlässig lesen. Lade die Umsätze bitte als CSV-Datei herunter."
            case .empty: return "In dieser Datei wurden keine Umsätze gefunden. Ist es eine CSV-Datei aus dem Online-Banking?"
            }
        }
    }

    struct Table {
        var rows: [[String]]
        var header: Int
        var map: [ImportColumn: Int]
        var headers: [String] { rows[header] }
    }

    // MARK: Datei lesen

    static func decode(_ data: Data) -> String {
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
        return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
    }

    static func parse(_ text: String, delimiter d: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false }
                } else { field.append(c) }
            } else if c == "\"" && field.trimmingCharacters(in: .whitespaces).isEmpty {
                quoted = true
                field = ""
            } else if c == d {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r" || c == "\r\n" {
                row.append(field); field = ""
                if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
                row = []
            } else {
                field.append(c)
            }
            i += 1
        }
        row.append(field)
        if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
        return rows.map { $0.map { $0.trimmingCharacters(in: .whitespaces) } }
    }

    static func delimiter(_ text: String) -> Character {
        let lines = text.split(whereSeparator: \.isNewline).prefix(40).map(String.init)
        var best: Character = ";"
        var score = -1
        for d in [";", ",", "\t", "|"] as [Character] {
            let counts = lines.map { (parse($0, delimiter: d).first ?? []).count }.filter { $0 > 1 }
            guard let top = counts.max() else { continue }
            let s = counts.filter { $0 == top }.count * top
            if s > score { score = s; best = d }
        }
        return best
    }

    static func norm(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: "ä", with: "ae").replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue").replacingOccurrences(of: "ß", with: "ss")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: Spalten erkennen

    static func detect(_ rows: [[String]]) -> Table {
        var header = 0
        var best = -1
        for i in 0..<min(rows.count, 30) {
            let h = rows[i].map(norm)
            let s = ImportColumn.allCases.filter { col in h.contains { x in col.patterns.contains { matches(x, $0) } } }.count
            if s > best { best = s; header = i }
        }
        let h = rows[header].map(norm)
        var used = Set<Int>()
        var map: [ImportColumn: Int] = [:]
        for col in ImportColumn.allCases {
            for p in col.patterns {
                if col == .payer, let pe = map[.payee], matches(h[pe], p) { map[.payer] = pe; break }
                if let i = h.indices.first(where: { !used.contains($0) && matches(h[$0], p)
                    && !matches(h[$0], "saldo|waehrung|currency|kontostand|ursprung|original|fremd") }) {
                    map[col] = i
                    used.insert(i)
                    break
                }
            }
        }
        if map[.amount] == nil && map[.credit] == nil && map[.debit] == nil {
            // ohne Überschrift: Spalten am Inhalt erkennen
            let sample = rows.dropFirst(header + 1).prefix(20)
            func column(_ test: (String) -> Bool) -> Int? {
                rows[header].indices.first { j in
                    Double(sample.filter { j < $0.count && test($0[j]) }.count) >= max(1, Double(sample.count) * 0.6)
                }
            }
            if map[.date] == nil { map[.date] = column { date($0) != nil } }
            map[.amount] = column { matches($0, #"^[+-]?[\d.,]+\s*€?$"#) && matches($0, #"[.,]\d{2}\s*€?$"#) }
        }
        return Table(rows: rows, header: header, map: map)
    }

    // MARK: Werte lesen

    static func date(_ v: String) -> Date? {
        let s = v.trimmingCharacters(in: .whitespaces)
        var y = 0, m = 0, d = 0
        if let r = s.range(of: #"^\d{1,2}\.\d{1,2}\.\d{2,4}"#, options: .regularExpression) {
            let p = s[r].split(separator: ".").compactMap { Int($0) }
            guard p.count == 3 else { return nil }
            d = p[0]; m = p[1]; y = p[2] < 100 ? 2000 + p[2] : p[2]
        } else if let r = s.range(of: #"^\d{4}-\d{2}-\d{2}"#, options: .regularExpression) {
            let p = s[r].split(separator: "-").compactMap { Int($0) }
            guard p.count == 3 else { return nil }
            y = p[0]; m = p[1]; d = p[2]
        } else if let r = s.range(of: #"^\d{1,2}/\d{1,2}/\d{4}"#, options: .regularExpression) {
            let p = s[r].split(separator: "/").compactMap { Int($0) }
            guard p.count == 3 else { return nil }
            d = p[0]; m = p[1]; y = p[2]
        } else { return nil }
        guard (1...12).contains(m), (1...31).contains(d) else { return nil }
        return Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 12))
    }

    static func amount(_ v: String) -> Double? {
        var s = v.replacingOccurrences(of: "€", with: "").replacingOccurrences(of: "EUR", with: "", options: .caseInsensitive)
            .filter { !$0.isWhitespace }
        guard !s.isEmpty else { return nil }
        var negative = false
        if s.hasSuffix("-") { negative = true; s.removeLast() }
        if s.hasPrefix("(") && s.hasSuffix(")") { negative = true; s = String(s.dropFirst().dropLast()) }
        let lc = s.lastIndex(of: ","), ld = s.lastIndex(of: ".")
        switch (lc, ld) {
        case let (c?, d?) where c > d:
            s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        case (_?, _?):
            s = s.replacingOccurrences(of: ",", with: "")
        case (_?, nil):
            s = s.replacingOccurrences(of: ",", with: ".")
        case (nil, _?):
            if matches(s, #"^[+-]?\d{1,3}(\.\d{3})+$"#) { s = s.replacingOccurrences(of: ".", with: "") }
        default: break
        }
        guard let n = Double(s) else { return nil }
        return negative ? -n : n
    }

    // MARK: Kategorie vorschlagen

    static let rules: [(Kind, Cat, String)] = [
        (.income, .kindergeld, "kindergeld|familienkasse"),
        (.income, .gehalt, "lohn|gehalt|bezuege|besoldung|salary|entgelt"),
        (.income, .zinsen, "zins|interest|abschluss"),
        (.income, .dividende, "dividend|ausschuettung|ertraegnis|ertrag"),
        (.income, .mieteEin, "miete|mieter|nebenkostenvorauszahlung"),
        (.saving, .etf, #"sparplan|wertpapier|depot|\betf\b|trade republic|scalable|traderepublic|fondsdepot|degiro|flatex|smartbroker|finanzen\.net zero"#),
        (.saving, .tagesgeld, "tagesgeld|festgeld|sparkonto|sparbuch|ueberweisung an mich|umbuchung"),
        (.saving, .rente, #"riester|ruerup|\bbav\b|altersvorsorge|rentenversicherung privat"#),
        (.expense, .wohnen, #"miete|wohnung|hausgeld|nebenkosten|stadtwerke|strom|\bgas\b|vattenfall|\beon\b|e\.on|enbw|rwe|grundsteuer|muellgebuehr|wasser"#),
        (.expense, .lebensmittel, #"rewe|edeka|aldi|lidl|netto|penny|kaufland|\bnorma\b|\breal\b|tegut|globus|\bdm\b|rossmann|mueller|baecker|backerei|metzger|supermarkt|denns|alnatura|bio company|hellofresh|picnic|flink"#),
        (.expense, .mobil, #"tank|aral|shell|esso|\bjet\b|\btotal\b|\bavia\b|agip|db vertrieb|deutsche bahn|bahn|bvg|mvg|hvv|vbb|rmv|vrr|kvb|uber|bolt|free now|parken|parkhaus|kfz|adac|werkstatt|\batu\b|sixt|flixbus|deutschlandticket|lufthansa|ryanair|eurowings|share now|\bmiles\b"#),
        (.expense, .versich, #"versicherung|allianz|huk|axa|ergo|debeka|generali|signal iduna|devk|r\+v|lvm|cosmos|wgv|zurich|gothaer|barmenia|provinzial|haftpflicht"#),
        (.expense, .gesund, "apotheke|arzt|zahnarzt|praxis|klinik|physio|optiker|fielmann|krankenhaus|doctolib"),
        (.expense, .abos, #"netflix|spotify|amazon prime|prime video|disney|dazn|\bsky\b|youtube|apple\.com|itunes|google|icloud|telekom|vodafone|\bo2\b|telefonica|1&1|congstar|freenet|rundfunk|beitragsservice|\bgez\b|fitness|mcfit|urban sports|clever fit|audible|microsoft|adobe|chatgpt|openai|patreon|zeitung|\babo\b|abonnement"#),
        (.expense, .freizeit, #"restaurant|lieferando|wolt|uber eats|kino|cinema|cinemaxx|eventim|ticket|hotel|booking\.com|airbnb|urlaub|reise|steam|playstation|nintendo|\bbar\b|\bcafe\b|starbucks|mcdonald|burger king|kfc|thalia|zalando|amazon|ikea|mediamarkt|saturn|\botto\b"#)
    ]

    static var memory: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "catMemory") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "catMemory") }
    }

    static func guess(name: String, text: String, incoming: Bool) -> (Kind, Cat) {
        if let m = memory[norm(name)], let c = Cat(rawValue: m.split(separator: ":").last.map(String.init) ?? ""),
           (c.kind == .income) == incoming {
            return (c.kind, c)
        }
        let t = norm(name + " " + text)
        for (kind, cat, pattern) in rules {
            if (kind == .income) != incoming { continue }
            if matches(t, pattern) { return (kind, cat) }
        }
        return incoming ? (.income, .sonstEin) : (.expense, .sonstAus)
    }

    // MARK: Einträge bauen

    static func items(from table: Table, existing: [Entry]) -> [ImportItem] {
        func key(_ d: Date, _ incoming: Bool, _ a: Double) -> String {
            "\(Fmt.isoDay.string(from: d))|\(incoming)|\(String(format: "%.2f", a))"
        }
        let seen = Set(existing.map { key($0.date, $0.kind == .income, $0.amount) })
        var out: [ImportItem] = []
        let map = table.map
        for r in table.rows.dropFirst(table.header + 1) {
            func col(_ c: ImportColumn) -> String {
                guard let i = map[c], i >= 0, i < r.count else { return "" }
                return r[i]
            }
            guard let d = date(col(.date)) else { continue }
            var value = amount(col(.amount))
            if value == nil {
                if let c = amount(col(.credit)), c != 0 { value = abs(c) } else if let s = amount(col(.debit)), s != 0 { value = -abs(s) }
            }
            guard let v = value, v != 0 else { continue }
            let incoming = v > 0
            let name = (incoming ? (col(.payer).isEmpty ? col(.payee) : col(.payer)) : (col(.payee).isEmpty ? col(.payer) : col(.payee)))
            let finalName = name.isEmpty ? col(.name) : name
            let purpose = col(.purpose)
            let (kind, cat) = guess(name: finalName, text: purpose + " " + col(.btext), incoming: incoming)
            let note = [finalName, purpose.isEmpty ? col(.btext) : purpose].filter { !$0.isEmpty }
                .joined(separator: " · ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let amt = (abs(v) * 100).rounded() / 100
            let dup = seen.contains(key(d, incoming, amt))
            out.append(ImportItem(date: d, amount: amt, incoming: incoming, name: finalName, note: String(note.prefix(60)),
                                  kind: kind, cat: cat, selected: !dup, duplicate: dup))
        }
        return out.sorted { $0.date > $1.date }
    }

    static func load(_ url: URL) throws -> Table {
        if url.pathExtension.lowercased() == "pdf" { throw Failure.pdf }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        if data.starts(with: Array("%PDF".utf8)) { throw Failure.pdf }
        let text = decode(data)
        let rows = parse(text, delimiter: delimiter(text))
        guard rows.count >= 2 else { throw Failure.empty }
        return detect(rows)
    }
}

// MARK: - Vorschau und Übernahme

struct ImportView: View {
    let fileName: String
    @State var table: BankImport.Table
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var state
    @Query private var entries: [Entry]
    @AppStorage("demoActive") private var demo = false
    @AppStorage("startSavings") private var startSavings = 0.0
    @State private var items: [ImportItem] = []
    @State private var loaded = false

    init(fileName: String, table: BankImport.Table) {
        self.fileName = fileName
        _table = State(initialValue: table)
    }

    var body: some View {
        let chosen = items.filter(\.selected)
        let dups = items.filter(\.duplicate).count
        NavigationStack {
            List {
                Section {
                    if items.isEmpty {
                        Text("Keine Umsätze erkannt. Bitte ordne unten die Spalten zu.")
                            .foregroundStyle(Palette.negative)
                    } else {
                        Text("**\(items.count) Umsätze** erkannt\(dups > 0 ? " · \(dups) schon vorhanden (abgewählt)" : "")")
                        HStack {
                            Button("Alle wählen") { setAll(true) }
                            Spacer()
                            Button("Keine") { setAll(false) }
                        }
                        .buttonStyle(.borderless)
                    }
                } header: {
                    Text(fileName)
                }

                Section("Spalten zuordnen") {
                    ForEach(visibleColumns) { col in
                        Picker(col.title, selection: Binding(
                            get: { table.map[col] ?? -1 },
                            set: { table.map[col] = $0; rebuild() })) {
                            Text("–").tag(-1)
                            ForEach(table.headers.indices, id: \.self) { i in
                                Text(table.headers[i].isEmpty ? "Spalte \(i + 1)" : table.headers[i]).tag(i)
                            }
                        }
                    }
                }

                if !items.isEmpty {
                    Section {
                        ForEach($items) { $item in
                            ImportRow(item: $item)
                        }
                    } footer: {
                        Text("Kategorien merkt sich die App pro Empfänger für den nächsten Import.")
                    }
                }
            }
            .navigationTitle("Umsätze importieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("\(chosen.count) übernehmen") { save() }
                        .fontWeight(.semibold)
                        .disabled(chosen.isEmpty)
                }
            }
            .onAppear {
                if !loaded { rebuild(); loaded = true }
            }
        }
    }

    private var visibleColumns: [ImportColumn] {
        var cols: [ImportColumn] = [.date, .amount]
        if table.map[.credit] != nil || table.map[.debit] != nil { cols += [.credit, .debit] }
        if table.map[.payee] != nil || table.map[.payer] != nil { cols += [.payee, .payer] } else { cols.append(.name) }
        cols.append(.purpose)
        return cols
    }

    private func setAll(_ on: Bool) {
        for i in items.indices { items[i].selected = on }
    }

    private func rebuild() {
        items = BankImport.items(from: table, existing: entries)
    }

    private func save() {
        if demo {
            Store.wipe(context)
            startSavings = 0
            demo = false
        }
        var memory = BankImport.memory
        var count = 0
        for it in items where it.selected {
            context.insert(Entry(kind: it.kind, cat: it.cat, amount: it.amount, date: it.date, note: it.note,
                                 passive: it.kind == .income ? it.cat.isPassive : nil))
            if !it.name.isEmpty { memory[BankImport.norm(it.name)] = "\(it.kind.rawValue):\(it.cat.rawValue)" }
            count += 1
        }
        if memory.count > 500 { memory = Dictionary(uniqueKeysWithValues: memory.prefix(500).map { ($0.key, $0.value) }) }
        BankImport.memory = memory
        try? context.save()
        if let latest = items.filter(\.selected).map(\.date).max() { state.month = YM(latest) }
        state.filter = .all
        state.tab = .entries
        dismiss()
    }
}

struct ImportRow: View {
    @Binding var item: ImportItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                item.selected.toggle()
            } label: {
                Image(systemName: item.selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.selected ? Palette.income : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.selected ? "Wird übernommen" : "Wird nicht übernommen")
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.note.isEmpty ? "–" : item.note).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 6)
                    Text((item.incoming ? "+ " : "− ") + Fmt.eur(item.amount))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(item.incoming ? Palette.income : .primary)
                        .fixedSize()
                }
                HStack(spacing: 6) {
                    Text(item.date.formatted(.dateTime.day().month(.abbreviated).year().locale(Fmt.de)))
                    if item.duplicate { Tag("schon vorhanden") }
                }
                .font(.caption).foregroundStyle(.secondary)
                Menu {
                    ForEach(Kind.allCases) { k in
                        Section(k.title) {
                            ForEach(k.categories) { c in
                                Button(c.name) { item.kind = k; item.cat = c }
                            }
                        }
                    }
                } label: {
                    Label("\(item.kind.single): \(item.cat.name)", systemImage: item.cat.symbol)
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }
            }
        }
        .opacity(item.selected ? 1 : 0.55)
    }
}

/// Wrapper, damit die geladene Tabelle als Sheet gezeigt werden kann.
struct ImportRequest: Identifiable {
    let id = UUID()
    let fileName: String
    let table: BankImport.Table
}

extension UTType {
    static let bankCSVTypes: [UTType] = [.commaSeparatedText, .plainText, .text, .pdf, .data]
}

/// Knopf „CSV-Datei wählen“ mit eigenem Datei-Dialog und Vorschau.
struct ImportButton: View {
    @Environment(AppState.self) private var state
    @State private var picking = false
    @State private var request: ImportRequest?
    @State private var error: String?

    var body: some View {
        Button { picking = true } label: {
            Label("Umsätze aus CSV importieren", systemImage: "square.and.arrow.down.on.square")
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: UTType.bankCSVTypes) { result in
            guard case .success(let url) = result else { return }
            do {
                request = ImportRequest(fileName: url.lastPathComponent, table: try BankImport.load(url))
            } catch {
                self.error = error.localizedDescription
            }
        }
        .sheet(item: $request) { r in
            ImportView(fileName: r.fileName, table: r.table)
                .environment(state)
                .environment(\.locale, Fmt.de)
        }
        .alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}
