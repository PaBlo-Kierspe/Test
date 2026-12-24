import Foundation
import StoreKit
import SwiftUI

/// Einmaliger In-App-Kauf (Pro) „Finanziell Frei Pro“ (StoreKit 2).
///
/// Die Produkt-ID muss genau so in App Store Connect angelegt werden
/// (Typ: „Nicht verbrauchbar“ / Non-Consumable).
@MainActor
@Observable
final class ProStore {
    static let productID = "finanziellfrei.pro"

    private(set) var product: Product?
    private(set) var isPro: Bool = UserDefaults.standard.bool(forKey: "isPro")
    private(set) var busy = false
    var message: String?

    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                if case .verified(let t) = result {
                    await t.finish()
                    await self?.refresh()
                }
            }
        }
        #if DEBUG
        if ScreenshotMode.forcePro { isPro = true }
        #endif
        Task { await load() }
    }

    #if DEBUG
    /// Für Screenshots im Test-Build
    private var forcedPro: Bool { ScreenshotMode.forcePro }
    #else
    private var forcedPro: Bool { false }
    #endif

    /// Preis in der Landeswährung, z. B. „9,99 €“.
    var priceText: String { product?.displayPrice ?? "" }

    func load() async {
        if product == nil {
            product = try? await Product.products(for: [Self.productID]).first
        }
        await refresh()
    }

    /// Prüft, ob der Kauf auf diesem Apple-Account besteht.
    func refresh() async {
        var owned = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil {
                owned = true
            }
        }
        setPro(owned)
    }

    func buy() async {
        if product == nil { await load() }
        guard let product else {
            message = "Der App Store ist gerade nicht erreichbar. Bitte versuche es später noch einmal."
            return
        }
        busy = true
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let t) = verification {
                    await t.finish()
                    setPro(true)
                    message = "Danke! Pro ist jetzt freigeschaltet."
                } else {
                    message = "Der Kauf konnte nicht bestätigt werden."
                }
            case .pending:
                message = "Der Kauf wartet noch auf Bestätigung (z. B. durch „Kaufen bitten“)."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = "Der Kauf hat nicht geklappt: \(error.localizedDescription)"
        }
    }

    /// „Käufe wiederherstellen“: Pflicht im App Store.
    func restore() async {
        busy = true
        defer { busy = false }
        try? await AppStore.sync()
        await refresh()
        message = isPro ? "Pro wurde wiederhergestellt." : "Auf diesem Apple-Account wurde kein Pro-Kauf gefunden."
    }

    private func setPro(_ value: Bool) {
        let value = value || forcedPro
        isPro = value
        UserDefaults.standard.set(value, forKey: "isPro")
    }
}

/// Was Pro freischaltet. Grundfunktionen bleiben kostenlos.
enum ProFeature: String, Identifiable, CaseIterable {
    case assets, goals, homeGoals, csv, lock

    var id: String { rawValue }

    var title: String {
        switch self {
        case .assets: return "Vermögenswerte & Gesamtvermögen"
        case .goals: return "Unbegrenzt viele Sparziele"
        case .homeGoals: return "Ziele für Vermögen & passive Einnahmen"
        case .csv: return "Export für Excel & Numbers"
        case .lock: return "Sperre mit Face ID"
        }
    }

    var detail: String {
        switch self {
        case .assets: return "Immobilien mit Restschuld, Gold, Depot, Krypto … mit Verlauf"
        case .goals: return "Kostenlos ist ein Sparziel enthalten"
        case .homeGoals: return "Mit Prognose, wann du dein Ziel erreichst"
        case .csv: return "Alle Buchungen als Tabelle"
        case .lock: return "Deine Finanzen bleiben privat"
        }
    }

    var symbol: String {
        switch self {
        case .assets: return "building.columns.fill"
        case .goals: return "target"
        case .homeGoals: return "flag.checkered"
        case .csv: return "tablecells"
        case .lock: return "faceid"
        }
    }

    /// Kostenlos enthaltene Sparziele
    static let freeGoals = 1
}

// MARK: - Kaufseite

struct PaywallView: View {
    @Environment(ProStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var highlight: ProFeature? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(Palette.inkText)
                            .frame(width: 72, height: 72)
                            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        Text("Finanziell Frei Pro").font(.title.bold())
                        Text("Einmal kaufen, für immer nutzen. Kein Abo.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    VStack(spacing: 0) {
                        ForEach(ProFeature.allCases) { f in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: f.symbol)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(f == highlight ? Palette.inkText : Palette.saving)
                                    .frame(width: 36, height: 36)
                                    .background(f == highlight ? AnyShapeStyle(Palette.saving) : AnyShapeStyle(Palette.saving.opacity(0.14)),
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.title).font(.body.weight(.semibold))
                                    Text(f.detail).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 10)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    Text("Kostenlos bleiben: Einnahmen, Ausgaben, Ersparnisse, passive Einnahmen, Jahresübersicht, monatliche Buchungen, ein Sparziel und das Backup.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)

                    if store.isPro {
                        Label("Pro ist freigeschaltet", systemImage: "checkmark.seal.fill")
                            .font(.headline).foregroundStyle(Palette.income)
                    } else {
                        Button {
                            Task { await store.buy() }
                        } label: {
                            Group {
                                if store.busy {
                                    ProgressView().tint(Palette.inkText)
                                } else {
                                    Text(store.priceText.isEmpty ? "Pro freischalten" : "Pro freischalten · \(store.priceText)")
                                }
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .foregroundStyle(Palette.inkText)
                            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .disabled(store.busy)

                        Button("Käufe wiederherstellen") { Task { await store.restore() } }
                            .font(.subheadline)
                            .disabled(store.busy)
                    }

                    HStack(spacing: 18) {
                        Link("Datenschutz", destination: Legal.privacyURL)
                        Link("Nutzungsbedingungen", destination: Legal.termsURL)
                    }
                    .font(.footnote)
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } }
            }
            .alert(store.message ?? "", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
                Button("OK", role: .cancel) {
                    if store.isPro { dismiss() }
                }
            }
            .task { await store.load() }
        }
    }
}

/// Kleines Schloss-Element für gesperrte Pro-Funktionen.
struct ProBadge: View {
    var body: some View {
        Label("PRO", systemImage: "lock.fill")
            .font(.system(size: 10, weight: .bold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(Palette.inkText)
            .background(Palette.ink, in: Capsule())
    }
}

enum Legal {
    static let privacyURL = URL(string: "https://pablo-kierspe.github.io/Test/datenschutz.html")!
    static let supportURL = URL(string: "https://pablo-kierspe.github.io/Test/support.html")!
    /// Standard-Lizenzvertrag von Apple (EULA)
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}
