import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    /// Color que se adapta al modo claro y oscuro.
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }
}

/// Paleta y medidas de la app: verdes sobrios, fondos cálidos y texto de alto contraste.
enum Theme {
    /// Verde oscuro principal.
    static let primary = Color.adaptive(light: 0x1E4D3B, dark: 0x86BFA2)
    /// Verde salvia.
    static let sage = Color.adaptive(light: 0x7F9F8A, dark: 0x6E8F7A)
    /// Verde suave para fondos y elementos destacados.
    static let softGreen = Color.adaptive(light: 0xE4EDE6, dark: 0x1E2B24)
    /// Fondo blanco cálido.
    static let background = Color.adaptive(light: 0xF7F6F1, dark: 0x0E1210)
    /// Superficie de tarjetas.
    static let surface = Color.adaptive(light: 0xFFFFFF, dark: 0x171D1A)
    /// Texto principal.
    static let textPrimary = Color.adaptive(light: 0x1A201C, dark: 0xECEFEC)
    /// Gris neutro para información secundaria.
    static let textSecondary = Color.adaptive(light: 0x6B716D, dark: 0x9AA29D)
    static let separator = Color.adaptive(light: 0xE7E6E1, dark: 0x29312D)
    /// Texto sobre el verde principal.
    static let onPrimary = Color.adaptive(light: 0xFFFFFF, dark: 0x0E1210)
    /// Tono terracota apagado para retrasos e importes negativos.
    static let negative = Color.adaptive(light: 0x9B4A3C, dark: 0xD88E7E)
    /// Tono ocre apagado para avisos.
    static let warning = Color.adaptive(light: 0x9C7A33, dark: 0xD6B46C)

    static let cornerRadius: CGFloat = 14
    static let spacing: CGFloat = 16

    /// Colores para identificar cuentas.
    static let accountColors: [Color] = [
        Color.adaptive(light: 0x1E4D3B, dark: 0x86BFA2),
        Color.adaptive(light: 0x5E8B72, dark: 0x8DB59D),
        Color.adaptive(light: 0x8FA998, dark: 0xA7C0AF),
        Color.adaptive(light: 0x3F6B6F, dark: 0x7FAAAE),
        Color.adaptive(light: 0x6B6F5A, dark: 0xA9AD95),
        Color.adaptive(light: 0x8A7457, dark: 0xBFA88A),
        Color.adaptive(light: 0x4A4F4C, dark: 0xA3A8A5)
    ]

    static func accountColor(_ index: Int) -> Color {
        accountColors[((index % accountColors.count) + accountColors.count) % accountColors.count]
    }
}

extension Font {
    static let heroAmount = Font.system(size: 44, weight: .semibold, design: .rounded)
    static let largeAmount = Font.system(size: 30, weight: .semibold, design: .rounded)
    static let amount = Font.system(size: 17, weight: .semibold, design: .rounded)
    static let smallAmount = Font.system(size: 15, weight: .medium, design: .rounded)
}

struct CardModifier: ViewModifier {
    var padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .shadow(color: Color.black.opacity(0.045), radius: 10, x: 0, y: 3)
    }
}

extension View {
    /// Tarjeta con esquinas ligeramente redondeadas y sombra discreta.
    func card(padding: CGFloat = 16) -> some View {
        modifier(CardModifier(padding: padding))
    }

    /// Fondo cálido de pantalla.
    func screenBackground() -> some View {
        background(Theme.background.ignoresSafeArea())
    }
}
