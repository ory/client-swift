# OryClient

A Swift client for [Ory](https://www.ory.sh) identity, for native iOS apps. It drives Ory's
self-service flows — sign-in, registration, email verification — and device authentication
with a PIN or Face ID / Touch ID, backed by the Secure Enclave and App Attest.

`OryClient` has no UI. It gives you flow data to render and methods to submit, so the screens
stay yours.

> **Alpha.** The public API may still change between `0.x` releases. See
> [Compatibility and stability](#compatibility-and-stability).

## Requirements

- iOS 14.0+ (or macOS 14.0+)
- Xcode 26+ (Swift 6.2)
- An Ory project

For the SwiftUI example and its device-authentication setup, start with
[Example app](#example-app). The example has a higher iOS deployment target than the package.

## Supported methods

OryClient completes these methods, and each is covered by end-to-end tests against Ory:

| Method | Where |
| --- | --- |
| Password | Sign-in, registration, re-authentication, changing the password in settings |
| One-time code | Passwordless sign-in and registration, verification, recovery |
| Profile traits | Registration (including two-step registration) and settings |
| Identifier-first sign-in | Sign-in that asks for the identifier first |
| Authenticator app (TOTP) | Linking and unlinking in settings, second factor at sign-in |
| Backup codes | Creating, confirming, and showing them in settings, second factor at sign-in |
| Device authentication | Passwordless sign-in and second factor with a PIN or Face ID / Touch ID, device management |

It does not complete social sign-in (OpenID Connect), SAML, passkeys, security keys (WebAuthn),
captchas, or magic links. When your project enables one of them, its fields and buttons still
arrive in flows, so hide them (see [Signing in](#signing-in)). Submitting social sign-in throws
`OryClientError.browserLocationChangeRequired`.

A project that protects sign-in, registration, recovery or verification with a captcha cannot be
used natively: Ory rejects every submit without a solved challenge, and OryClient cannot show
one. `flow.requiresCaptcha` reports it before the user fills in the form, and a submit throws
`OryClientError.captchaRequired`.

## Installation

Add the package in Xcode (*File ▸ Add Package Dependencies…*) or in `Package.swift`:

```swift
.package(url: "https://github.com/ory/client-swift.git", .upToNextMinor(from: "0.4.0"))
```

Use `.upToNextMinor(from:)`, or **Up to Next Minor Version** in Xcode. Xcode suggests
**Up to Next Major Version**, which would also take releases that can break your build. See
[Compatibility and stability](#compatibility-and-stability).

Then add the `Ory` product to your target's dependencies. The module is `Ory`; the client type
is `OryClient`.

Device authentication on a physical iOS device additionally needs **App Attest**, signing
through a paid Apple Developer Program team, and an App ID registered to that team. Configure
your Ory project's iOS App ID allow-list with `<TeamID>.<BundleID>` to bind keys to your app.
See [physical-device setup](#physical-device--apple-app-attest) for the entitlement and signing
steps. Sign-in, registration, and verification do not require App Attest.

## Getting started

Create one client and share it:

```swift
import Ory

let ory = OryClient(configuration: OryClientConfiguration(
    projectURL: URL(string: "https://your-slug.projects.oryapis.com")!
))
```

The project URL must use `https`. `http` works only for a server on the same machine (`localhost`,
`127.0.0.1` or `[::1]`); with any other URL every request throws `OryClientError.unexpectedResponse`
and nothing is sent.

By default the session token is stored in the Keychain, so the user stays signed in across
launches. Pass your own `OrySessionStorage` if you need different behavior.

## Signing in

Ory decides which fields a sign-in needs, so you render what the flow gives you rather than
hardcoding a form:

```swift
let flow = try await ory.createLoginFlow()

// `flow.nodes` is what to render; `flow.actions` are the buttons.
var values = flow.makeValues()
values[.identifier] = email
values[.password] = password

let action = flow.actions.first { $0.value == "password" }!

switch try await ory.submitLoginFlow(flow, values: values, pressing: action) {
case .success(let result):
    // Signed in. The token is already stored. `result.verification` and
    // `result.secondFactorEnrollment` name a step the project asks for next, if any.
    print(result.session.identity?.id ?? "")
case .pending(let next):
    // Not done: re-render `next` — it carries the validation messages, or the next step.
    render(next)
@unknown default:
    // A result added in a later OryClient release.
    showUnsupportedStep()
}
```

A wrong identifier or password does not throw. The submit returns `.pending` with message
`OryUIMessage.ID.invalidCredentials` (4000006) in `next.messages`, so the user can correct the
form. Compare message ids with the named constants on `OryUIMessage.ID`, or with a number for an
id that has no constant: `message.id == 4_000_003`. When the project asks for the identifier on a
step of its own, an unknown identifier gets message 4000037 on that field instead.

When the project signs in verified addresses only, a correct password for an unverified address
throws `OryClientError.addressVerificationRequired` with the verification flow the server already
started. Open it with `getVerificationFlow(id:)`, then let the user sign in again.

When the project offers several methods — for example a password and a one-time code —
`flow.availableMethods` lists them. Show one at a time: render every node and action whose group
is the chosen method or is not in `availableMethods`. The second part keeps shared and
step-navigation controls, such as the identifier and the Continue button of an identifier-first
step, which belong to no method.

Hide the methods OryClient does not complete. Device authentication has its own methods, such
as `loginWithDevice(pin:)`, so its fields do not belong in the form either:

```swift
let hidden: Set<OryNodeGroup> = [.oidc, .saml, .passkey, .webauthn, .captcha, .link, .deviceAuthn]
let methods = flow.availableMethods.filter { !hidden.contains($0) }
let chosenMethod = methods.first   // or the one picked in your method picker
let isShown = { (group: OryNodeGroup) in
    !hidden.contains(group) && (!methods.contains(group) || group == chosenMethod)
}
let fields = flow.nodes.filter { isShown($0.group) }
let buttons = flow.actions.filter { isShown($0.group) }
```

`createRegistrationFlow()` / `submitRegistrationFlow(_:values:pressing:)` work the same way, as
do the verification flow methods. After a registration, `result.verification` is set only when the
project runs the `show_verification_ui` hook, which a new Ory Network project does not: let the
user verify the address in a flow from `createVerificationFlow()`, which sends a new code when they
submit the address.

Reading and ending the session:

```swift
let session = try await ory.currentSession()   // throws .notAuthenticated when signed out
try await ory.logout()                         // revokes server-side, then clears local state
```

Observing whether a token is stored, for example to return to sign-in from any screen:

```swift
.task {
    for await state in ory.authenticationState {
        if state == .signedOut { route = .signIn }
    }
}
```

`.signedIn` means a token is stored, not that the journey is complete: recovery stores the token
before the user sets a new password, and a sign-in can still need a verification. Its
`OrySignedInState` names a second factor still pending and whether this device's PIN is locked, as
far as the client has seen. After a sign-in, read it once:

```swift
if case let .signedIn(signedIn) = await ory.currentAuthenticationState,
   signedIn.pendingStep == .secondFactor {
    showSecondFactor()
}
```

## Recovering an account

Recovery sends a code to an address of the account. Ory decides the steps, so render each flow the
submit returns, as for sign-in, and read the step from `flow.state`:

1. `.recoveryAwaitingAddress`: the user enters an email address or phone number of the account.
2. `.recoveryAwaitingAddressChoice`: the user picks where to send the code. Each address is a
   button in `flow.recoveryAddressActions`, labelled with the masked address, for example
   `al****@example.com`. Ory skips this step when the account has no other address.
3. `.recoveryConfirmingAddress`: the user enters the picked address in full. Ory skips it when they
   picked the address they entered.
4. `.recoveryAwaitingCode`: the user enters the code. `flow.resendCodeAction` sends a new one.

`flow.previousStepAction` goes back from steps 3 and 4. Ory does not say whether an address is
right, so an unknown or mistyped address also reaches step 4, and no code arrives. Ory Network
turns the choice of address on for new projects. A project without it asks for the email address
(`.chooseMethod`), then for the code (`.sentEmail`).

```swift
switch try await ory.submitRecoveryFlow(flow, values: values, pressing: action) {
case .success(let result):
    // Signed in with a privileged session. Set a new password on the settings flow it names.
    if let settings = result.settings {
        let settingsFlow = try await ory.getSettingsFlow(id: settings.flowID)
    }
case .pending(let next):
    render(next)
@unknown default:
    showUnsupportedStep()
}
```

The project must enable the `use_continue_with_transitions` feature flag for recovery.

## Device authentication

Enroll once from a signed-in session, then sign in on that device without a password.

```swift
// Check what this device can do before offering it.
if ory.availableDeviceAuthenticationMethods.contains(.pin) {
    try await ory.enrollDevice(name: UIDevice.current.name, protection: .pin(chosenPIN))
}

// On later launches:
switch try await ory.deviceEnrollment() {
case .enrolled(.pin):
    let authenticated = try await ory.loginWithDevice(pin: enteredPIN)
case .enrolled(.platform):
    let authenticated = try await ory.loginWithDevice() // Prompts for Face ID or Touch ID.
default:
    break // Show the password sign-in.
}
```

The protection you enroll with decides what the device can do. The enrolled key decides how each
call verifies the user, so the same two calls cover every protection:

| Protection at enrollment | Step up to AAL2                  | Passwordless sign-in       |
| ------------------------ | -------------------------------- | -------------------------- |
| `.none`                  | `authenticateWithDevice()`       | Not available              |
| `.pin(pin)`              | `authenticateWithDevice(pin:)`   | `loginWithDevice(pin:)`    |
| `.biometrics`            | `authenticateWithDevice()`       | `loginWithDevice()`        |

A biometric enrollment is bound to the faces or fingerprints enrolled on the device at that
moment. When one is added or removed later, biometric sign-in throws
`OryClientError.deviceAuthentication(.biometricsChanged)` and forgets the key on this device, so
`deviceEnrollment()` reports `.notEnrolled`: sign the user in another way and offer biometric
enrollment again.

The PIN never leaves the device and is never sent to Ory: it unlocks a secret sealed in the
Secure Enclave, which produces a proof the server verifies. **The server is the only thing that
can tell you a PIN is wrong**, and it counts failed attempts — after the project's limit the key
locks. Recover with `resetDevicePIN(newPin:)`, which proves the device by its key rather than by
the old PIN.

`OryClient` checks every new PIN against a PIN policy before `enrollDevice(name:protection:)`
and `resetDevicePIN(newPin:)`, and throws `OryClientError.pinPolicyViolation` for a PIN that
breaks it. The default policy, `OryPINPolicy.default`, accepts 4 to 32 characters and rejects a
PIN that repeats one character (`1111`) or is a run of consecutive digits (`1234`, `9876`). The
client reads the digits of every script as `0` to `9`, so `٢٥٨٠` and `2580` are the same PIN on every
keyboard and for every policy, and an empty PIN is always too short. Pass your own policy in
`OryClientConfiguration(projectURL:pinPolicy:)`; it replaces the default, so call
`OryPINPolicy.default` inside it to keep the default rules:

```swift
let sixDigits = OryPINPolicy { pin in
    if let violation = OryPINPolicy.default.violation(for: pin) { return violation }
    guard pin.count >= 6 else { return .tooShort(minimumLength: 6) }
    guard pin.allSatisfy({ $0.isASCII && $0.isNumber }) else {
        return .custom(message: String(localized: "Use digits only."))
    }
    return nil
}
let ory = OryClient(configuration: OryClientConfiguration(projectURL: projectURL, pinPolicy: sixDigits))
```

Call `policy.violation(for:)` while the user types to show the problem before calling `OryClient`.

**Allow relaxed attestation for testing**
(`selfservice.methods.deviceauthn.config.insecure_allow_relaxed_attestation`) must be off in
production. While it is on, Ory also accepts keys without hardware protection, such as those of the
Simulator. Ory Network forces it off on production projects; on a self-hosted server, turn it off
yourself.

### Managing devices

An account can hold several enrolled devices, so give users a way to see and revoke them —
a lost phone should not stay able to sign in, and an account is capped at 30 enrolled keys.

```swift
for device in try await ory.enrolledDevices() {
    print(device.name, device.isCurrentDevice ? "(this device)" : "")
}

try await ory.removeDevice(lostPhone)   // revoke another device
try await ory.removeDevice()            // revoke this one
```

When the list does not contain this device's key, for example because the user removed this
device on another one, `enrolledDevices()` forgets the key, so read `deviceEnrollment()` after it.

A step-up that Ory rejects because of the key throws one of these `.deviceAuthentication` errors.
Offer another second factor, then call `enrolledDevices()`.

- `.reenrollmentRequired`: Ory no longer accepts the key. The key is forgotten.
- `.keyNotRegistered`: the signed-in account does not have the key. The key is forgotten only when
  the device list of its own account confirms that; it stays while Ory does not show the
  complete list, for example before the second factor.
- `.enrolledForAnotherAccount`: the key belongs to another account and stays.

When the list still contains the key, the key stays and Ory's `.server` error is thrown.

Signed out, Ory answers every failed device sign-in the same way, so a removed PIN key fails like a
wrong PIN; a password sign-in followed by `enrolledDevices()` clears it.

## Handling errors

Everything throws `OryClientError`. Match the cases you can act on, and always keep a fallback —
new cases are added as Ory grows new conditions. Device authentication errors are grouped under
`OryClientError.deviceAuthentication`, for example `.deviceAuthentication(.cancelled)`. Each
error's `localizedDescription` is a sentence you can show the user. When you cancel the task that
awaits a call, the call throws `CancellationError` instead:

```swift
do {
    try await ory.enrollDevice(name: deviceName, protection: .pin(pin))
} catch OryClientError.secondFactorRequired {
    // Valid session, but this change needs a second factor first. Start one with
    // createLoginFlow(options: OryLoginFlowOptions(aal: .aal2)).
} catch OryClientError.reauthenticationRequired {
    // Still signed in, but the session is too old for a privileged change. Ask again with
    // createLoginFlow(options: OryLoginFlowOptions(refresh: true)).
} catch OryClientError.flowExpired(let replacementFlowID) {
    // Flows are short-lived. Show the flow that continues this one:
    // continueExpiredLoginFlow(replacementFlowID: replacementFlowID, options: options).
} catch let OryClientError.server(status, id, messages) {
    // Anything else the server said. `id` is the stable discriminator, `messages` is
    // user-facing text you can show as-is.
    show(messages.map(\.localizedText))
} catch {
    showGenericError()
}
```

Quick Help in Xcode documents every case, including which methods throw it.

## Timeouts

A request fails with `OryClientError.network` when no new data arrives for 60 seconds. Set another
value with `requestTimeout`:

```swift
let config = OryClientConfiguration(projectURL: projectURL, requestTimeout: 45)
```

Keep it above 30 seconds. On Ory Network a submit waits for your project's web hooks until 30 seconds
after the request started; a self-hosted server sets this limit with `serve.public.request_timeout`.
With a shorter timeout the app reports a network error, although Ory may still create the account or
the session. The timeout is not a limit for the whole call: to limit a whole call, cancel the task
that awaits it.

The client uses the proxy settings of the device.

## Certificate pinning

By default the client accepts every server the system trusts. With `pinnedPublicKeys` it also needs
one of your public keys anywhere in the server's certificate chain:

```swift
let config = OryClientConfiguration(
    projectURL: projectURL,
    pinnedPublicKeys: [currentKeyPin, backupKeyPin]
)
```

**Pin only when a security policy asks for it and you control the certificates**, usually on a
self-hosted server. When no pin matches any more, nobody can sign in.
[Apple](https://developer.apple.com/news/?id=g9ejcf8y) and
[Android](https://developer.android.com/privacy-and-security/security-ssl) advise against pinning in
most cases.

**On Ory Network, also with a custom domain, we advise against it.** Ory renews the certificates and
can change the certificate authority (CA). If your policy still asks for pins there, pin the root of
the chain and the roots of other CAs that Ory may switch to, never the certificate of the server or
an intermediate one. A root that Ory does not use is no backup, and Ory does not promise which CAs it
uses, so a change can still stop every sign-in.

- Always add the pin of a backup key that you can switch to.
- The client reads the pins when you create it. To replace them without an update of your app, load
  them from a server of your own first, and keep the last ones on the device.
- The pins apply to `OryClient` only. A browser that your app opens does not check them.
- With pins the project URL must use `https`, also for a server on your own machine, because `http`
  has no key to check.

This command prints the pin of the public key in a certificate:

```sh
openssl x509 -in certificate.pem -pubkey -noout | openssl pkey -pubin -outform der |
  openssl dgst -sha256 -binary | openssl enc -base64
```

A server without a pinned key gets no request, and the call throws `OryClientError.network` with
`OryCertificatePinningError`. An outdated pin causes it, but so does a company proxy that intercepts
the connection:

```swift
} catch let OryClientError.network(underlying) where underlying is OryCertificatePinningError {
    // Load new pins and create a new client, or ask the user to update the app.
}
```

Before you release, try the app with a wrong pin and check that it throws this error.

## Localization

OryClient speaks your app's language. Error descriptions (`localizedDescription`), the default
Face ID and Touch ID prompt messages, and every message Ory sends (`OryUIMessage.localizedText`:
validation errors, hints, field labels) come translated into the 83 languages that Ory Elements
ships. You do not need to translate them yourself.

```swift
errorLabel.text = flow.messages.first?.localizedText
nameField.placeholder = field.label?.localizedText
```

The client uses the language your app runs in, never a device language your app does not support:
an app localized only in English shows English on a German iPhone. Declare the languages your app
supports, with a String Catalog, `.lproj` folders or `CFBundleLocalizations`, and the client follows
them. When your app sets `CFBundleAllowMixedLocalizations` to `YES`, the client follows the device
languages instead, as system frameworks do.

`localizedText` fills in the message's context: dates in the app's locale, lists joined for the
language, and field names such as "password" translated. For a message the client has no
translation for, for example one added by a newer Ory version, it returns `text`, the English text
as Ory sent it.

To use your own wording for a message, match its `id` and build the text from its `context`:

```swift
if message.id == 4_000_003, case let .int(minimum)? = message.context["min_length"] {
    errorLabel.text = String(localized: "Use at least \(minimum) characters.")
} else {
    errorLabel.text = message.localizedText
}
```

To use your own Face ID or Touch ID prompt, pass `biometricSignInReason` and
`biometricEnrollReason` to `OryClientConfiguration`.

## Testing

`OryTestDoubles` is for test targets only. Do not link it to your app target: it keeps session tokens
and keys in memory, without the protection of the Keychain and the Secure Enclave.

Depend on `OryClientProtocol`, not the concrete client, and inject the shipped stub:

```swift
import OryTestDoubles

let stub = OryClientStub(currentSessionResult: .failure(.sessionExpired))
let viewModel = ProfileViewModel(ory: stub)
```

The stub's `authenticationState` sends only what a test sets with `authenticationState:` and
`setAuthenticationState(_:)`; calls such as `logout()` do not change it.

`OryTestDoubles` also ships in-memory replacements for the Keychain-backed storage, so
tests never touch the real Keychain. `usingInsecurePINSealingForTests()` logs a fault when it is
called outside a test, also in a release build. On the iOS Simulator, `OrySimulator` provides relaxed
device attestation so device-authentication flows can be exercised without real hardware — it
compiles to nothing in device builds. Its `usingLegacyDataTaskTransport()` configuration method
runs requests through the transport the client uses on iOS 14, whose Simulator no longer runs on
current macOS versions.

## Example app

`Examples/OryClientExample` is a small SwiftUI app covering sign-in, registration, verification,
PIN and biometric enrollment, passwordless sign-in, and second-factor step-up.

### Choose where to run

**For a first run, use the iOS Simulator with a development Ory project that has relaxed
attestation enabled.** This lets you try device authentication without a paid Apple membership.

| Run destination | Attestation used by the example | Ory requirements for device authentication |
|-----------------|---------------------------------|--------------------------------------------|
| iOS Simulator (Debug or Release) | Mock, self-signed attestation from `OrySimulator` | Development project with **Allow relaxed attestation for testing** enabled |
| Physical iPhone (Debug or Release) | Apple App Attest | Device authentication enabled; for relaxed attestation off, use the App Attest `production` environment |

The choice is made by `#if targetEnvironment(simulator)` in
[`AppComponents.swift`](Examples/OryClientExample/OryClientExample/AppComponents.swift), **not
by `DEBUG`**. A Debug build on an iPhone uses real App Attest. The simulator implementation is
compiled out of device builds; the SDK does not fall back to it when App Attest fails.

These requirements concern device enrollment and PIN/biometric device sign-in. You can try
ordinary sign-in, registration, and verification on the Simulator without relaxed attestation.

### Common setup

1. Open [`OryClientExample.xcodeproj`](Examples/OryClientExample/OryClientExample.xcodeproj)
   in Xcode and select the `OryClientExample` scheme. The example app currently targets iOS 26.0+;
   use Xcode 26+ and a compatible Simulator runtime or device.
2. Set the `ORY_PROJECT_URL` build setting of the `OryClientExample` target to your Ory
   project's public API URL, or pass it on the command line:
   `xcodebuild … ORY_PROJECT_URL=https://<your-slug>.projects.oryapis.com`. The checked-in URL
   is a placeholder. The app reads it in
   [`AppConfiguration.swift`](Examples/OryClientExample/OryClientExample/AppConfiguration.swift).
3. To try device authentication, enable the `deviceauthn` method in that project. Sign in or
   register before enrolling a device. Passwordless device sign-in also requires the project's
   first-factor options (`first_factor`, and `ios_biometric_first_factor` for biometrics).

### Simulator — relaxed attestation

1. Use an Ory **development** project and enable **Allow relaxed attestation for testing**
   (`selfservice.methods.deviceauthn.config.insecure_allow_relaxed_attestation`). A project
   named "staging" does not enable this automatically. Ory Network permits this setting only
   on development projects and forces it off on production projects.
2. If the project has an iOS App ID allow-list (`ios_app_ids`), pass one of its entries to the
   simulator authenticator in `AppComponents.swift`, for example
   `RelaxedDeviceKeyAuthenticator(appID: "YOURTEAMID.com.yourcompany.OryClientExample")`.
   The example's default `RelaxedDeviceKeyAuthenticator()` supplies no App ID and works only
   when that list is empty. Relaxed attestation does **not** disable App ID checks.
3. Select an **iPhone Simulator** destination and run. No physical-device provisioning profile
   or paid Apple membership is needed. Keep normal Simulator signing enabled so the app can
   save sessions and device keys in the Keychain.

Mock keys are for testing: the backend gives them a limited lifetime and rejects them after
relaxed attestation is disabled. Enroll again on a physical device to test real attestation.

### Physical device — Apple App Attest

1. Use an Apple Developer Program membership, either individual or organization, with access
   to signing resources. Apple's free **Personal Team** does not support App Attest. The
   standard program is sufficient: neither Enterprise membership nor App Store publication
   is required. See Apple's [capability matrix](https://developer.apple.com/help/account/reference/supported-capabilities-ios/)
   and [membership details](https://developer.apple.com/support/compare-memberships/) (normally
   99 USD per year, or local pricing).
2. In the app target's **Signing & Capabilities**, enable **Automatically manage signing** and
   select your paid team. Replace the checked-in `sh.ory.OryClientExample` Bundle Identifier
   with a unique identifier registered to your team, such as `com.yourcompany.OryClientExample`.
   The project has no team set, and the checked-in identifiers are not shared signing
   credentials. If running tests on the device, configure the test targets' teams and Bundle
   Identifiers too.
3. Enable **App Attest** for that App ID and app target, and let Xcode create or update the
   provisioning profile. The app's
   [`OryClientExample.entitlements`](Examples/OryClientExample/OryClientExample/OryClientExample.entitlements)
   already sets `com.apple.developer.devicecheck.appattest-environment` to `production`.
   Keep that value when relaxed attestation is off, including for Debug builds against staging.
4. Add your actual `<TeamID>.<BundleID>` to the Ory project's
   `selfservice.methods.deviceauthn.config.ios_app_ids` allow-list. Update this entry whenever
   you change teams or Bundle Identifiers. An empty list disables App ID pinning; configure
   it to restrict device keys to your app.
5. Select a connected physical iPhone that supports App Attest, complete Xcode's device setup
   (including Developer Mode if prompted), then run and enroll the device.

Apple's App Attest `development`/`production` environment, Xcode's Debug/Release configuration,
and Ory's development/production project environment are separate settings. Apple's
`development` environment still uses real Apple attestation, but the Ory backend accepts it
only with relaxed attestation enabled. A physical device alone is therefore insufficient for
strict validation if the entitlement is set to `development`. See Apple's
[App Attest environment guide](https://developer.apple.com/documentation/devicecheck/preparing-to-use-the-app-attest-service).

### Troubleshooting setup

| Error or symptom | Cause and next step |
|------------------|---------------------|
| `Unable to validate the key attestation: certificate chain verification failed: x509: certificate signed by unknown authority` on the Simulator | The example sends a self-signed mock chain. Enable relaxed attestation on a development project, or follow the physical-device setup for strict validation. This is attestation validation, not an HTTPS certificate problem. |
| `Personal development teams ... do not support the App Attest capability` | The selected team is free. Select a paid team or use the Simulator route. Changing only the Bundle Identifier does not add App Attest support. |
| `Cannot create a iOS App Development provisioning profile for "sh.ory.OryClientExample"` | Read the accompanying Xcode error: check team capability support, ownership of the Bundle Identifier, and the App Attest provisioning profile. Use your own identifier and paid team for App Attest. |
| `iOS attestation was created in the development environment, which is not allowed` | Real-device attestation used Apple's `development` environment while Ory relaxed attestation is off. Set the entitlement to `production`, rebuild, and enroll a new key. |
| `App ID is not allowed` | Match the project's `ios_app_ids` entry to the signing team's `<TeamID>.<BundleID>`. On the Simulator, also pass that entry as the mock authenticator's `appID`. |

## Compatibility and stability

`OryClient` is in alpha.

- **Versions.** Versions are `MAJOR.MINOR.PATCH`, and the same rules apply before and after 1.0.
  A **patch** (`1.0.0` to `1.0.1`) contains only fixes and is safe to take automatically. A
  **minor** release (`1.0` to `1.1`) adds features and may change or remove public API, so your
  code may need changes: read the [changelog](CHANGELOG.md) first. A **major** release needs a
  migration.
- **Backend.** `OryClient` works with Ory Network and with self-hosted Ory Kratos from the latest
  release of the Ory Enterprise License (OEL). Each version of `OryClient` passes its end-to-end
  tests against the OEL release that is the latest at that time. Device authentication is not
  available in open-source Ory Kratos.
- **Support for older releases.** Critical security fixes are also released for the previous
  minor version. Other fixes ship only in the newest version. Every request carries an
  `Ory-Client` header with the client version, so Ory can see which versions are still in use.
  A backend change that breaks an older release is announced in the changelog first.

## Privacy

By default, requests to your project carry an `Ory-Client-Installation-Id` header: a random
UUID created on first use and kept in a file excluded from backups. It tells Ory whether a request
comes from a new install. Reinstalling the app or moving to another device gives a new ID, and
the ID holds nothing about the user or the device. Read it with `OryInstallationID.current()`.

The package's privacy manifest declares the ID as a "Device ID" used for app functionality.
Declare it in your app's privacy details on the App Store too, or turn it off:

```swift
let config = OryClientConfiguration(projectURL: projectURL, sendsInstallationID: false)
```

The manifest also declares the email address and the user ID (the Ory identity ID), linked to
the user, for app functionality. Declare them in your app's privacy details as well, together
with every other trait your identity schema defines, such as a name or a phone number: the
package sends them to Ory too, but it cannot know your schema.

## License

Apache 2.0. See [LICENSE](LICENSE).
