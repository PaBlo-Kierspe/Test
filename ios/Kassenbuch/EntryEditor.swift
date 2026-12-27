import SwiftUI
import SwiftData

struct EntryEditor: View {
    let target: EditorTarget
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var state
    @AppStorage("demoActive") private var demo = false
    @AppStorage("startSavings") private var startSavings = 0.0

    @State private var kind: Kind
    @State private var cat: Cat
    @State private var amountText: String
    @State private var date: Date
    @State private var note: String
    @State private var repeatMonthly = false
    @State private var passive: Bool
    /// Hat der Nutzer den Haken selbst gesetzt? Dann nicht mehr automatisch umstellen.
    @State private var passiveTouched = false
    @State private var confirmDelete = false
    @State private var error: String?
    @FocusState private var amountFocused: Bool

    init(target: EditorTarget, defaultDate: Date) {
        self.target = target
        switch target {
        case .new(let k):
            _kind = State(initialValue: k)
            _cat = State(initialValue: k.categories[0])
            _amountText = State(initialValue: "")
            _date = State(initialValue: defaultDate)
            _note = State(initialValue: "")
            _passive = State(initialValue: k == .income && k.categories[0].isPassive)
        case .edit(let e):
            _kind = State(initialValue: e.kind)
            _cat = State(initialValue: e.cat)
            _amountText = State(initialValue: Fmt.number(e.amount))
            _date = State(initialValue: e.date)
            _note = State(initialValue: e.note)
            _passive = State(initialValue: e.isPassive)
            _passiveTouched = State(initialValue: e.passiveFlag != nil)
        }
    }

    private var editing: Entry? {
        if case .edit(let e) = target { return e }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Art", selection: $kind) {
                        ForEach(Kind.allCases) { Text($0.single).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        TextField("0,00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 40, weight: .bold))
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.5)
                            .focused($amountFocused)
                        Text("€").font(.title.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                } header: {
                    Text("Betrag")
                } footer: {
                    if let error { Text(error).foregroundStyle(Palette.negative) }
                }

                Section("Kategorie") {
                    ChipGrid(items: kind.categories) { c in
                        Button { cat = c } label: {
                            HStack(spacing: 6) {
                                Image(systemName: c.symbol).font(.caption)
                                Text(c.name).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .padding(.horizontal, 6)
                            .foregroundStyle(cat == c ? Palette.inkText : .primary)
                            .background(cat == c ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(Color(.tertiarySystemFill)), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(cat == c ? .isSelected : [])
                    }
                    .padding(.vertical, 4)
                }

                if kind == .income {
                    Section {
                        Toggle(isOn: Binding(get: { passive }, set: { passive = $0; passiveTouched = true })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Passive Einnahme")
                                Text("zählt zu „davon passiv“ und zum Ziel").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    DatePicker("Datum", selection: $date, displayedComponents: .date)
                    TextField("Notiz (optional)", text: $note)
                    if editing?.ruleID != nil {
                        Label("Monatliche Buchung", systemImage: "repeat").foregroundStyle(.secondary)
                    } else {
                        Toggle("Jeden Monat wiederholen", isOn: $repeatMonthly)
                    }
                } footer: {
                    if editing?.ruleID != nil {
                        Text("Verlegst du das Datum nach vorne, werden die Monate bis heute automatisch nachgebucht.")
                    } else {
                        Text("Für feste Posten wie Gehalt, Miete oder Sparplan. Die Buchung wird dann jeden Monat bis heute angelegt, auch rückwirkend.")
                    }
                }

                if editing != nil {
                    Section {
                        Button("Buchung löschen", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(editing == nil ? "Neue Buchung" : "Buchung bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.fontWeight(.semibold) }
            }
            .onChange(of: kind) { _, k in
                if cat.kind != k { cat = k.categories[0] }
                if !passiveTouched { passive = k == .income && cat.isPassive }
            }
            .onChange(of: cat) { _, c in
                if !passiveTouched { passive = c.kind == .income && c.isPassive }
            }
            .confirmationDialog("Buchung wirklich löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    if let e = editing { context.delete(e); try? context.save() }
                    dismiss()
                }
            }
            .onAppear { if editing == nil { amountFocused = true } }
        }
        .presentationDragIndicator(.visible)
    }

    private func save() {
        guard let value = Fmt.parse(amountText), value > 0 else {
            error = "Bitte einen Betrag größer als 0 eingeben, z. B. 12,50."
            return
        }
        let amount = (value * 100).rounded() / 100
        let trimmed = note.trimmingCharacters(in: .whitespaces)
        let passiveFlag: Bool? = kind == .income ? passive : nil

        if let e = editing {
            e.kind = kind
            e.cat = cat
            e.amount = amount
            e.date = date
            e.note = trimmed
            e.passiveFlag = passiveFlag
            if let rid = e.ruleID,
               let rule = try? context.fetch(FetchDescriptor<RecurringRule>(predicate: #Predicate { $0.uid == rid })).first {
                rule.kindRaw = kind.rawValue
                rule.catRaw = cat.rawValue
                rule.amount = amount
                rule.note = trimmed
                rule.passiveFlag = passiveFlag
                rule.day = Calendar.current.component(.day, from: date)
                // Startdatum nach vorne verlegt: fehlende Monate davor nachbuchen
                let own = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.ruleID == rid }))) ?? []
                let first = own.filter { $0.uid != e.uid }.map { YM($0.date) }.min() ?? YM.now.adding(1)
                var ym = YM(date).adding(1)
                while ym < first && ym <= .now {
                    context.insert(Entry(kind: kind, cat: cat, amount: amount, date: ym.date(day: rule.day),
                                         note: trimmed, ruleID: rid, passive: passiveFlag))
                    ym = ym.adding(1)
                }
            } else if repeatMonthly {
                // Wiederholung nachträglich eingeschaltet
                let rule = RecurringRule(kind: kind, cat: cat, amount: amount, note: trimmed,
                                         day: Calendar.current.component(.day, from: date),
                                         nextMonth: YM(date).adding(1).firstDay, passive: passiveFlag)
                context.insert(rule)
                e.ruleID = rule.uid
            }
        } else {
            if demo {
                Store.wipe(context)
                startSavings = 0
                demo = false
            }
            var ruleID: UUID? = nil
            if repeatMonthly {
                let ym = YM(date)
                let rule = RecurringRule(kind: kind, cat: cat, amount: amount, note: trimmed,
                                         day: Calendar.current.component(.day, from: date),
                                         nextMonth: ym.adding(1).firstDay, passive: passiveFlag)
                context.insert(rule)
                ruleID = rule.uid
            }
            context.insert(Entry(kind: kind, cat: cat, amount: amount, date: date, note: trimmed, ruleID: ruleID, passive: passiveFlag))
        }
        try? context.save()
        Recurring.materialize(context)
        // Bei monatlichen Buchungen in der Vergangenheit den heutigen Stand zeigen
        let monthly = editing?.ruleID != nil || repeatMonthly
        state.month = monthly && YM(date) < .now ? .now : YM(date)
        dismiss()
    }
}
