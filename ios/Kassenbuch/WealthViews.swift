import SwiftUI
import SwiftData
import Charts

// MARK: - Gesamtvermögen (oben in der Übersicht)

struct WealthHeroCard: View {
    @Environment(AppState.self) private var state
    @Environment(ProStore.self) private var store
    let entries: [Entry]
    let assets: [Asset]
    @AppStorage("startSavings") private var startSavings = 0.0

    var body: some View {
        let ym = min(state.month, .now)
        let w = WealthCalc.at(ym, entries: entries, assets: assets, startSavings: startSavings)
        let before = WealthCalc.at(ym.adding(-12), entries: entries, assets: assets, startSavings: startSavings)
        let diff = w.total - before.total
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("GESAMTVERMÖGEN · \(ym.title.uppercased())")
                    .font(.caption.weight(.semibold)).tracking(0.6).opacity(0.7)
                Spacer()
                Button {
                    state.tab = .savings
                } label: {
                    Text("Details ›").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
            }
            Text(Fmt.eur(w.total))
                .font(.system(size: 40, weight: .bold))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(.numericText())
            Text("\(diff >= 0 ? "+" : "−") \(Fmt.eur(abs(diff))) in 12 Monaten")
                .font(.subheadline.weight(.semibold)).opacity(0.85)
            VStack(spacing: 8) {
                row("Sparguthaben", w.savings)
                row("Vermögenswerte", w.assets, locked: !store.isPro && assets.isEmpty)
                if w.debt > 0 { row("Verbindlichkeiten", -w.debt) }
            }
            .font(.subheadline)
            HomeGoalBlock(kind: .wealth, entries: entries, assets: assets, onDark: true)
        }
        .foregroundStyle(Palette.inkText)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .animation(.snappy, value: w.total)
    }

    private func row(_ label: String, _ v: Double, locked: Bool = false) -> some View {
        HStack {
            Text(label).opacity(0.8)
            if locked { ProBadge().opacity(0.9) }
            Spacer()
            Text(v < 0 ? "− \(Fmt.eur(-v))" : Fmt.eur(v)).fontWeight(.semibold).monospacedDigit()
        }
    }
}

// MARK: - Ziele für Gesamtvermögen und passive Einnahmen

enum HomeGoalKind: String, Identifiable {
    case wealth, passive
    var id: String { rawValue }

    var key: String { self == .wealth ? "wealthGoal" : "passiveGoal" }
    var title: String { self == .wealth ? "Ziel Gesamtvermögen" : "Ziel passive Einnahmen" }
    var unit: String { self == .wealth ? "" : " im Monat" }
    var placeholder: String { self == .wealth ? "250.000" : "1.500" }
    var hint: String {
        self == .wealth
            ? "Die Prognose nutzt den Zuwachs deines Gesamtvermögens der letzten 12 Monate."
            : "Verglichen wird mit dem Durchschnitt deiner passiven Einnahmen der letzten 12 Monate."
    }
}

struct HomeGoalBlock: View {
    @Environment(AppState.self) private var state
    @Environment(ProStore.self) private var store
    let kind: HomeGoalKind
    let entries: [Entry]
    var assets: [Asset] = []
    var onDark = false
    @AppStorage("startSavings") private var startSavings = 0.0
    @AppStorage("wealthGoal") private var wealthGoal = 0.0
    @AppStorage("passiveGoal") private var passiveGoal = 0.0
    @Query private var rules: [RecurringRule]
    @State private var editing = false

    private var goal: Double { kind == .wealth ? wealthGoal : passiveGoal }

    var body: some View {
        Group {
            if goal <= 0 || !store.isPro {
                Button {
                    if store.isPro { editing = true } else { state.paywall = PaywallRequest(feature: .homeGoals) }
                } label: {
                    HStack {
                        Image(systemName: "flag.checkered")
                        Text("\(kind.title) festlegen").fontWeight(.semibold)
                        Spacer()
                        if !store.isPro { ProBadge() } else { Image(systemName: "plus") }
                    }
                    .font(.subheadline)
                    .padding(12)
                    .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(kind.title).font(.subheadline)
                            Text(Fmt.eur(goal) + kind.unit).font(.headline).monospacedDigit()
                        }
                        Spacer()
                        Button("Ändern") { editing = true }
                            .font(.subheadline)
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .tint(onDark ? Palette.inkText : .accentColor)
                    }
                    details
                }
                .padding(12)
                .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .sheet(isPresented: $editing) {
            HomeGoalEditor(kind: kind).environment(\.locale, Fmt.de)
        }
    }

    private var fill: AnyShapeStyle {
        onDark ? AnyShapeStyle(Palette.inkText.opacity(0.1)) : AnyShapeStyle(Color(.tertiarySystemFill).opacity(0.6))
    }

    @ViewBuilder private var details: some View {
        switch kind {
        case .wealth:
            let g = HomeGoals.wealth(goal: goal, entries: entries, rules: rules, assets: assets, startSavings: startSavings)
            GoalBar(progress: g.progress, onDark: onDark)
            HStack {
                Text("\(Fmt.pct(min(g.progress, 9.99))) erreicht")
                Spacer()
                if g.rest > 0 { Text("noch \(Fmt.eur(g.rest))").monospacedDigit() }
            }
            .font(.footnote).opacity(0.8)
            Group {
                if g.rest <= 0 {
                    Text("Ziel erreicht! 🎉")
                } else if let eta = g.eta, let n = g.monthsLeft {
                    Text("Voraussichtlich erreicht **\(eta.title)** (in \(n) \(n == 1 ? "Monat" : "Monaten"), bei Ø \(Fmt.eur(g.rate)) Zuwachs im Monat\(g.growth != 0 ? ": Sparen \(Fmt.eur(g.savingRate)), Wertzuwachs \(Fmt.eur(g.growth))" : ""))")
                } else {
                    Text("Datum folgt, sobald du sparst oder dein Vermögen wächst.")
                }
            }
            .font(.footnote).opacity(0.8)
        case .passive:
            let g = HomeGoals.passive(goal: goal, entries: entries)
            GoalBar(progress: g.progress, onDark: onDark, color: Palette.series[6])
            HStack {
                Text("Ø \(Fmt.eur(g.average)) im Monat (\(g.months) \(g.months == 1 ? "Monat" : "Monate"))")
                Spacer()
                Text(Fmt.pct(min(g.progress, 9.99)))
            }
            .font(.footnote).foregroundStyle(onDark ? AnyShapeStyle(Palette.inkText.opacity(0.8)) : AnyShapeStyle(.secondary))
            Group {
                if g.gap <= 0 {
                    Text("Ziel erreicht! Deine passiven Einnahmen decken dein Ziel. 🎉")
                } else {
                    Text("Es fehlen noch **\(Fmt.eur(g.gap))** im Monat. Das entspricht etwa **\(Fmt.eur0(g.capital))** zusätzlichem Kapital bei 4 % Ertrag im Jahr.")
                }
            }
            .font(.footnote).foregroundStyle(onDark ? AnyShapeStyle(Palette.inkText.opacity(0.8)) : AnyShapeStyle(.secondary))
        }
    }
}

struct GoalBar: View {
    let progress: Double
    var onDark = false
    var color: Color = Palette.income

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(onDark ? Palette.inkText.opacity(0.18) : Color(.tertiarySystemFill))
                Capsule().fill(color).frame(width: geo.size.width * CGFloat(max(0, min(1, progress))))
            }
        }
        .frame(height: 10)
        .accessibilityElement()
        .accessibilityLabel("\(Int((progress * 100).rounded())) Prozent erreicht")
    }
}

struct HomeGoalEditor: View {
    let kind: HomeGoalKind
    @Environment(\.dismiss) private var dismiss
    @AppStorage("wealthGoal") private var wealthGoal = 0.0
    @AppStorage("passiveGoal") private var passiveGoal = 0.0
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text(kind == .wealth ? "Zielbetrag" : "Pro Monat")
                        TextField(kind.placeholder, text: $text)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                        Text("€").foregroundStyle(.secondary)
                    }
                } footer: {
                    if let error { Text(error).foregroundStyle(Palette.negative) } else { Text(kind.hint) }
                }
                if current > 0 {
                    Section {
                        Button("Ziel entfernen", role: .destructive) { set(0); dismiss() }
                    }
                }
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        guard let v = Fmt.parse(text), v > 0 else {
                            error = "Bitte einen Betrag größer als 0 eingeben, z. B. \(kind.placeholder)."
                            return
                        }
                        set(v)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear { if current > 0 { text = Fmt.number(current) } }
        }
        .presentationDetents([.medium])
    }

    private var current: Double { kind == .wealth ? wealthGoal : passiveGoal }
    private func set(_ v: Double) { if kind == .wealth { wealthGoal = v } else { passiveGoal = v } }
}

// MARK: - Vermögenswerte (im Bereich Sparen)

struct AssetSection: View {
    @Environment(AppState.self) private var state
    @Environment(ProStore.self) private var store
    let entries: [Entry]
    let assets: [Asset]
    @AppStorage("startSavings") private var startSavings = 0.0
    @State private var editing: AssetTarget?

    var body: some View {
        let ym = min(state.month, .now)
        let w = WealthCalc.at(ym, entries: entries, assets: assets, startSavings: startSavings)
        let months = (0..<12).map { ym.adding($0 - 11) }
        let points = months.map { SavePoint(ym: $0, value: WealthCalc.at($0, entries: entries, assets: assets, startSavings: startSavings).total) }

        VStack(spacing: 14) {
            Card(title: "Gesamtvermögen") {
                Text(Fmt.eur(w.total))
                    .font(.system(size: 32, weight: .bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                HStack(spacing: 14) {
                    LegendItem(color: Palette.saving, text: "Erspartes \(Fmt.compact(w.savings))")
                    LegendItem(color: Palette.series[3], text: "Werte \(Fmt.compact(w.assets))")
                }
                if w.debt > 0 {
                    LegendItem(color: Palette.negative, text: "Verbindlichkeiten − \(Fmt.compact(w.debt))")
                }
                SavingsChart(points: points, color: Palette.series[6])
                HomeGoalBlock(kind: .wealth, entries: entries, assets: assets)
            }

            HStack {
                SectionLabel("Vermögenswerte")
                Spacer()
                Button {
                    if store.isPro { editing = .new } else { state.paywall = PaywallRequest(feature: .assets) }
                } label: {
                    HStack(spacing: 6) {
                        Label("Wert", systemImage: "plus").font(.subheadline.weight(.semibold))
                        if !store.isPro { Image(systemName: "lock.fill").font(.caption2) }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.ink)
                .foregroundStyle(Palette.inkText)
                .buttonBorderShape(.capsule)
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)

            if assets.isEmpty {
                Card {
                    VStack(spacing: 6) {
                        Text("Noch keine Vermögenswerte").font(.headline)
                        Text("Erfasse Immobilien (mit Restschuld), Gold, Depot, Krypto oder Altersvorsorge. So siehst du dein echtes Gesamtvermögen.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        if !store.isPro { ProBadge().padding(.top, 4) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            }
            ForEach(assets) { a in
                Button {
                    if store.isPro { editing = .edit(a) } else { state.paywall = PaywallRequest(feature: .assets) }
                } label: { AssetRow(asset: a) }
                .buttonStyle(.plain)
            }
        }
        .sheet(item: $editing) { t in
            AssetEditor(target: t).environment(\.locale, Fmt.de)
        }
    }
}

struct AssetRow: View {
    let asset: Asset

    var body: some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: asset.type.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(asset.type.color)
                    .frame(width: 40, height: 40)
                    .background(asset.type.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(asset.displayName).font(.body.weight(.semibold)).lineLimit(1)
                    Text("\(asset.type.name) · Stand \(asset.updatedAt.formatted(.dateTime.day().month(.abbreviated).year().locale(Fmt.de)))")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.eur(asset.net)).font(.body.weight(.semibold)).monospacedDigit().lineLimit(1)
                    if asset.effectiveDebt > 0 {
                        Text("Wert \(Fmt.compact(asset.value)) · Schuld \(Fmt.compact(asset.effectiveDebt))")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            if asset.effectiveDebt > 0, asset.value > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressBar(value: max(0, asset.net) / asset.value, color: Palette.income)
                    Text("\(Fmt.pct(max(0, asset.net) / asset.value)) gehören dir (Eigenkapital)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

enum AssetTarget: Identifiable {
    case new
    case edit(Asset)

    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let a): return a.uid.uuidString
        }
    }
}

struct AssetEditor: View {
    let target: AssetTarget
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage("demoActive") private var demo = false
    @AppStorage("startSavings") private var startSavings = 0.0
    @State private var type: AssetType
    @State private var name: String
    @State private var valueText: String
    @State private var debtText: String
    @State private var note: String
    @State private var error: String?
    @State private var confirmDelete = false

    init(target: AssetTarget) {
        self.target = target
        switch target {
        case .new:
            _type = State(initialValue: .immobilie)
            _name = State(initialValue: "")
            _valueText = State(initialValue: "")
            _debtText = State(initialValue: "")
            _note = State(initialValue: "")
        case .edit(let a):
            _type = State(initialValue: a.type)
            _name = State(initialValue: a.name)
            _valueText = State(initialValue: Fmt.number(a.value))
            _debtText = State(initialValue: a.debt > 0 ? Fmt.number(a.debt) : "")
            _note = State(initialValue: a.note)
        }
    }

    private var asset: Asset? {
        if case .edit(let a) = target { return a }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Art") {
                    ChipGrid(items: AssetType.allCases, minWidth: 140) { t in
                        Button { type = t } label: {
                            HStack(spacing: 6) {
                                Image(systemName: t.symbol).font(.caption)
                                Text(t.name).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .padding(.horizontal, 6)
                            .foregroundStyle(type == t ? Palette.inkText : .primary)
                            .background(type == t ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(Color(.tertiarySystemFill)), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(type == t ? .isSelected : [])
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    TextField(type == .immobilie ? "Name, z. B. Wohnung Lindenstraße" : "Name (optional)", text: $name)
                    HStack {
                        Text("Aktueller Wert")
                        TextField("250.000", text: $valueText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                        Text("€").foregroundStyle(.secondary)
                    }
                    if type.hasDebt {
                        HStack {
                            Text("Verbindlichkeiten")
                            TextField("0", text: $debtText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                            Text("€").foregroundStyle(.secondary)
                        }
                    }
                    TextField("Notiz (optional)", text: $note)
                } footer: {
                    if let error {
                        Text(error).foregroundStyle(Palette.negative)
                    } else if type.hasDebt {
                        Text("Verbindlichkeiten = aktuelle Restschuld des Darlehens. Aktualisiere die Werte ab und zu, dann entsteht ein Verlauf.")
                    } else {
                        Text("Aktualisiere den Wert ab und zu, dann entsteht ein Verlauf.")
                    }
                }

                if let a = asset, a.history.count > 1 {
                    Section("Verlauf") {
                        ForEach(a.history.sorted { $0.date > $1.date }.prefix(8), id: \.self) { p in
                            HStack {
                                Text(p.date.formatted(.dateTime.day().month(.abbreviated).year().locale(Fmt.de)))
                                Spacer()
                                Text(Fmt.eur(p.value - p.debt)).monospacedDigit()
                            }
                            .font(.subheadline)
                        }
                    }
                }

                if asset != nil {
                    Section {
                        Button("Vermögenswert löschen", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(asset == nil ? "Neuer Vermögenswert" : "Vermögenswert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.fontWeight(.semibold) }
            }
            .confirmationDialog("Vermögenswert löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    if let a = asset { context.delete(a); try? context.save() }
                    dismiss()
                }
            }
        }
    }

    private func save() {
        guard let value = Fmt.parse(valueText), value >= 0 else {
            error = "Bitte den aktuellen Wert eingeben, z. B. 250.000."
            return
        }
        let debtTrim = debtText.trimmingCharacters(in: .whitespaces)
        let debt = type.hasDebt ? (debtTrim.isEmpty ? 0 : Fmt.parse(debtTrim) ?? -1) : 0
        guard debt >= 0 else {
            error = "Bitte die Restschuld als Zahl eingeben, oder 0, wenn nichts mehr offen ist."
            return
        }
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let trimmedNote = note.trimmingCharacters(in: .whitespaces)
        if let a = asset {
            a.type = type
            a.name = trimmedName
            a.note = trimmedNote
            a.record(value: value, debt: debt)
        } else {
            if demo {
                Store.wipe(context)
                startSavings = 0
                demo = false
            }
            context.insert(Asset(type: type, name: trimmedName, value: value, debt: debt, note: trimmedNote))
        }
        try? context.save()
        dismiss()
    }
}
