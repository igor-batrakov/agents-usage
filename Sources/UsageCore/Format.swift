import Foundation

public enum Format {
    /// "in 3d 4h", "in 1h 12m", "in 5m"; in the past, "reset". Translated through `L()`.
    /// `days`: whole days only once a day or more is left ("in 8d" for 8d 21h, rounded down so an expiry
    /// never looks later than it is), for far-off dates.
    public static func resetIn(_ date: Date, now: Date, days: Bool = false) -> String {
        let seconds = date.timeIntervalSince(now)
        guard seconds > 0 else { return L("reset") }
        // Round up: "in 1m" right until the reset, never "in 0m".
        let total = Int((seconds / 60).rounded(.up))
        let d = total / 1440, h = (total % 1440) / 60, m = total % 60
        if days, d > 0 { return L("in %@", L("%dd", d)) }
        let parts = d > 0 ? [L("%dd", d)] + (h > 0 ? [L("%dh", h)] : [])
            : h > 0 ? [L("%dh", h)] + (m > 0 ? [L("%dm", m)] : [])
            : [L("%dm", m)]
        return L("in %@", parts.joined(separator: " "))
    }

    /// «just now», «5 min ago», «2 h ago».
    public static func ago(_ date: Date, now: Date) -> String {
        let mins = Int(now.timeIntervalSince(date) / 60)
        if mins < 1 { return L("just now") }
        if mins < 60 { return L("%d min ago", mins) }
        return L("%d h ago", mins / 60)
    }

    /// Date and time in the language chosen in the app, not the system language.
    public static func date(_ date: Date, date dateStyle: Date.FormatStyle.DateStyle = .abbreviated,
                            time: Date.FormatStyle.TimeStyle = .shortened) -> String {
        date.formatted(Date.FormatStyle(date: dateStyle, time: time, locale: Locale(identifier: Localization.shared.code)))
    }

    /// "Dec 4", "4 дек.": a date within the year, in the language chosen in the app.
    public static func dayMonth(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: Locale(identifier: Localization.shared.code)).day().month(.abbreviated))
    }

    public static func percent(_ used: Double) -> String {
        "\(Int((used * 100).rounded()))%"
    }

    /// "$12.34", "¥5.00"; unknown currency: "12.34 EUR". A dot, not a comma, as on the vendor
    /// consoles the amounts come from.
    public static func money(_ amount: Double, _ currency: String) -> String {
        // Sign follows the rounded amount: -0.001 is "$0.00", not "-$0.00".
        let cents = (amount * 100).rounded()
        let value = String(format: "%.2f", abs(cents) / 100), sign = cents < 0 ? "−" : ""
        switch currency {
        case "USD": return sign + "$" + value
        case "CNY": return sign + "¥" + value
        case "EUR": return sign + "€" + value
        default: return "\(sign)\(value) \(currency)"
        }
    }
}
