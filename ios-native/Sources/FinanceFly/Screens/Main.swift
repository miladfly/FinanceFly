import SwiftUI

/// The four tabs, the pushed screens, the forms and the toast.
struct MainView: View {
    @EnvironmentObject private var model: AppModel
    @State private var visited: Set<AppTab> = [.home]
    @State private var quickOpen = false
    @State private var next: SheetRoute?
    @ObservedObject private var lock = AppLock.shared
    @AppStorage("askedFaceID") private var askedLock = false
    @State private var offerLock = false

    var body: some View {
        ZStack(alignment: .bottom) {
            tabStack(.home) { DashboardScreen() }
            tabStack(.contracts) { ContractsScreen() }
            tabStack(.invoices) { InvoicesScreen() }
            tabStack(.more) { MoreScreen() }
            AppTabBar(selected: model.tab, onSelect: select, onPlus: { quickOpen = true })
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .sheet(item: $model.sheet) { route in
            SheetHost(route: route).environmentObject(model)
        }
        .sheet(isPresented: $quickOpen, onDismiss: openNext) {
            QuickSheet { route in
                next = route
                quickOpen = false
            }
            .presentationDetents([.height(560)])
            .presentationDragIndicator(.visible)
        }
        .overlay(alignment: .top) { ToastView() }
        .task(id: model.version) { await model.refreshBasics() }
        .onChange(of: model.tab) { _, tab in visited.insert(tab) }
        .onAppear { offerLock = !askedLock && !lock.enabled && lock.biometryAvailable }
        .alert("ورود با \(lock.biometryName) فعال شود؟", isPresented: $offerLock) {
            Button("فعال کن") {
                askedLock = true
                Task { if await lock.authenticate(reason: "فعال‌سازی قفل برنامه") { lock.enabled = true } }
            }
            Button("بعداً", role: .cancel) { askedLock = true }
        } message: {
            Text("برنامه موقع باز شدن قفل می‌شود. بعداً از «بیشتر» هم می‌توانید آن را تغییر دهید.")
        }
    }

    private func openNext() {
        guard let route = next else { return }
        next = nil
        model.sheet = route
    }

    private func select(_ tab: AppTab) {
        if model.tab == tab {
            model.paths[tab] = []
        } else {
            model.tab = tab
        }
    }

    @ViewBuilder
    private func tabStack<Root: View>(_ tab: AppTab, @ViewBuilder _ root: () -> Root) -> some View {
        if visited.contains(tab) || model.tab == tab {
            NavigationStack(path: model.path(tab)) {
                root().navigationDestination(for: Route.self) { RouteView(route: $0) }
            }
            .opacity(model.tab == tab ? 1 : 0)
            .allowsHitTesting(model.tab == tab)
            .accessibilityHidden(model.tab != tab)
        }
    }
}

struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .party(let id): PartyDetailScreen(partyId: id)
        case .invoice(let id): InvoiceDetailScreen(invoiceId: id, isQuote: false)
        case .quote(let id): InvoiceDetailScreen(invoiceId: id, isQuote: true)
        case .invoiceList(let contractId, let partyId, let title): InvoiceSublist(contractId: contractId, partyId: partyId, title: title)
        case .parties(let filter): PartiesScreen(initialFilter: filter)
        case .payments: PaymentsScreen()
        case .quotes: QuotesScreen()
        case .partners: PartnersScreen()
        case .cheques: ChequesScreen()
        case .settings: SettingsScreen()
        }
    }
}

struct SheetHost: View {
    let route: SheetRoute

    var body: some View {
        switch route {
        case .payment(let seed): PaymentEditor(seed: seed)
        case .invoice(let seed): InvoiceEditor(seed: seed)
        case .contract(let contract, let partyId): ContractEditor(contract: contract, partyId: partyId)
        case .party(let party, let kind): PartyEditor(party: party, kind: kind)
        case .partner(let partner): PartnerEditor(partner: partner)
        case .settlement(let seed): SettlementEditor(seed: seed)
        }
    }
}

struct ToastView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            if let toast = model.toast {
                HStack(spacing: 8) {
                    Image(systemName: toast.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(toast.isError ? Theme.red : Theme.green)
                    Text(toast.text).ff(.subheadline, .semibold).foregroundStyle(Theme.ink)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.border))
                .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: toast.id) {
                    try? await Task.sleep(nanoseconds: toast.isError ? 4_500_000_000 : 2_300_000_000)
                    if model.toast == toast { model.toast = nil }
                }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: model.toast)
    }
}
