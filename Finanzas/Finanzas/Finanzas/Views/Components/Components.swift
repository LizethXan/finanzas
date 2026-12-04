import SwiftUI
import UIKit
import Observation

// MARK: - Importes

struct MoneyText: View {
    let money: Money
    var font: Font = .amount
    var color: Color = Theme.textPrimary
    var showsPlusSign: Bool = false

    var body: some View {
        Text(showsPlusSign && money.isPositive ? "+" + money.display : money.display)
            .font(font)
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .contentTransition(.numericText())
    }
}

/// Campo de texto para importes con teclado decimal.
struct AmountField: View {
    let title: String
    @Binding var text: String
    var prompt: String = "0.00"

    var body: some View {
        HStack {
            Text(title)
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 12)
            Text("$")
                .foregroundStyle(Theme.textSecondary)
            TextField(prompt, text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.amount)
                .monospacedDigit()
                .frame(maxWidth: 170)
        }
    }
}

// MARK: - Iconos y filas

struct IconBadge: View {
    let systemName: String
    var tint: Color = Theme.primary
    var background: Color = Theme.softGreen
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(background, in: Circle())
    }
}

/// Fila estándar: icono, título, subtítulo y contenido a la derecha.
struct FinanceRow<Trailing: View>: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var tint: Color = Theme.primary
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: icon, tint: tint, background: tint.opacity(0.12))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .contentShape(Rectangle())
    }
}

/// Línea "etiqueta ........ importe" para desgloses.
struct BreakdownLine: View {
    let title: String
    let money: Money
    var icon: String? = nil
    var color: Color = Theme.textPrimary
    var prefix: String = ""

    var body: some View {
        HStack(spacing: 10) {
            if let icon {
                Image(systemName: icon)
                    .font(.footnote)
                    .foregroundStyle(Theme.sage)
                    .frame(width: 20)
            }
            Text(title)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(prefix + money.display)
                .font(.smallAmount)
                .monospacedDigit()
                .foregroundStyle(color)
        }
    }
}

struct SectionTitle: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack {
            Text(title)
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.primary)
            }
        }
        .padding(.horizontal, 4)
    }
}

struct StatusBadge: View {
    let text: String
    var color: Color = Theme.primary

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }
}

struct ProgressBar: View {
    let value: Double
    var height: CGFloat = 8
    var tint: Color = Theme.primary

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.softGreen)
                Capsule()
                    .fill(tint)
                    .frame(width: max(0, min(1, value)) * proxy.size.width)
            }
        }
        .frame(height: height)
        .animation(.easeInOut(duration: 0.45), value: value)
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    var message: String = ""

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.sage)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            if !message.isEmpty {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 16)
    }
}

/// Botón de acción compacto con icono y texto.
struct ActionChip: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(Theme.softGreen, in: Circle())
                Text(title)
                    .font(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(Theme.primary)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

/// Estilo de botón principal.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.onPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Selectores

/// Selector de cuenta para formularios.
struct AccountPicker: View {
    let title: String
    let accounts: [Account]
    @Binding var selection: UUID?
    var allowsNone: Bool = false
    var balances: [UUID: Money] = [:]

    var body: some View {
        Picker(title, selection: $selection) {
            if allowsNone || selection == nil {
                Text("Sin seleccionar").tag(UUID?.none)
            }
            ForEach(accounts) { account in
                Text(label(for: account)).tag(UUID?.some(account.id))
            }
        }
    }

    private func label(for account: Account) -> String {
        guard let balance = balances[account.id] else { return account.name }
        if account.kind == .credit {
            return "\(account.name) · deuda \(LedgerCalculator.creditDebt(fromBalance: balance).display)"
        }
        return "\(account.name) · \(balance.display)"
    }
}

struct CategoryPicker: View {
    let categories: [SpendingCategory]
    @Binding var selection: UUID?

    var body: some View {
        Picker("Categoría", selection: $selection) {
            Text("Sin categoría").tag(UUID?.none)
            ForEach(categories) { category in
                Label(category.name, systemImage: category.icon).tag(UUID?.some(category.id))
            }
        }
    }
}

// MARK: - Manejo de errores y confirmaciones

/// Ejecuta operaciones financieras y muestra errores. Si una operación falla por saldo
/// insuficiente, pide confirmación y la reintenta permitiendo el saldo negativo.
@Observable
final class ActionFeedback {
    var errorMessage: String = ""
    var showError = false
    var fundsMessage: String = ""
    var showFundsPrompt = false
    @ObservationIgnored private var retry: (() -> Void)?

    func run(_ operation: @escaping (_ allowInsufficient: Bool) throws -> Void, onSuccess: @escaping () -> Void = {}) {
        do {
            try operation(false)
            onSuccess()
        } catch let FinanceError.insufficientFunds(available, required) {
            fundsMessage = "El medio de pago tiene \(available.display) y la operación requiere \(required.display). ¿Deseas registrarla de todos modos?"
            retry = { [weak self] in
                do {
                    try operation(true)
                    onSuccess()
                } catch {
                    self?.present(error)
                }
            }
            showFundsPrompt = true
        } catch {
            present(error)
        }
    }

    func present(_ error: Error) {
        errorMessage = error.localizedDescription
        showError = true
    }

    func confirmRetry() {
        let action = retry
        retry = nil
        action?()
    }
}

struct ActionFeedbackModifier: ViewModifier {
    @Bindable var feedback: ActionFeedback

    func body(content: Content) -> some View {
        content
            .alert("No se pudo completar", isPresented: $feedback.showError) {
                Button("Aceptar", role: .cancel) {}
            } message: {
                Text(feedback.errorMessage)
            }
            .alert("Saldo insuficiente", isPresented: $feedback.showFundsPrompt) {
                Button("Cancelar", role: .cancel) {}
                Button("Registrar de todos modos") { feedback.confirmRetry() }
            } message: {
                Text(feedback.fundsMessage)
            }
    }
}

extension View {
    func actionFeedback(_ feedback: ActionFeedback) -> some View {
        modifier(ActionFeedbackModifier(feedback: feedback))
    }
}

// MARK: - Compartir archivos

/// Hoja de compartir de iOS (guardar en Archivos, AirDrop, correo, etc.).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ShareableFile: Identifiable {
    let id = UUID()
    let url: URL
}
