import SwiftUI
import SwiftData

// MARK: - Detalle

struct ObligationDetailView: View {
    let obligationID: UUID

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var obligations: [Obligation]
    @Query(sort: \ScheduledPayment.dueDate, order: .reverse) private var payments: [ScheduledPayment]
    @Query private var accounts: [Account]
    @Query private var categories: [SpendingCategory]
    @State private var showEdit = false
    @State private var paymentToPay: ScheduledPayment?
    @State private var confirmCancel = false
    @State private var confirmDelete = false
    @State private var feedback = ActionFeedback()

    private var obligation: Obligation? { obligations.first { $0.id == obligationID } }

    var body: some View {
        Group {
            if let obligation {
                content(obligation)
            } else {
                EmptyStateView(icon: "questionmark.circle", title: "El registro ya no existe")
            }
        }
        .screenBackground()
        .actionFeedback(feedback)
    }

    @ViewBuilder
    private func content(_ obligation: Obligation) -> some View {
        let own = payments.filter { $0.obligationID == obligation.id }
        let next = own.filter { $0.status == .pending }.min { $0.dueDate < $1.dueDate }
        let history = own.filter { $0.status != .pending }
        let account = accounts.first { $0.id == obligation.paymentAccountID }
        let category = categories.first { $0.id == obligation.categoryID }

        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(obligation.kind.title)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        StatusBadge(text: obligation.status.title, color: obligation.status == .active ? Theme.primary : Theme.textSecondary)
                    }
                    MoneyText(money: obligation.amount, font: .largeAmount)
                    Text(obligation.frequencyDescription)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    if let next {
                        Divider()
                        HStack {
                            Text(next.isDue() ? "Vencido, por confirmar" : "Próximo cobro")
                                .font(.subheadline)
                                .foregroundStyle(next.isDue() ? Theme.warning : Theme.textSecondary)
                            Spacer()
                            Text(DateText.dayMonthYear(next.dueDate))
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    if obligation.kind == .subscription && obligation.frequency != .once {
                        Divider()
                        BreakdownLine(title: "Equivalente mensual", money: StatisticsCalculator.monthlyEquivalent(amount: obligation.amount, rule: obligation.rule))
                        BreakdownLine(title: "Total anual estimado", money: StatisticsCalculator.annualEquivalent(amount: obligation.amount, rule: obligation.rule))
                    }
                }
                .padding(.vertical, 6)
            }

            Section("Datos") {
                LabeledContent("Fecha de inicio", value: DateText.dayMonthYear(obligation.startDate))
                if let endDate = obligation.endDate {
                    LabeledContent("Finaliza", value: DateText.dayMonthYear(endDate))
                }
                if let cancelledAt = obligation.cancelledAt, obligation.status == .cancelled {
                    LabeledContent("Cancelación", value: DateText.dayMonthYear(cancelledAt))
                }
                LabeledContent("Medio de pago", value: account?.name ?? "Sin asignar")
                LabeledContent("Categoría", value: category?.name ?? "Sin categoría")
                LabeledContent("Pago automático", value: obligation.autoPay ? "Sí" : "Confirmar manualmente")
                if !obligation.notes.isEmpty {
                    Text(obligation.notes)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            Section {
                if let next {
                    Button {
                        paymentToPay = next
                    } label: {
                        Label(next.isDue() ? "Registrar pago vencido" : "Pagar por adelantado", systemImage: "checkmark.circle")
                    }
                }
                Button {
                    showEdit = true
                } label: {
                    Label("Editar", systemImage: "pencil")
                }
                switch obligation.status {
                case .active:
                    Button {
                        feedback.run { _ in try ObligationService(context: context).pause(obligation) }
                    } label: {
                        Label("Pausar", systemImage: "pause.circle")
                    }
                    Button(role: .destructive) {
                        confirmCancel = true
                    } label: {
                        Label("Cancelar", systemImage: "xmark.circle")
                    }
                case .paused:
                    Button {
                        feedback.run { _ in try ObligationService(context: context).resume(obligation) }
                    } label: {
                        Label("Reanudar", systemImage: "play.circle")
                    }
                    Button(role: .destructive) {
                        confirmCancel = true
                    } label: {
                        Label("Cancelar", systemImage: "xmark.circle")
                    }
                case .cancelled:
                    EmptyView()
                }
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Eliminar", systemImage: "trash")
                }
            }

            Section("Historial de cobros") {
                if history.isEmpty {
                    Text("Aún no hay cobros registrados.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    ForEach(history) { payment in
                        Button {
                            paymentToPay = payment
                        } label: {
                            PaymentRow(payment: payment)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(obligation.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showEdit) {
            ObligationFormView(kind: obligation.kind, obligation: obligation)
        }
        .sheet(item: $paymentToPay) { payment in
            PayPaymentView(payment: payment)
        }
        .confirmationDialog("Cancelar \(obligation.name)", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Cancelar", role: .destructive) {
                feedback.run { _ in try ObligationService(context: context).cancel(obligation) }
            }
            Button("Volver", role: .cancel) {}
        } message: {
            Text("No se generarán nuevos cobros. Los pagos ya registrados se conservan.")
        }
        .confirmationDialog("Eliminar \(obligation.name)", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                feedback.run({ _ in try ObligationService(context: context).delete(obligation) }, onSuccess: { dismiss() })
            }
            Button("Volver", role: .cancel) {}
        } message: {
            Text("Se eliminarán los periodos pendientes. Los gastos ya registrados permanecen en Movimientos.")
        }
    }
}

// MARK: - Formulario

struct ObligationFormView: View {
    let kind: ObligationKind
    let obligation: Obligation?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]
    @Query(sort: \SpendingCategory.sortOrder) private var categories: [SpendingCategory]
    @Query private var movements: [Movement]
    @State private var draft: ObligationDraft
    @State private var amountText: String
    @State private var feedback = ActionFeedback()

    init(kind: ObligationKind, obligation: Obligation?) {
        self.kind = kind
        self.obligation = obligation
        let initial = obligation.map(ObligationDraft.init(obligation:)) ?? ObligationDraft(kind: kind)
        _draft = State(initialValue: initial)
        _amountText = State(initialValue: obligation?.amount.editingText ?? "")
    }

    private var isSubscription: Bool { draft.kind == .subscription }

    private var duplicate: Obligation? {
        ObligationService(context: context).duplicateName(for: draft.name, kind: draft.kind, excluding: obligation?.id)
    }

    var body: some View {
        let sorted = accounts.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        NavigationStack {
            Form {
                Section {
                    TextField(isSubscription ? "Nombre del servicio" : "Nombre (por ejemplo, Renta)", text: $draft.name)
                    AmountField(title: isSubscription ? "Precio" : "Importe", text: $amountText)
                    if let duplicate {
                        Label(
                            duplicate.kind == draft.kind
                                ? "Ya existe un registro con este nombre."
                                : "Ya existe como \(duplicate.kind.title.lowercased()). Regístralo solo una vez para no duplicar el compromiso.",
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                    }
                }

                Section("Calendario") {
                    Picker("Frecuencia", selection: $draft.frequency) {
                        ForEach(isSubscription ? Frequency.subscriptionOptions : Frequency.allCases) { frequency in
                            Text(frequency.title).tag(frequency)
                        }
                    }
                    if draft.frequency == .custom {
                        Stepper("Cada \(draft.customInterval)", value: $draft.customInterval, in: 1...365)
                        Picker("Unidad", selection: $draft.customUnit) {
                            ForEach(CustomUnit.allCases) { unit in
                                Text(unit.title).tag(unit)
                            }
                        }
                    }
                    DatePicker(isSubscription ? "Siguiente cobro" : "Fecha de pago", selection: $draft.anchorDate, displayedComponents: .date)
                    DatePicker("Fecha de inicio", selection: $draft.startDate, displayedComponents: .date)
                    if draft.frequency != .once {
                        Toggle("Fecha de finalización", isOn: $draft.hasEndDate)
                        if draft.hasEndDate {
                            DatePicker("Finaliza", selection: $draft.endDate, displayedComponents: .date)
                        }
                    }
                }

                Section {
                    AccountPicker(title: "Medio de pago", accounts: sorted, selection: $draft.paymentAccountID, allowsNone: true, balances: LedgerCalculator.balances(movements))
                    CategoryPicker(categories: categories, selection: $draft.categoryID)
                    Toggle("Registrar pago automáticamente", isOn: $draft.autoPay)
                } footer: {
                    Text("Con pago automático, al abrir la app se registra el gasto de los periodos vencidos si hay saldo suficiente. Si no, el pago queda por confirmar. El importe se descuenta del disponible real desde hoy.")
                }

                Section {
                    TextField("Notas (opcional)", text: $draft.notes, axis: .vertical)
                        .lineLimit(1...4)
                }
            }
            .navigationTitle(obligation == nil ? (isSubscription ? "Nueva suscripción" : "Nuevo gasto recurrente") : "Editar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(draft.name.trimmed.isEmpty || Money.parse(amountText) == nil)
                }
            }
            .actionFeedback(feedback)
            .onChange(of: draft.frequency) { _, newValue in
                if newValue == .once { draft.hasEndDate = false }
            }
        }
    }

    private func save() {
        var finalDraft = draft
        finalDraft.amount = Money.parse(amountText) ?? .zero
        feedback.run({ _ in
            let service = ObligationService(context: context)
            if let obligation {
                try service.update(obligation, with: finalDraft)
            } else {
                try service.create(finalDraft)
            }
        }, onSuccess: {
            dismiss()
        })
    }
}
