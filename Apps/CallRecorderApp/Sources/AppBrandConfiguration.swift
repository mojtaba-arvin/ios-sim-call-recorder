import SwiftUI

enum AppBrandConfiguration {
    static var productVariant: String {
        Bundle.main.object(forInfoDictionaryKey: "APP_PRODUCT_VARIANT") as? String ?? "standalone"
    }

    static var isGhif: Bool {
        productVariant.caseInsensitiveCompare("ghif") == .orderedSame
    }

    static var tintColor: Color {
        guard isGhif else { return .blue }
        guard let value = Bundle.main.object(forInfoDictionaryKey: "GHIF_ACCENT_COLOR_HEX") as? String,
              let color = Color(hexRGB: value) else {
            fatalError("Ghif build is missing a valid GHIF_ACCENT_COLOR_HEX setting.")
        }
        return color
    }
}

private extension Color {
    init?(hexRGB: String) {
        let normalized = hexRGB.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count == 7, normalized.first == "#",
              let value = UInt32(String(normalized.dropFirst()), radix: 16) else {
            return nil
        }

        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}
