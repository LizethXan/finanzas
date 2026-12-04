import SwiftUI
import SwiftData

// MARK: - Detalle

struct InstallmentDetailView: View {
    let planID: UUID

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var plans: [InstallmentPlan]
    @Query private var payments: [ScheduledPayment]
    @Query private var movements: [Movement]
    @Query private var accounts: [Account]
    @State private var showEdit = false
    @State private var paymentToPay: ScheduledPayment?
    @State private var prepayMode: PrepaySheetMode?
    @State private var confirmDelete = false
    @State private var feedback = ActionFeedback()

    private var plan: InstallmentPlan? { plans.first { $0.id == planID } }

    var body: some View {
        Group {
            if let plan {
                content(plan)
            } else {
                EmptyStateView(icon: "questionmark.circle", title: "La compra ya no existe")
            }
        }
        .screenBackground()
        .actionFeedback(feedback)
    }

    @ViewBuilder
    private func content(_ plan: InstallmentPlan) -> some View {
        let snapshot = InstallmentSnapshot.make(plan: plan, payments: payments, movements: movements)
        let own = payments
            .filter { $0.planID == plan.id }
            .sorted { lhs, rhs in
                let left = lhs.installmentNumber == 0 ? Int.max : lhs.installmentNumber
                let right = rhs.installmentNumber == 0 ? Int.max : rhs.installmentNumber
                return left == right ? lhs.dueDate < rhs.dueDate : left < right
            }
        let next = own.filter { $0.status == .pending }.min { $0.dueDate < $1.dueDate }
        let account = accounts.first { $0.id == plan.paymentAccountID }

        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(plan.interestType.title)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        if snapshot.isCompleted {
                            StatusBadge(text: "Liquidada", color: Theme.primary)
                        } else {
                            StatusBadge(text: "\(snapshot.paidCount) de \(snapshot.totalCount)", color: Theme.sage)
                        }
                    }
                    Text("Saldo restante")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    MoneyText(money: snapshot.remaining, font: .largeAmount)
                    ProgressBar(value: snapshot.fraction(total: plan.totalToPay), height: 10)
                    HStack {
                        Text("Pagado \(snapshot.paid.display)")
                        Spacer()
                        Text("\(Int((snapshot.fraction(total: plan.totalToPay) * 100).rounded())) %")
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                }
                .padding(.vertical, 6)
            }

            Section("Detalle") {
                if !plan.details.isEmpty {
                    Text(plan.details)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                LabeledContent("Precio", value: plan.price.display)
                LabeledContent("Total a pagar", value: plan.totalToPay.display)
                if plan.interestType == .withInterest {
                    LabeledContent("Intereses", value: plan.interest.display)
                }
                LabeledContent("Mensualidades", value: "\(snapshot.totalCount)")
                if let nextAmount = snapshot.nextAmount {
                    LabeledContent("Mensualidad", value: nextAmount.display)
                }
                LabeledContent("Pagadas", value: "\(snapshot.paidCount)")
                LabeledContent("Pendientes", value: "\(max(0, snapshot.totalCount - snapshot.paidCount))")
                LabeledContent("Fecha de compra", value: DateText.dayMonthYear(plan.purchaseDate))
                LabeledContent("Primer pago", value: DateText.dayMonthYear(plan.firstPaymentDate))
                if let last = snapshot.lastDate {
                    LabeledContent("Finaliza", value: DateText.dayMonthYear(last))
                }
                LabeledContent("Medio de pago", value: account?.name ?? "Sin asignar")
                LabeledContent("Pago automático", value: plan.autoPay ? "Sí" : "Confirmar manualmente")
            }

            Section {
                if let next {
                    Button {
                        paymentToPay = next
                    } label: {
                        Label(next.isDue() ? "Registrar mensualidad vencida" : "Pagar siguiente mensualidad", systemImage: "checkmark.circle")
                    }
                }
                if snapshot.remaining.isPositive {
                    Button {
                        prepayMode = .prepay
                    } label: {
                        Label("Abono a capital", systemImage: "arrow.down.to.line")
                    }
                    Button {
                        prepayMode = .liquidate
                    } label: {
                        Label("Liquidar compra", systemImage: "checkmark.seal")
                    }
                }
                Button {
                    showEdit = true
                } label: {
                    Label("Editar", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Eliminar", systemImage: "trash")
                }
            } footer: {
                Text("Cada mensualidad pendiente se descuenta del disponible real. Al pagarla se convierte en gasto y deja de ser compromiso, sin contarse dos veces.")
            }

            Section("Mensualidades") {
                ForEach(own) { payment in
                    Button {
                        paymentToPay = payment
                    } label: {
                        PaymentRow(payment: payment)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(plan.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showEdit) {
            InstallmentFormView(plan: plan)
        }
        .sheet(item: $paymentToPay) { payment in
            PayPaymentView(payment: payment)
        }
        .sheet(item: $prepayMode) { mode in
            PrepaySheet(plan: plan, remaining: snapshot.remaining, mode: mode)
        }
        .confirmationDialog("Eliminar \(plan.name)", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                feedback.run({ _ in try InstallmentService(context: context).delete(plan) }, onSuccess: { dismiss() })
            }
            Button("Volver", role: .cancel) {}
        } message: {
            Text("Se eliminarán las mensualidades pendientes. Los pagos ya registrados permanecen en Movimientos.")
        }
    }
}

enum PrepaySheetMode: String, Identifiable {
    case prepay
    case liquidate
    var id: String { rawValue }
}

/// Abono a capital o liquidación anticipada.
struct PrepaySheet: View {
    let plan: InstallmentPlan
    let remaining: Money
    let mode: PrepaySheetMode

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]
    @Query private var movements: [Movement]
    @State private var amountText = ""
    @State private var prepaymentMode: PrepaymentMode = .reduceCount
    @State private var accountID: UUID?
    @State private var date = Date()
    @State private var feedback = ActionFeedback()

    var body: some View {
        let sorted = accounts.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Saldo restante", value: remaining.display)
                    if mode == .prepay {
                        AmountField(title: "Abono", text: $amountText)
                        Picker("Recalcular", selection: $prepaymentMode) {
                            ForEach(PrepaymentMode.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                } footer: {
                    Text(mode == .prepay
                         ? "El abono se registra como gasto y las mensualidades pendientes se recalculan para sumar exactamente el nuevo saldo."
                         : "Se registra un solo pago por el saldo restante y se eliminan las mensualidades pendientes.")
                }
                Section {
                    AccountPicker(title: "Pagar con", accounts: sorted, selection: $accountID, balances: LedgerCalculator.balances(movements))
                    DatePicker("Fecha", selection: $date, displayedComponents: .date)
                }
            }
            .navigationTitle(mode == .prepay ? "Abono a capital" : "Liquidar compra")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(mode == .prepay ? "Abonar" : "Liquidar") { save() }
                        .disabled(accountID == nil || (mode == .prepay && Money.parse(amountText) == nil))
                }
            }
            .actionFeedback(feedback)
            .onAppear {
                if accountID == nil { accountID = plan.paymentAccountID }
            }
        }
    }

    private func save() {
        guard let accountID else { return }
        let service = InstallmentService(context: context)
        feedback.run({ allowInsufficient in
            switch mode {
            case .prepay:
                let amount = Money.parse(amountText) ?? .zero
                _ = try service.prepay(plan, amount: amount, mode: prepaymentMode, accountID: accountID, date: date, allowInsufficient: allowInsufficient)
            case .liquidate:
                _ = try service.liquidate(plan, accountID: accountID, date: date, allowInsufficient: allowInsufficient)
            }
        }, onSuccess: {
            dismiss()
        })
    }
}

// MARK: - Formulario

struct InstallmentFormView: View {
    let plan: InstallmentPlan?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]
    @Query(sort: \SpendingCategory.sortOrder) private var categories: [SpendingCategory]
    @Query private var movements: [Movement]
    @State private var draft: InstallmentDraft
    @State private var priceText: String
    @State private var totalText: String
    @State private var feedback = ActionFeedback()

    private static let countOptions = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 15, 18, 20, 24, 30, 36, 48, 60]

    init(plan: InstallmentPlan?) {
        self.plan = plan
        var draft = InstallmentDraft()
        if let plan {
            draft.name = plan.name
            draft.details = plan.details
            draft.interestType = plan.interestType
            draft.price = plan.price
            draft.totalToPay = plan.totalToPay
            draft.installmentCount = plan.originalInstallmentCount
            draft.purchaseDate = plan.purchaseDate
            draft.firstPaymentDate = plan.firstPaymentDate
            draft.paymentAccountID = plan.paymentAccountID
            draft.categoryID = plan.categoryID
            draft.autoPay = plan.autoPay
            draft.notes = plan.notes
        }
        _draft = State(initialValue: draft)
        _priceText = State(initialValue: plan?.price.editingText ?? "")
        _totalText = State(initialValue: plan?.totalToPay.editingText ?? "")
    }

    private var preview: InstallmentDraft {
        var value = draft
        value.price = Money.parse(priceText) ?? .zero
        value.totalToPay = Money.parse(totalText) ?? .zero
        return value
    }

    var body: some View {
        let sorted = accounts.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        let current = preview
        let total = current.effectiveTotal
        let schedule = InstallmentCalculator.schedule(total: total, count: max(1, current.installmentCount))
        let options = Self.countOptions.contains(draft.installmentCount) ? Self.countOptions : (Self.countOptions + [draft.installmentCount]).sorted()

        NavigationStack {
            Form {
                Section {
                    TextField("Producto (por ejemplo, Computadora)", text: $draft.name)
                    TextField("Descripción (opcional)", text: $draft.details)
                    Picker("Tipo", selection: $draft.interestType) {
                        ForEach(InstallmentInterestType.allCases) { type in
                            Text(type.title).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    AmountField(title: "Precio total", text: $priceText)
                    if draft.interestType == .withInterest {
                        AmountField(title: "Total a pagar", text: $totalText)
                    }
                    Picker("Mensualidades", selection: $draft.installmentCount) {
                        ForEach(options, id: \.self) { count in
                            Text("\(count)").tag(count)
                        }
                    }
                } footer: {
                    if draft.interestType == .withInterest {
                        Text("Indica el total que pagarás incluyendo intereses; la diferencia con el precio se muestra como intereses.")
                    }
                }

                if total.isPositive {
                    Section("Cálculo") {
                        LabeledContent("Mensualidad", value: (schedule.first ?? .zero).display)
                        if let last = schedule.last, schedule.count > 1, last != schedule.first {
                            LabeledContent("Última mensualidad", value: last.display)
                        }
                        LabeledContent("Total a pagar", value: total.display)
                        if current.interestType == .withInterest {
                            LabeledContent("Intereses", value: InstallmentCalculator.interest(price: current.price, totalToPay: total).display)
                        }
                        LabeledContent("Fecha de finalización", value: DateText.dayMonthYear(InstallmentCalculator.endDate(firstPayment: draft.firstPaymentDate, count: draft.installmentCount)))
                    }
                }

                Section("Fechas") {
                    DatePicker("Fecha de compra", selection: $draft.purchaseDate, displayedComponents: .date)
                    DatePicker("Primer pago", selection: $draft.firstPaymentDate, displayedComponents: .date)
                    if plan == nil {
                        Stepper("Mensualidades ya pagadas: \(draft.alreadyPaidCount)", value: $draft.alreadyPaidCount, in: 0...max(0, draft.installmentCount - 1))
                    }
                }

                Section {
                    AccountPicker(title: "Tarjeta o medio de pago", accounts: sorted, selection: $draft.paymentAccountID, allowsNone: true, balances: LedgerCalculator.balances(movements))
                    CategoryPicker(categories: categories, selection: $draft.categoryID)
                    Toggle("Registrar mensualidad automáticamente", isOn: $draft.autoPay)
                } footer: {
                    Text("La compra no se registra como un gasto completo: cada mensualidad se registra al pagarse. Si el medio es una tarjeta de crédito, la mensualidad aumenta su deuda y el límite nunca cuenta como dinero propio.")
                }

                Section {
                    TextField("Notas (opcional)", text: $draft.notes, axis: .vertical)
                        .lineLimit(1...4)
                }
            }
            .navigationTitle(plan == nil ? "Compra a meses" : "Editar compra")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(draft.name.trimmed.isEmpty || Money.parse(priceText) == nil)
                }
            }
            .actionFeedback(feedback)
            .onChange(of: draft.installmentCount) { _, newValue in
                if draft.alreadyPaidCount >= newValue { draft.alreadyPaidCount = max(0, newValue - 1) }
            }
        }
    }

    private func save() {
        let finalDraft = preview
        feedback.run({ _ in
            let service = InstallmentService(context: context)
            if let plan {
                try service.update(plan, with: finalDraft)
            } else {
                try service.create(finalDraft)
            }
        }, onSuccess: {
            dismiss()
        })
    }
}
