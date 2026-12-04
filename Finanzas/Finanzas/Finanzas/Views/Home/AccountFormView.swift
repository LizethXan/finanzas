import SwiftUI
import SwiftData

/// Alta y edición de efectivo, tarjetas y cuentas.
struct AccountFormView: View {
    let account: Account?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var kind: AccountKind
    @State private var institution: String
    @State private var colorIndex: Int
    @State private var openingText: String = ""
    @State private var limitText: String
    @State private var includeDebt: Bool
    @State private var feedback = ActionFeedback()

    init(account: Account?, initialKind: AccountKind) {
        self.account = account
        _name = State(initialValue: account?.name ?? "")
        _kind = State(initialValue: account?.kind ?? initialKind)
        _institution = State(initialValue: account?.institution ?? "")
        _colorIndex = State(initialValue: account?.colorIndex ?? Int.random(in: 0..<Theme.accountColors.count))
        _limitText = State(initialValue: account?.creditLimit.editingText ?? "")
        _includeDebt = State(initialValue: account?.includeDebtInAvailable ?? true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre (por ejemplo, Nómina)", text: $name)
                    Picker("Tipo", selection: $kind) {
                        ForEach(AccountKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.icon).tag(kind)
                        }
                    }
                    if kind != .cash {
                        TextField("Banco o institución (opcional)", text: $institution)
                    }
                }

                if account == nil {
                    Section {
                        AmountField(title: kind == .credit ? "Deuda actual" : "Saldo actual", text: $openingText)
                    } footer: {
                        Text(kind == .credit
                             ? "Lo que debes hoy en la tarjeta. Se registra como ajuste inicial."
                             : "El dinero que tienes hoy. Se registra como ajuste inicial.")
                    }
                }

                if kind == .credit {
                    Section {
                        AmountField(title: "Límite de crédito", text: $limitText)
                        Toggle("Descontar deuda del disponible real", isOn: $includeDebt)
                    } header: {
                        Text("Tarjeta de crédito")
                    } footer: {
                        Text("El límite solo se usa para avisarte si un cargo lo excede; nunca se suma como dinero propio. Si activas la opción, la deuda actual de la tarjeta se resta del disponible real porque deberás pagarla con tu dinero.")
                    }
                }

                Section("Color") {
                    HStack(spacing: 12) {
                        ForEach(Theme.accountColors.indices, id: \.self) { index in
                            Circle()
                                .fill(Theme.accountColors[index])
                                .frame(width: 30, height: 30)
                                .overlay {
                                    if index == colorIndex {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .onTapGesture { colorIndex = index }
                                .accessibilityAddTraits(index == colorIndex ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Text("No se solicitan ni guardan números de tarjeta, contraseñas ni datos bancarios.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .navigationTitle(account == nil ? "Nueva cuenta" : "Editar cuenta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(name.trimmed.isEmpty)
                }
            }
            .actionFeedback(feedback)
        }
    }

    private func save() {
        let limit = Money.parse(limitText) ?? .zero
        feedback.run({ _ in
            let ledger = LedgerService(context: context)
            if let account {
                try ledger.updateAccount(account, name: name, kind: kind, institution: institution, colorIndex: colorIndex, creditLimit: limit, includeDebtInAvailable: includeDebt)
            } else {
                let opening = openingText.trimmed.isEmpty ? Money.zero : (Money.parse(openingText) ?? .zero)
                try ledger.createAccount(name: name, kind: kind, institution: institution, colorIndex: colorIndex, creditLimit: limit, includeDebtInAvailable: includeDebt, openingBalance: opening)
            }
        }, onSuccess: {
            dismiss()
        })
    }
}

/// Ajuste de saldo: fija el saldo real y registra la diferencia en el historial.
struct AdjustBalanceView: View {
    let account: Account
    let currentBalance: Money

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var newText: String = ""
    @State private var note: String = ""
    @State private var date = Date()
    @State private var feedback = ActionFeedback()

    private var isCredit: Bool { account.kind == .credit }

    private var currentShown: Money {
        isCredit ? LedgerCalculator.creditDebt(fromBalance: currentBalance) : currentBalance
    }

    private var newValue: Money? { Money.parse(newText) }

    private var difference: Money? {
        guard let newValue else { return nil }
        let target = isCredit ? -newValue.absolute : newValue
        return target - currentBalance
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text(isCredit ? "Deuda registrada" : "Saldo registrado")
                        Spacer()
                        MoneyText(money: currentShown, font: .smallAmount)
                    }
                    AmountField(title: isCredit ? "Deuda real" : "Saldo real", text: $newText)
                    if let difference, !difference.isZero {
                        HStack {
                            Text("Ajuste")
                                .foregroundStyle(Theme.textSecondary)
                            Spacer()
                            Text((difference.isPositive ? "+" : "") + difference.display)
                                .monospacedDigit()
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                } footer: {
                    Text("El ajuste corrige el saldo sin contarse como ingreso ni gasto y queda en el historial de cambios.")
                }
                Section {
                    DatePicker("Fecha", selection: $date, displayedComponents: .date)
                    TextField("Motivo (opcional)", text: $note)
                }
            }
            .navigationTitle(isCredit ? "Ajustar deuda" : "Ajustar saldo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(newValue == nil)
                }
            }
            .actionFeedback(feedback)
        }
    }

    private func save() {
        guard let newValue else { return }
        let target = isCredit ? -newValue.absolute : newValue
        feedback.run({ _ in
            _ = try LedgerService(context: context).adjustBalance(accountID: account.id, to: target, date: date, note: note)
        }, onSuccess: {
            dismiss()
        })
    }
}
