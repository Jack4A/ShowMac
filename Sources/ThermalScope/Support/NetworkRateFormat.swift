import Foundation

/// Decimal byte units, shared by the menu bar, popover, overview and chart.
struct NetworkRateFormat {
    let value: String
    let unit: String
    var text: String { unit.isEmpty ? value : value + " " + unit }

    static func scale(for bytes: Double) -> (divisor: Double, unit: String) {
        // Promote before rounding so a number never reads "1000 KB/s".
        if bytes >= 999_500_000 { return (1_000_000_000, "GB/s") }
        if bytes >= 999_500 { return (1_000_000, "MB/s") }
        if bytes >= 999.5 { return (1_000, "KB/s") }
        return (1, "B/s")
    }

    init(_ bytes: Double?) {
        guard let bytes, bytes.isFinite, bytes >= 0 else {
            value = "—"
            unit = ""
            return
        }
        let scale = Self.scale(for: bytes)
        unit = scale.unit
        let number = bytes / scale.divisor
        if bytes > 0 && bytes < 1 {
            value = "<1"
        } else {
            let precision = scale.divisor == 1 || number >= 99.95 ? 0 : (number >= 9.995 ? 1 : 2)
            value = String(format: "%.*f", precision, number)
        }
    }
}
