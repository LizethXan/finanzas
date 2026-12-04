import SwiftUI
import SwiftData

/// Confirmación de un pago: elige medio, importe y fecha. Si no hay saldo suficiente,
/// pide confirmación antes de registrarlo.
struct PayPaymentView: View {
    let payment: ScheduledPayment

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]
    @Query private var movements: [Movement]
    @State private var amountText: String
    @State private var accountID: UUID?
    @State private var date = Date()
    @State private var confirmSkip = false
    @State private var feedback = ActionFeedback()

    init(payment: ScheduledPayment) {
        self.payment = payment
        _amountText = State(initialValue: payment.amount.editingText)
    }

    private var amount: Money? { Money.parse(amountText) }

    var body: some View {
        let sorted = accounts.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        let balances = LedgerCalculator.balances(movements)
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Concepto", value: payment.title)
                    LabeledContent("Tipo", value: payment.sourceKind.title)
                    LabeledContent("Vencimiento", value: DateText.dayMonthYear(payment.dueDate))
                    if payment.status != .pending {
                        LabeledContent("Estado", value: payment.status.title)
                    }
                }

                if payment.status == .pending {
                    Section {
                        AmountField(title: "Importe", text: $amountText)
                        AccountPicker(title: "Pagar con", accounts: sorted, selection: $accountID, balances: balances)
                        DatePicker("Fecha de pago", selection: $date, displayedComponents: .date)
                    } footer: {
                        Text("Se registrará el gasto y se descontará del medio de pago. El compromiso deja de contar como pendiente, por lo que tu disponible real no cambia.")
                    }

                    if payment.sourceKind != .installment {
                        Section {
                            Button("Omitir este periodo", role: .destructive) {
                                confirmSkip = true
                            }
                        } footer: {
                            Text("Úsalo si este periodo no se cobró. Dejará de contar como compromiso sin registrar gasto.")
                        }
                    }
                } else if payment.status == .skipped {
                    Section {
                        Button("Restaurar periodo") {
                            feedback.run({ _ in try PaymentService(context: context).restore(payment) }, onSuccess: { dismiss() })
                        }
                    }
                }
            }
            .navigationTitle("Registrar pago")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
                if payment.status == .pending {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Pagar") { pay() }
                            .disabled(amount == nil || accountID == nil)
                    }
                }
            }
            .confirmationDialog("Omitir periodo", isPresented: $confirmSkip, titleVisibility: .visible) {
                Button("Omitir", role: .destructive) {
                    feedback.run({ _ in try PaymentService(context: context).skip(payment) }, onSuccess: { dismiss() })
                }
                Button("Cancelar", role: .cancel) {}
            }
            .actionFeedback(feedback)
            .onAppear {
                if accountID == nil {
                    accountID = PaymentService(context: context).defaultAccountID(for: payment)
                }
            }
        }
    }

    private func pay() {
        guard let amount, let accountID else { return }
        feedback.run({ allowInsufficient in
            _ = try PaymentService(context: context).pay(payment, accountID: accountID, amount: amount, date: date, allowInsufficient: allowInsufficient)
        }, onSuccess: {
            dismiss()
        })
    }
}
