import Foundation
import Testing
@testable import Ory

@Suite("OryClientError descriptions")
struct OryClientErrorDescriptionTests {

    @Test("Given a device authentication error, when it is described, then it reads as the grouped case")
    func deviceAuthenticationDescription() {
        // Given
        let error: any Error = OryClientError.deviceAuthentication(.cancelled)

        // When
        let description = error.localizedDescription

        // Then
        #expect(description == "Verification was cancelled.")
    }

    @Test("Given a failed step-up after enrollment, when it is described, then it includes the underlying reason")
    func stepUpAfterEnrollmentDescription() {
        // Given
        let error: any Error = OryClientError.deviceAuthentication(.stepUpAfterEnrollmentFailed(underlying: .notAuthenticated))

        // When
        let description = error.localizedDescription

        // Then
        #expect(description == "This device is set up, but verifying with it failed: You are not signed in.")
    }

    @Test("Given a server error with messages, when it is described, then it reads as the first message")
    func serverDescription() {
        // Given
        let message = OryUIMessage(id: 9_999_999, text: "A message from a newer Ory version.", kind: .error)
        let error: any Error = OryClientError.server(status: 400, id: nil, messages: [message])

        // When
        let description = error.localizedDescription

        // Then
        #expect(description == "A message from a newer Ory version.")
    }

    @Test(
        "Given errors, when they are described in German and Polish, then the descriptions are translated",
        arguments: [
            (OryClientError.notAuthenticated, "de", "Sie sind nicht angemeldet."),
            (OryClientError.notAuthenticated, "pl", "Musisz się zalogować."),
            (OryClientError.deviceAuthentication(.cancelled), "de", "Die Überprüfung wurde abgebrochen."),
            (OryClientError.deviceAuthentication(.cancelled), "pl", "Weryfikacja została anulowana."),
            (OryClientError.deviceAuthentication(.firstFactorNotAllowed), "pl", "Tego urządzenia nie można używać do logowania bez hasła. Zaloguj się w inny sposób."),
            (OryClientError.server(status: 500, id: nil, messages: []), "de", "Der Server hat einen Fehler gemeldet (Status 500)."),
            (OryClientError.server(status: 500, id: nil, messages: []), "pl", "Serwer zwrócił błąd (kod 500)."),
            (
                OryClientError.deviceAuthentication(.stepUpAfterEnrollmentFailed(underlying: .notAuthenticated)), "pl",
                "To urządzenie zostało skonfigurowane, ale weryfikacja za jego pomocą nie powiodła się: Musisz się zalogować."
            ),
        ]
    )
    func translatedDescriptions(error: OryClientError, localization: String, expected: String) {
        // When
        let description = error.description(in: OryLocalizer(localization: localization))

        // Then
        #expect(description == expected)
    }

    @Test("Given a server error with a known message, when it is described in German, then it reads as the translated message")
    func translatedServerMessage() {
        // Given
        let message = OryUIMessage(
            id: 4_000_003,
            text: "length must be >= 8, but got 3",
            kind: .error,
            context: ["min_length": .int(8), "actual_length": .int(3)]
        )
        let error = OryClientError.server(status: 400, id: nil, messages: [message])

        // When
        let description = error.description(in: OryLocalizer(localization: "de"))

        // Then
        #expect(description == "Die Länge muss >= 8 sein, 3 erhalten.")
    }

    @Test("Given a PIN policy violation, when it is described in German, then the count is filled in")
    func translatedPINViolation() {
        // Given
        let error = OryClientError.pinPolicyViolation(.tooShort(minimumLength: 6))

        // When
        let description = error.description(in: OryLocalizer(localization: "de"))

        // Then
        #expect(description == "Verwenden Sie eine PIN mit mindestens 6 Zeichen.")
    }
}
