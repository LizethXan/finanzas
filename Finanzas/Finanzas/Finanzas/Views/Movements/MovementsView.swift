import SwiftUI
import SwiftData

/// Filtros del historial de movimientos.
struct MovementFilter: Equatable {
    enum DateMode: String, CaseIterable, Identifiable {
        case all, month, range
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "Todo"
            case .month: return "Mes"
            case .range: return "Rango"
            }
        }
    }

    enum Scope: Hashable {
        case all
        case cash
        case cards
        case account(UUID)
    }

    var dateMode: DateMode = .all
    var month: Date = DateUtils.startOfMonth(Date())
    var from: Date = DateUtils.addMonths(-1, to: DateUtils.startOfDay(Date()))
    var to: Date = DateUtils.startOfDay(Date())
    var type: MovementType?
    var categoryID: UUID?
    var scope: Scope = .all

    var isActive: Bool {
        dateMode != .all || type != nil || categoryID != nil || scope != .all
    }

    func matches(_ movement: Movement, accounts: [UUID: Account]) -> Bool {
        switch dateMode {
        case .all:
            break
        case .month:
            guard DateUtils.isSameMonth(movement.date, month) else { return false }
        case .range:
            let start = DateUtils.startOfDay(min(from, to))
            let end = DateUtils.addDays(1, to: DateUtils.startOfDay(max(from, to)))
            guard movement.date >= start && movement.date < end else { return false }
        }
        if let type, movement.type != type { return false }
        if let categoryID, movement.categoryID != categoryID { return false }
        let involved = [movement.accountID, movement.toAccountID].compactMap { $0 }
        switch scope {
        case .all:
            return true
        case .cash:
            return involved.contains { accounts[$0]?.kind == .cash }
        case .cards:
            return involved.contains { id in
                guard let kind = accounts[id]?.kind else { return false }
                return kind != .cash
            }
        case let .account(id):
            return involved.contains(id)
        }
    }
}

/// Historial completo de movimientos con filtros.
struct MovementsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Query(sort: \Movement.date, order: .reverse) private var movements: [Movement]
    @Query private var accounts: [Account]
    @Query(sort: \SpendingCategory.sortOrder) private var categories: [SpendingCategory]
    @State private var filter = MovementFilter()
    @State private var showFilters = false
    @State private var searchText = ""
    @State private var movementToDelete: Movement?
    @State private var feedback = ActionFeedback()

    var body: some View {
        NavigationStack {
            let accountMap = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let categoryMap = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let query = searchText.trimmed.lowercased()
            let filtered = movements.filter { movement in
                guard filter.matches(movement, accounts: accountMap) else { return false }
                guard !query.isEmpty else { return true }
                return movement.title.lowercased().contains(query) ||
                    movement.notes.lowercased().contains(query) ||
                    (movement.categoryID.flatMap { categoryMap[$0]?.name.lowercased() }?.contains(query) ?? false)
            }
            let totals = StatisticsCalculator.totals(filtered, from: .distantPast, to: .distantFuture)
            let groups = Dictionary(grouping: filtered) { DateUtils.startOfDay($0.date) }
            let days = groups.keys.sorted(by: >)

            List {
                Section {
                    HStack(spacing: 0) {
                        summaryColumn(title: "Ingresos", money: totals.income, color: Theme.primary)
                        Divider().frame(height: 36)
                        summaryColumn(title: "Gastos", money: totals.expense, color: Theme.textPrimary)
                        Divider().frame(height: 36)
                        summaryColumn(title: "Balance", money: totals.income - totals.expense, color: (totals.income - totals.expense).isNegative ? Theme.negative : Theme.textPrimary)
                    }
                    .padding(.vertical, 4)
                    if filter.isActive {
                        HStack {
                            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                                .foregroundStyle(Theme.primary)
                            Text(filterDescription(accountMap: accountMap, categoryMap: categoryMap))
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(2)
                            Spacer()
                            Button("Limpiar") {
                                withAnimation { filter = MovementFilter() }
                            }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.primary)
                        }
                    }
                } footer: {
                    Text("Las transferencias, ajustes y préstamos no cuentan como ingresos ni gastos.")
                }

                if filtered.isEmpty {
                    Section {
                        EmptyStateView(
                            icon: "list.bullet.rectangle",
                            title: movements.isEmpty ? "Aún no hay movimientos" : "Sin resultados",
                            message: movements.isEmpty ? "Registra ingresos, gastos o transferencias con el botón +." : "Prueba con otros filtros."
                        )
                    }
                } else {
                    ForEach(days, id: \.self) { day in
                        Section(dayHeader(day)) {
                            ForEach(groups[day] ?? []) { movement in
                                Button {
                                    router.sheet = .editMovement(movement)
                                } label: {
                                    MovementRow(
                                        movement: movement,
                                        category: movement.categoryID.flatMap { categoryMap[$0] },
                                        accountName: movement.accountID.flatMap { accountMap[$0]?.name },
                                        destinationName: movement.toAccountID.flatMap { accountMap[$0]?.name }
                                    )
                                }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button(role: .destructive) {
                                        movementToDelete = movement
                                    } label: {
                                        Label("Eliminar", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }

                Section {
                    Color.clear.frame(height: 60)
                }
                .listRowBackground(Color.clear)
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Movimientos")
            .searchable(text: $searchText, prompt: "Buscar")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showFilters = true
                    } label: {
                        Image(systemName: filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Filtros")
                }
            }
            .sheet(isPresented: $showFilters) {
                MovementFilterView(filter: $filter, accounts: accounts, categories: categories)
            }
            .confirmationDialog(
                "Eliminar movimiento",
                isPresented: Binding(get: { movementToDelete != nil }, set: { if !$0 { movementToDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("Eliminar", role: .destructive) {
                    if let movement = movementToDelete {
                        feedback.run { _ in try LedgerService(context: context).delete(movement) }
                    }
                    movementToDelete = nil
                }
                Button("Cancelar", role: .cancel) { movementToDelete = nil }
            } message: {
                Text("Los saldos y compromisos se recalcularán automáticamente.")
            }
            .actionFeedback(feedback)
            .quickAddOverlay()
        }
    }

    private func dayHeader(_ day: Date) -> String {
        let offset = DateUtils.daysBetween(Date(), day)
        if (-6...1).contains(offset) {
            return "\(DateText.relative(day)) · \(DateText.dayMonth(day))"
        }
        return DateText.longDay(day)
    }

    private func summaryColumn(title: String, money: Money, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            MoneyText(money: money, font: .smallAmount, color: color)
        }
        .frame(maxWidth: .infinity)
    }

    private func filterDescription(accountMap: [UUID: Account], categoryMap: [UUID: SpendingCategory]) -> String {
        var parts: [String] = []
        switch filter.dateMode {
        case .all: break
        case .month: parts.append(DateText.monthYear(filter.month))
        case .range: parts.append("\(DateText.dayMonth(filter.from)) – \(DateText.dayMonth(filter.to))")
        }
        if let type = filter.type { parts.append(type.title) }
        if let id = filter.categoryID, let category = categoryMap[id] { parts.append(category.name) }
        switch filter.scope {
        case .all: break
        case .cash: parts.append("Efectivo")
        case .cards: parts.append("Tarjetas y cuentas")
        case let .account(id): parts.append(accountMap[id]?.name ?? "Cuenta")
        }
        return parts.joined(separator: " · ")
    }
}

/// Hoja de filtros.
struct MovementFilterView: View {
    @Binding var filter: MovementFilter
    let accounts: [Account]
    let categories: [SpendingCategory]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Fecha") {
                    Picker("Periodo", selection: $filter.dateMode) {
                        ForEach(MovementFilter.DateMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    if filter.dateMode == .month {
                        HStack {
                            Button {
                                filter.month = DateUtils.addMonths(-1, to: filter.month)
                            } label: {
                                Image(systemName: "chevron.left")
                            }
                            .buttonStyle(.borderless)
                            Spacer()
                            Text(DateText.monthYear(filter.month))
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Button {
                                filter.month = DateUtils.addMonths(1, to: filter.month)
                            } label: {
                                Image(systemName: "chevron.right")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    if filter.dateMode == .range {
                        DatePicker("Desde", selection: $filter.from, displayedComponents: .date)
                        DatePicker("Hasta", selection: $filter.to, displayedComponents: .date)
                    }
                }

                Section("Tipo de movimiento") {
                    Picker("Tipo", selection: $filter.type) {
                        Text("Todos").tag(MovementType?.none)
                        ForEach(MovementType.allCases) { type in
                            Text(type.title).tag(MovementType?.some(type))
                        }
                    }
                }

                Section("Categoría") {
                    CategoryPicker(categories: categories, selection: $filter.categoryID)
                }

                Section("Medio de pago") {
                    Picker("Medio", selection: $filter.scope) {
                        Text("Todos").tag(MovementFilter.Scope.all)
                        Text("Solo efectivo").tag(MovementFilter.Scope.cash)
                        Text("Solo tarjetas y cuentas").tag(MovementFilter.Scope.cards)
                        ForEach(accounts.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }) { account in
                            Text(account.name).tag(MovementFilter.Scope.account(account.id))
                        }
                    }
                }

                Section {
                    Button("Quitar filtros", role: .destructive) {
                        filter = MovementFilter()
                    }
                }
            }
            .navigationTitle("Filtros")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
