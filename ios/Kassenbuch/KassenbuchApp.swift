import SwiftUI
import SwiftData
import LocalAuthentication

@main
struct KassenbuchApp: App {
    @State private var store = ProStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(\.locale, Fmt.de)
        }
        .modelContainer(for: [Entry.self, RecurringRule.self, SavingsGoal.self, Asset.self])
    }
}

// MARK: - Gemeinsamer Zustand der Oberfläche

enum AppTab: Hashable { case overview, entries, year, savings, more }

enum ListFilter: Hashable, CaseIterable {
    case all, income, passive, expense, saving

    var title: String {
        switch self {
        case .all: return "Alle"
        case .income: return "Einnahmen"
        case .passive: return "Passive Einnahmen"
        case .expense: return "Ausgaben"
        case .saving: return "Ersparnisse"
        }
    }

    func matches(_ e: Entry) -> Bool {
        switch self {
        case .all: return true
        case .income: return e.kind == .income
        case .passive: return e.isPassive
        case .expense: return e.kind == .expense
        case .saving: return e.kind == .saving
        }
    }

    static func from(_ kind: Kind) -> ListFilter {
        switch kind {
        case .income: return .income
        case .expense: return .expense
        case .saving: return .saving
        }
    }
}

enum EditorTarget: Identifiable {
    case new(Kind)
    case edit(Entry)

    var id: String {
        switch self {
        case .new(let k): return "new-\(k.rawValue)"
        case .edit(let e): return e.uid.uuidString
        }
    }
}

/// Anfrage, die Kaufseite zu zeigen (optional mit hervorgehobener Funktion).
struct PaywallRequest: Identifiable {
    let id = UUID()
    var feature: ProFeature?
}

@Observable
final class AppState {
    var paywall: PaywallRequest?

    var month = YM.now
    var year = YM.now.year
    var tab: AppTab = .overview
    var filter: ListFilter = .all
    var editor: EditorTarget?

    var defaultDate: Date { month == .now ? Date() : month.firstDay }

    var defaultKind: Kind {
        switch tab {
        case .savings: return .saving
        case .entries:
            switch filter {
            case .income, .passive: return .income
            case .saving: return .saving
            default: return .expense
            }
        default: return .expense
        }
    }
}

// MARK: - App-Sperre (Face ID / Code)

@Observable
final class AppLock {
    var locked = false
    private var busy = false

    func unlock() {
        guard !busy else { return }
        let ctx = LAContext()
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            locked = false
            return
        }
        busy = true
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Finanziell Frei entsperren") { ok, _ in
            DispatchQueue.main.async {
                self.busy = false
                if ok { self.locked = false }
            }
        }
    }
}

// MARK: - Hauptansicht

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(ProStore.self) private var store
    @State private var state = AppState()
    @State private var lock = AppLock()
    @AppStorage("seeded") private var seeded = false
    @AppStorage("demoActive") private var demo = false
    @AppStorage("lockEnabled") private var lockEnabled = false
    @AppStorage("startSavings") private var startSavings = 0.0

    var body: some View {
        @Bindable var s = state
        TabView(selection: $s.tab) {
            OverviewView()
                .tabItem { Label("Übersicht", systemImage: "chart.pie") }
                .tag(AppTab.overview)
            EntriesView()
                .tabItem { Label("Buchungen", systemImage: "list.bullet") }
                .tag(AppTab.entries)
            YearView()
                .tabItem { Label("Jahr", systemImage: "tablecells") }
                .tag(AppTab.year)
            SavingsView()
                .tabItem { Label("Sparen", systemImage: "banknote") }
                .tag(AppTab.savings)
            SettingsView()
                .tabItem { Label("Mehr", systemImage: "gearshape") }
                .tag(AppTab.more)
        }
        .overlay(alignment: .bottomTrailing) {
            if state.tab != .more {
                Button {
                    state.editor = .new(state.defaultKind)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Palette.inkText)
                        .frame(width: 58, height: 58)
                        .background(Palette.ink, in: Circle())
                        .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
                }
                .accessibilityLabel("Neue Buchung")
                .padding(.trailing, 18)
                .padding(.bottom, 62)
            }
        }
        .environment(state)
        .sheet(item: $s.editor) { target in
            EntryEditor(target: target, defaultDate: state.defaultDate)
                .environment(state)
                .environment(\.locale, Fmt.de)
        }
        .sheet(item: $s.paywall) { req in
            PaywallView(highlight: req.feature)
                .environment(store)
                .environment(\.locale, Fmt.de)
        }
        .overlay {
            if lockActive && (lock.locked || phase != .active) {
                LockScreen(lock: lock)
            }
        }
        .task {
            if !seeded {
                let count = (try? context.fetchCount(FetchDescriptor<Entry>())) ?? 0
                if count == 0 {
                    DemoData.insert(into: context)
                    startSavings = DemoData.startSavings
                    demo = true
                }
                seeded = true
            }
            Recurring.materialize(context)
            #if DEBUG
            ScreenshotMode.apply(to: state)
            #endif
            if lockActive {
                lock.locked = true
                lock.unlock()
            }
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .background && lockActive { lock.locked = true }
            if newPhase == .active {
                Recurring.materialize(context)
                if lockActive && lock.locked { lock.unlock() }
            }
        }
    }
}

#if DEBUG
/// Nur im Test-Build: steuert die App für automatische App-Store-Screenshots.
/// Start-Argumente: -screenTab overview|entries|year|savings|more, -screenPaywall
enum ScreenshotMode {
    static var args: [String] { ProcessInfo.processInfo.arguments }
    static var forcePro: Bool { args.contains("-screenPro") }

    static func apply(to state: AppState) {
        if let i = args.firstIndex(of: "-screenTab"), i + 1 < args.count {
            switch args[i + 1] {
            case "entries": state.tab = .entries
            case "year": state.tab = .year
            case "savings": state.tab = .savings
            case "more": state.tab = .more
            default: state.tab = .overview
            }
        }
        if args.contains("-screenPaywall") { state.paywall = PaywallRequest(feature: .assets) }
    }
}
#endif

extension RootView {
    /// Die Sperre ist eine Pro-Funktion.
    private var lockActive: Bool { lockEnabled && store.isPro }
}

struct LockScreen: View {
    let lock: AppLock

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "lock.fill").font(.system(size: 44))
                Text("Finanziell Frei ist gesperrt").font(.title3.bold())
                if lock.locked {
                    Button("Entsperren") { lock.unlock() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}
