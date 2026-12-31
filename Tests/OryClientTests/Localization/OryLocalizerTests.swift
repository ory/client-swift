import Foundation
import Testing
@testable import Ory

@Suite("OryLocalizer")
struct OryLocalizerTests {

    private let english = OryLocalizer(localization: "en")
    private let german = OryLocalizer(localization: "de")
    private let polish = OryLocalizer(localization: "pl")

    // MARK: - Language

    @Test("Given the package bundle, when its localizations are listed, then it ships every catalog locale")
    func shipsEveryLocalization() {
        // Given
        let localizations = Set(OryLocalizer.availableLocalizations)

        // Then
        #expect(localizations.count == 83)
        #expect(localizations.isSuperset(of: ["en", "pl", "de", "zh-Hans", "sr-Latn", "nb", "fil", "ckb", "he", "id"]))
    }

    @Test(
        "Given the app's languages, when the client picks its localization, then it uses the app's language",
        arguments: [
            (["en"], ["pl-PL"], "en"),
            (["pl"], ["pl-PL"], "pl"),
            (["de", "en"], ["fr-FR"], "de"),
            (["pt-BR"], ["pt-BR"], "pt"),
            (["zh-Hans-CN"], ["zh-Hans-CN"], "zh-Hans"),
            (["nb-NO"], ["nb-NO"], "nb"),
            (["sr-Latn-RS"], ["sr-Latn-RS"], "sr-Latn"),
            (["zh-Hant-TW"], ["zh-Hant-TW"], "en"),
            (["ku-TR"], ["ku-TR"], "en"),
            (["ckb-IQ"], ["ckb-IQ"], "ckb"),
            (["fil-PH"], ["fil-PH"], "fil"),
            (["xx", "fr"], ["xx"], "fr"),
            (["xx"], ["xx"], "en"),
        ]
    )
    func followsTheAppLanguage(appLanguages: [String], deviceLanguages: [String], expected: String) {
        // When
        let localization = OryLocalizer.resolvedLocalization(
            available: OryLocalizer.availableLocalizations,
            appLanguages: appLanguages,
            deviceLanguages: deviceLanguages,
            allowsMixedLocalizations: false
        )

        // Then
        #expect(localization == expected)
    }

    @Test("Given an app that allows mixed localizations, when the client picks its localization, then it uses the device language")
    func followsTheDeviceWithMixedLocalizations() {
        // When
        let localization = OryLocalizer.resolvedLocalization(
            available: OryLocalizer.availableLocalizations,
            appLanguages: ["en"],
            deviceLanguages: ["pl-PL", "en-US"],
            allowsMixedLocalizations: true
        )

        // Then
        #expect(localization == "pl")
    }

    // MARK: - Client texts

    @Test("Given a client text, when it is read in German and Polish, then it is translated")
    func translatesClientTexts() {
        // When / Then
        #expect(english.text("client.error.not_authenticated") == "You are not signed in.")
        #expect(german.text("client.error.not_authenticated") == "Sie sind nicht angemeldet.")
        #expect(polish.text("client.error.not_authenticated") == "Musisz się zalogować.")
    }

    @Test(
        "Given a PIN that is too short, when the hint is read in Polish, then it uses the plural form of the count",
        arguments: [(1, "1 znak"), (4, "4 znaki"), (5, "5 znaków"), (22, "22 znaki")]
    )
    func pluralizesClientTexts(minimum: Int, expected: String) {
        // When
        let text = polish.text("client.pin.too_short", ["minimum_length": .integer(minimum)])

        // Then
        #expect(text == "Wybierz PIN, który ma co najmniej \(expected).")
    }

    @Test("Given every client text of the iOS package, when it is read in every localization, then each one has a translation")
    func everyClientTextIsTranslated() {
        let keys = [
            "client.error.not_authenticated", "client.error.session_expired", "client.error.second_factor_required",
            "client.error.reauthentication_required", "client.error.second_factor_enrollment_required",
            "client.error.address_verification_required", "client.error.flow_expired",
            "client.error.browser_location_change_required", "client.error.captcha_required", "client.error.rate_limited",
            "client.pin.repeated_character", "client.pin.sequential_digits",
            "client.device.unavailable", "client.device.operation_in_progress", "client.device.not_enabled",
            "client.device.not_enrolled", "client.device.enrolled_for_another_account", "client.device.biometrics_unavailable",
            "client.device.biometrics_changed", "client.device.cancelled", "client.device.invalid_pin",
            "client.device.pin_required", "client.biometric.sign_in_reason", "client.biometric.enroll_reason",
        ]
        for localization in OryLocalizer.availableLocalizations {
            let localizer = OryLocalizer(localization: localization)
            for key in keys {
                #expect(localizer.string(key, [:]) != nil, "\(localization) has no \(key)")
            }
        }
    }

    // MARK: - Ory messages

    @Test("Given a message with numbers in its context, when it is localized, then the numbers are filled in")
    func fillsInNumbers() {
        // Given
        let message = OryUIMessage(
            id: 4_000_003,
            text: "length must be >= 8, but got 3",
            kind: .error,
            context: ["min_length": .int(8), "actual_length": .int(3)]
        )

        // When / Then
        #expect(message.localizedText(in: english) == "length must be >= 8, but got 3")
        #expect(message.localizedText(in: german) == "Die Länge muss >= 8 sein, 3 erhalten.")
    }

    @Test("Given a message about a field, when it is localized, then the field name is translated")
    func translatesTheProperty() {
        // Given
        let message = OryUIMessage(
            id: 4_000_002,
            text: "Please enter the password and try again.",
            kind: .error,
            context: ["property": .string("password")]
        )

        // When / Then
        #expect(message.localizedText(in: english) == "Please enter the password and try again.")
        #expect(message.localizedText(in: polish) == "Brakuje pola hasło.")
    }

    @Test("Given a message with a list, when it is localized, then the list is joined for the language")
    func joinsLists() {
        // Given
        let message = OryUIMessage(
            id: 4_000_026,
            text: "expected string,number, but got boolean",
            kind: .error,
            context: ["allowed_types": .array([.string("string"), .string("number")]), "actual_type": .string("boolean")]
        )

        // When / Then
        #expect(message.localizedText(in: english) == "expected string and number, but got boolean")
        #expect(message.localizedText(in: german) == "erwartete string und number, boolean gefunden.")
    }

    @Test(
        "Given a duplicate account message, when its lists are empty or not, then only the sentences with entries are shown",
        arguments: [
            ([], [], ""),
            (["password"], [], " You can sign in using password."),
            ([], ["Google", "GitHub"], " You can sign in using one of the following social sign in providers: Google and GitHub."),
            (["password", "passkey"], ["Google"], " You can sign in using password and passkey. You can sign in using one of the following social sign in providers: Google."),
        ]
    )
    func dropsEmptyListSentences(types: [String], providers: [String], expectedEnding: String) {
        // Given
        let message = OryUIMessage(
            id: 4_000_028,
            text: "You tried signing in with jane@example.com which is already in use by another account.",
            kind: .error,
            context: [
                "credential_identifier_hint": .string("jane@example.com"),
                "available_credential_types": .array(types.map(OryJSONValue.string)),
                "available_oidc_providers": .array(providers.map(OryJSONValue.string)),
            ]
        )

        // When
        let text = message.localizedText(in: english)

        // Then
        #expect(text == "You tried signing in with jane@example.com which is already in use by another account." + expectedEnding)
    }

    @Test(
        "Given a message with an exact plural branch, when the count matches it or not, then the right branch is used",
        arguments: [
            (OryLocalizer(localization: "en"), 1, "Please fill in at least one email field."),
            (OryLocalizer(localization: "en"), 3, "Please fill in at least 3 email fields."),
            (OryLocalizer(localization: "pl"), 1, "Wypełnij co najmniej jedno pole adres e-mail."),
            (OryLocalizer(localization: "pl"), 3, "Wypełnij co najmniej 3 pola adres e-mail."),
            (OryLocalizer(localization: "pl"), 5, "Wypełnij co najmniej 5 pól adres e-mail."),
        ]
    )
    func usesExactBranches(localizer: OryLocalizer, count: Int, expected: String) {
        // Given
        let message = OryUIMessage(
            id: 4_000_048,
            text: "Please fill in at least one email field.",
            kind: .error,
            context: ["min_properties": .int(count), "actual_properties": .int(0), "property": .string("email")]
        )

        // When / Then
        #expect(message.localizedText(in: localizer) == expected)
    }

    @Test("Given a message with a timestamp, when it is localized, then the minutes until it are filled in")
    func fillsInMinutesUntil() {
        // Given
        let expiry = Date().addingTimeInterval(9 * 60 + 30).timeIntervalSince1970
        let message = OryUIMessage(
            id: 1_060_001,
            text: "You successfully recovered your account.",
            kind: .success,
            context: ["privileged_session_expires_at_unix": .double(expiry)]
        )

        // When
        let text = message.localizedText(in: english)

        // Then
        #expect(text.hasSuffix("within the next 10 minutes."))
    }

    @Test("Given a message with a retry time, when it is localized, then the wait is relative")
    func fillsInRelativeTime() {
        // Given
        let retry = Int(Date().addingTimeInterval(5 * 60).timeIntervalSince1970)
        let message = OryUIMessage(
            id: 4_010_012,
            text: "Too many failed login attempts.",
            kind: .error,
            context: ["retry_at_unix": .int(retry)]
        )

        // When / Then
        #expect(message.localizedText(in: english) == "Too many failed login attempts. Please try again in 5 minutes.")
        #expect(message.localizedText(in: german) == "Zu viele fehlgeschlagene Anmeldeversuche. Bitte versuchen Sie es in 5 Minuten erneut.")
    }

    @Test("Given a message with a date, when it is localized, then the date is formatted for the language and time zone")
    func formatsDates() throws {
        // Given
        let utc = try #require(TimeZone(identifier: "UTC"))
        let kiritimati = try #require(TimeZone(identifier: "Pacific/Kiritimati"))
        let message = OryUIMessage(
            id: 1_050_014,
            text: "Secret was used at 2020-06-15 12:00:00 +0000 UTC",
            kind: .info,
            context: ["used_at": .string("2020-06-15T12:00:00Z")]
        )

        // When / Then
        #expect(message.localizedText(in: OryLocalizer(localization: "en", timeZone: utc)) == "Secret was used at June 15, 2020")
        #expect(message.localizedText(in: OryLocalizer(localization: "de", timeZone: utc)) == "Geheimnis wurde am 15. Juni 2020 verwendet")
        #expect(message.localizedText(in: OryLocalizer(localization: "en", timeZone: kiritimati)) == "Secret was used at June 16, 2020")
    }

    @Test("Given a message id the client does not know, when it is localized, then the server text is used")
    func fallsBackForUnknownIDs() {
        // Given
        let message = OryUIMessage(id: 9_999_999, text: "A message from a newer Ory version.", kind: .info)

        // When / Then
        #expect(message.localizedText(in: german) == "A message from a newer Ory version.")
    }

    @Test("Given a message without the context its text needs, when it is localized, then the server text is used")
    func fallsBackForMissingContext() {
        // Given
        let message = OryUIMessage(id: 4_000_003, text: "length must be >= 8, but got 3", kind: .error)
        let rootLevelMessage = OryUIMessage(
            id: 4_000_048,
            text: "Please fill in at least 2 fields.",
            kind: .error,
            context: ["min_properties": .int(2), "actual_properties": .int(1), "property": .string("")]
        )

        // When / Then
        #expect(message.localizedText(in: german) == "length must be >= 8, but got 3")
        #expect(rootLevelMessage.localizedText(in: english) == "Please fill in at least 2 fields.")
        #expect(rootLevelMessage.localizedText(in: german) == "Please fill in at least 2 fields.")
    }

    @Test(
        "Given a message with a timestamp out of range, when it is localized, then the server text is used",
        arguments: [OryJSONValue.double(1e30), .double(.infinity), .double(.nan), .int(.max)]
    )
    func fallsBackForTimestampsOutOfRange(retryAt: OryJSONValue) {
        // Given
        let message = OryUIMessage(
            id: 4_010_012,
            text: "Too many failed login attempts.",
            kind: .error,
            context: ["retry_at_unix": retryAt]
        )

        // When / Then
        #expect(message.localizedText(in: german) == "Too many failed login attempts.")
    }
}
