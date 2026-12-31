import Foundation

/// Formats the client's own texts and Ory's messages from the package's String Catalog, in the
/// app's language.
struct OryLocalizer: Sendable {

    /// An argument of a catalog message, in the order its English text first uses it.
    enum CatalogArgument: Sendable {
        case text(String)
        case date(String)
        case plural(String, exact: [Int])

        var name: String {
            switch self {
            case let .text(name), let .date(name), let .plural(name, _): name
            }
        }
    }

    /// A value for a catalog message argument.
    enum Value: Sendable {
        case text(String)
        case integer(Int)
        case date(Date)
    }

    /// The localizer of the app's language, chosen once per launch.
    static let current = OryLocalizer(localization: resolvedLocalization())

    static let english = OryLocalizer(localization: "en")

    /// The localizations the package ships, for example `pl` and `zh-Hans`.
    static let availableLocalizations = Bundle.module.localizations

    private static let missing = "\u{0}"

    /// 9999-12-31T23:59:59Z. A `*_unix` value beyond it is left out, so the message falls back to its text.
    private static let latestTimestamp: Double = 253_402_300_799

    private static let knownProperties: Set<String> = [
        "password", "email", "phone", "username", "identifier", "code", "recovery_address",
    ]

    /// The package localization in use, for example `pl` or `zh-Hans`.
    let localization: String

    let locale: Locale

    /// The time zone dates are shown in, or `nil` for the device's current time zone.
    let timeZone: TimeZone?

    private let bundlePath: String

    init(localization: String, timeZone: TimeZone? = nil) {
        self.localization = localization
        self.locale = Locale(identifier: localization)
        self.timeZone = timeZone
        self.bundlePath = Bundle.module.path(forResource: localization, ofType: "lproj") ?? Bundle.module.bundlePath
    }

    /// Picks the package localization for the app's language.
    ///
    /// A framework speaks the language the app runs in, never a device language the app does not
    /// support, unless the app sets `CFBundleAllowMixedLocalizations`. The client follows the same
    /// rule explicitly, so the choice does not depend on how the package bundle is loaded.
    static func resolvedLocalization(
        available: [String] = availableLocalizations,
        appLanguages: [String] = Bundle.main.preferredLocalizations,
        deviceLanguages: [String] = Locale.preferredLanguages,
        allowsMixedLocalizations: Bool = Bundle.main.object(forInfoDictionaryKey: "CFBundleAllowMixedLocalizations") as? Bool ?? false
    ) -> String {
        for language in allowsMixedLocalizations ? deviceLanguages : appLanguages {
            if let match = Bundle.preferredLocalizations(from: available, forPreferences: [language]).first,
               languageCode(of: match) == languageCode(of: language) {
                return match
            }
        }
        return "en"
    }

    private static func languageCode(of identifier: String) -> String {
        let code = identifier.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
        return code == "no" ? "nb" : code
    }

    /// The client text for `key`, in this localization or else in English.
    func text(_ key: String, _ values: [String: Value] = [:]) -> String {
        string(key, values) ?? Self.english.string(key, values) ?? key
    }

    /// `message` in this localization, or `nil` when the catalog has no text for its id or its
    /// context lacks a value the text needs.
    func string(for message: OryUIMessage) -> String? {
        string("identities.messages.\(message.id.rawValue)", values(from: message.context))
    }

    func string(_ key: String, _ values: [String: Value]) -> String? {
        let variant = variantKey(key, values)
        var formatArguments: [any CVarArg] = []
        for argument in Self.argumentsByKey[variant] ?? [] {
            guard let value = values[argument.name] else { return nil }
            switch argument {
            case .text:
                formatArguments.append(text(of: value) as NSString)
            case .date:
                guard let date = date(of: value) else { return nil }
                formatArguments.append(format(date, style: .long) as NSString)
            case .plural:
                guard case let .integer(count) = value else { return nil }
                formatArguments.append(Int64(count))
            }
        }
        let bundle = Bundle(path: bundlePath) ?? Bundle.module
        let format = bundle.localizedString(forKey: variant, value: Self.missing, table: nil)
        guard format != Self.missing else { return nil }
        return String(format: format, locale: locale, arguments: formatArguments)
    }

    /// The catalog key for `values`: exact plural branches such as `=0` have their own keys,
    /// `<key>[<argument>=<value>]`, with the arguments in name order.
    private func variantKey(_ key: String, _ values: [String: Value]) -> String {
        var exactMatches: [(name: String, count: Int)] = []
        for case let .plural(name, exact) in Self.argumentsByKey[key] ?? [] {
            if case let .integer(count)? = values[name], exact.contains(count) {
                exactMatches.append((name, count))
            }
        }
        return key + exactMatches.sorted { $0.name < $1.name }.map { "[\($0.name)=\($0.count)]" }.joined()
    }

    private func values(from context: [String: OryJSONValue]) -> [String: Value] {
        var result: [String: Value] = [:]
        for (key, value) in context {
            switch value {
            case let .array(items):
                let list = formatList(items.compactMap(listItem))
                result[key] = .text(list)
                result[key + "_list"] = .text(list)
                result[key + "_count"] = .integer(items.count)
            case let .int(number) where key.hasSuffix("_unix"):
                addTimestamp(Double(number), for: key, to: &result)
            case let .double(number) where key.hasSuffix("_unix"):
                addTimestamp(number, for: key, to: &result)
            case .string("") where key == "property":
                // Kratos sends an empty property for errors about the whole form, which the
                // catalog texts cannot phrase, so the message falls back to the server text.
                continue
            case let .string(name) where key == "property":
                result[key] = .text(Self.knownProperties.contains(name) ? text("property.\(name)") : name)
            case let .string(string):
                result[key] = .text(string)
            case let .int(number):
                result[key] = .integer(number)
            case let .double(number):
                result[key] = .text(formatNumber(number))
            case let .bool(flag):
                result[key] = .text(String(flag))
            case .object, .null:
                continue
            }
        }
        return result
    }

    private func addTimestamp(_ seconds: Double, for key: String, to result: inout [String: Value]) {
        guard abs(seconds) <= Self.latestTimestamp else { return }
        let date = Date(timeIntervalSince1970: seconds)
        result[key] = .date(date)
        result[key + "_until_minutes"] = .integer(Int((date.timeIntervalSinceNow / 60).rounded(.up)))
        result[key + "_until_relative"] = .text(relativeTime(until: date))
    }

    private func listItem(_ value: OryJSONValue) -> String? {
        switch value {
        case let .string(string):
            return string
        case let .int(number):
            return formatNumber(Double(number))
        case let .double(number):
            return formatNumber(number)
        case let .object(fields):
            guard case let .string(text)? = fields["text"] else { return nil }
            guard case let .int(id)? = fields["id"] else { return text }
            var context: [String: OryJSONValue] = [:]
            if case let .object(nested)? = fields["context"] {
                context = nested
            }
            let message = OryUIMessage(id: OryUIMessage.ID(rawValue: id), text: text, kind: .info, context: context)
            return string(for: message) ?? text
        case .bool, .array, .null:
            return nil
        }
    }

    private func text(of value: Value) -> String {
        switch value {
        case let .text(text): text
        case let .integer(number): formatNumber(Double(number))
        case let .date(date): format(date, style: .short)
        }
    }

    private func date(of value: Value) -> Date? {
        switch value {
        case let .date(date):
            return date
        case let .integer(seconds):
            return Date(timeIntervalSince1970: TimeInterval(seconds))
        case let .text(text):
            let parser = ISO8601DateFormatter()
            if let date = parser.date(from: text) {
                return date
            }
            parser.formatOptions.insert(.withFractionalSeconds)
            return parser.date(from: text)
        }
    }

    private func formatNumber(_ number: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 6
        return formatter.string(from: NSNumber(value: number)) ?? String(number)
    }

    private func formatList(_ items: [String]) -> String {
        let formatter = ListFormatter()
        formatter.locale = locale
        return formatter.string(from: items) ?? items.joined(separator: ", ")
    }

    private func format(_ date: Date, style: DateFormatter.Style) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        if let timeZone {
            formatter.timeZone = timeZone
        }
        formatter.dateStyle = style
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    /// The wait until `date` as relative time, for example "in 5 minutes": the largest unit that
    /// counts at least two, rounded up, and "now" for a date in the past.
    private func relativeTime(until date: Date) -> String {
        let seconds = max(0, Int(date.timeIntervalSinceNow.rounded(.up)))
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.dateTimeStyle = .named
        let units: [(Calendar.Component, Int)] = [(.day, 86_400), (.hour, 3_600), (.minute, 60)]
        for (unit, size) in units where seconds >= 2 * size {
            var components = DateComponents()
            components.setValue((seconds + size - 1) / size, for: unit)
            return formatter.localizedString(from: components)
        }
        return formatter.localizedString(from: DateComponents(second: seconds))
    }
}
