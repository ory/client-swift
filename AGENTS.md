# OryClient for iOS: guide for AI agents

This guide is for AI coding agents that add Ory to an iOS app with this package: sign-in,
registration, verification, account recovery, account settings, and device authentication. It gives
the rules, the call for each task, and the mistakes to avoid. The [README](README.md) explains each
topic in full, and Quick Help in Xcode documents every public symbol and the errors it throws.

This package is not the generated Ory REST SDK. Before it, this repository was `ory/sdk-swift` and
shipped a generated `OrySDK` module with `FrontendAPI`. Neither exists here: import `Ory`, use the
types in this guide and in Quick Help, and do not call Ory endpoints yourself.

## Rules

- `OryClient` has no UI. Build each Ory screen from the flow the client returns. The Ory project
  decides which fields a flow has, so never hardcode a form.
- Create one `OryClient` per Ory project when the app starts, and share it. Let view models depend
  on `OryClientProtocol`, or on the one protocol they use, such as `OryLoginFlow`, so tests can pass
  a stub.
- Never read, store, or send the session token. Each sign-in stores it, in the Keychain by default,
  and `logout()` removes it.
- Offer only the methods in [Supported methods](README.md#supported-methods). Hide the fields and
  buttons of the others.
- Show users `localizedText` of an `OryUIMessage` and `localizedDescription` of an error. Both are
  in the app's language; `OryUIMessage.text` is the English original.
- A wrong password or code does not throw. The submit returns `.pending` with the reason in the
  flow's messages.
- End every `switch` over a client enum, such as `OryFlowResult` or `OryClientError`, with
  `@unknown default:`, or with `default:` when you handle only some cases. End every `do` block with
  a plain `catch`. Minor releases add cases.
- Some features need a setting in the Ory project, named in their section below. Tell the developer
  to turn it on; the client cannot.

## Add the package

Add it with Swift Package Manager, as [Installation](README.md#installation) shows:

```swift
.package(url: "https://github.com/ory/client-swift.git", .upToNextMinor(from: "0.4.0"))
```

Keep `.upToNextMinor(from:)`, because a minor release can change the public API.

| Product          | Link it to        | Contents                                                       |
| ---------------- | ----------------- | -------------------------------------------------------------- |
| `Ory`            | The app target    | `OryClient` and every model. `import Ory`.                     |
| `OrySimulator`   | The app target    | Device authentication on the iOS Simulator. Empty on a device. |
| `OryTestDoubles` | Test targets only | `OryClientStub` and in-memory storage                          |

## Configure the client

```swift
import Foundation
import Ory

let ory = OryClient(configuration: OryClientConfiguration(
    projectURL: URL(string: "https://your-slug.projects.oryapis.com")!
))
```

`projectURL` must use `https`; `http` works only for `localhost`, `127.0.0.1` and `[::1]`.

Every other parameter of `OryClientConfiguration` has a default. Set one only when the app needs it:

| Parameter                                                        | Use it to                                                             |
| ---------------------------------------------------------------- | --------------------------------------------------------------------- |
| `sessionStorage`                                                 | Keep the session token somewhere other than the Keychain              |
| `deviceKeyAuthenticator`                                         | Use `RelaxedDeviceKeyAuthenticator()` on the Simulator (below)        |
| `pinPolicy`                                                      | Set the rules a new device PIN must follow                            |
| `biometricSignInReason`, `biometricEnrollReason`                 | Replace the text of the Face ID and Touch ID prompts                  |
| `requestTimeout`                                                 | Change how long a request waits for new data, 60 seconds by default   |
| `pinnedPublicKeys`                                               | Accept only servers with one of these keys, see the warning below     |
| `sendsInstallationID`                                            | Turn off the installation ID header, see [Privacy](README.md#privacy) |
| `requestInterceptors`, `responseInterceptors`, `networkObserver` | Add request headers, or observe requests and responses                |

Keep `requestTimeout` above 30 seconds, because a submit can wait that long for web hooks, see
[Timeouts](README.md#timeouts).

Do not set `pinnedPublicKeys` unless the developer asks for it, and never invent a pin: with a wrong
one nobody can sign in. Read [Certificate pinning](README.md#certificate-pinning) first.

Device authentication on the Simulator needs `OrySimulator`, as the example app does in
`Examples/OryClientExample/OryClientExample/AppComponents.swift`:

```swift
#if targetEnvironment(simulator)
import OrySimulator
#endif

let deviceKeyAuthenticator: any OryDeviceKeyAuthenticator = {
    #if targetEnvironment(simulator)
    RelaxedDeviceKeyAuthenticator()
    #else
    OryAppAttestKeyAuthenticator()
    #endif
}()
```

## Find the call

| Task                                            | Call                                                                          |
| ----------------------------------------------- | ----------------------------------------------------------------------------- |
| Sign in                                         | `createLoginFlow()`, `submitLoginFlow(_:values:pressing:)`                    |
| Ask for the second factor                       | `createLoginFlow(options: OryLoginFlowOptions(aal: .aal2))`                   |
| Confirm the user before a privileged change     | `createLoginFlow(options: OryLoginFlowOptions(refresh: true))`                |
| Create an account                               | `createRegistrationFlow()`, `submitRegistrationFlow(_:values:pressing:)`      |
| Verify an email address or phone number         | `createVerificationFlow()`, `submitVerificationFlow(_:values:pressing:)`      |
| Recover an account                              | `createRecoveryFlow()`, `submitRecoveryFlow(_:values:pressing:)`              |
| Change the password, profile, or second factors | `createSettingsFlow()`, `submitSettingsFlow(_:values:pressing:)`              |
| Open a flow by its ID                           | `getLoginFlow(id:)`, `getVerificationFlow(id:)`, `getSettingsFlow(id:)`, …    |
| Replace an expired flow                         | `continueExpiredLoginFlow(replacementFlowID:options:)`, and one for each flow |
| Read the session                                | `currentSession()`                                                            |
| Sign out                                        | `logout()`                                                                    |
| Follow whether the user is signed in            | `authenticationState`, `currentAuthenticationState`                           |
| Use a device key                                | See [Device authentication](#device-authentication)                           |

A settings flow, a second-factor login, and a login with `refresh: true` need a signed-in user.

## Run a flow

Every flow is the same loop:

1. Create the flow. When `flow.requiresCaptcha` is `true`, tell the user that this flow is not
   available in the app: Ory rejects every submit without a solved captcha.
2. Render it (see [Render a flow](#render-a-flow)) and bind the inputs to `flow.makeValues()`.
3. Submit the values with the action (button) the user pressed.
4. On `.pending(next)`, render `next`. It holds the next step, or the same step with validation
   messages. `next.makeValues(keeping: values)` keeps what the user typed, except passwords and
   codes.
5. On `.success(result)`, check the result for a next step (see
   [After a flow succeeds](#after-a-flow-succeeds)).

```swift
var values = flow.makeValues()
values[field] = text
values[.identifier] = email

switch try await ory.submitLoginFlow(flow, values: values, pressing: action) {
case .success(let result):
    route(after: result)
case .pending(let next):
    values = next.makeValues(keeping: values)
    flow = next
@unknown default:
    showUnsupportedStep()
}
```

Hidden fields, such as the CSRF token, are not in `nodes` or in the values. The client sends them.

## Render a flow

- `flow.nodes` are the visible nodes in display order, and `flow.actions` are the buttons. Pass the
  pressed one as `pressing:`.
- Switch over `node.content`, with a `default:` for node kinds added later:
  - `.input(field)`: a field. Read `field.kind` (`.text`, `.email`, `.password`, `.checkbox`, …),
    `field.label?.localizedText`, `field.isRequired`, and `field.autocomplete` for the text content
    type. Bind it to `values[field]`. For a one-time code, `field.maxLength` is the length of the
    code. Show a number pad when `field.inputMode` is `nil` or `.numeric`, and `.asciiCapable` for
    any other value, because the code can have letters.
  - `.text(message)`: text to show, such as the key of an authenticator app.
  - `.image(url:)`: an image, such as the QR code of an authenticator app.
  - `.link(label:url:)`: a link.
- Show `flow.messages` above the form and `node.messages` next to their field. Style them by
  `message.kind` (`.error`, `.info`, `.success`).
- The client translates messages into the languages the app declares, see
  [Localization](README.md#localization).
- Recognize a message by `message.id`, never by its text: `message.id == .invalidCredentials`, or a
  number for an ID without a constant, such as `message.id == 4_000_003`.
- When `availableMethods` lists more than one method, let the user pick one, and preselect
  `flow.activeMethod`. Show each node and action whose group is the chosen method or is not a method
  at all. Hide the methods the client does not complete, and device authentication, which has its
  own calls:

```swift
let hidden: Set<OryNodeGroup> = [.oidc, .saml, .passkey, .webauthn, .captcha, .link, .deviceAuthn]
let methods = flow.availableMethods.filter { !hidden.contains($0) }
// Keep the user's choice in UI state keyed by `flow.id`. It is nil before a choice.
let chosen = picked.flatMap { methods.contains($0) ? $0 : nil }
    ?? methods.first { $0 == flow.activeMethod } ?? methods.first
let isShown = { (group: OryNodeGroup) in
    !hidden.contains(group) && (!methods.contains(group) || group == chosen)
}
let fields = flow.nodes.filter { isShown($0.group) }
let buttons = flow.actions.filter { isShown($0.group) }
```

`OryFlow` also names the buttons and data of common steps. Quick Help on each one explains the step:

- `submittedIdentifier`: the second step of an identifier-first sign-in.
- `previousStepAction`: back to the profile step of a two-step registration.
- `resendCodeAction`: send a new one-time code.
- `recoveryAddressActions`: the addresses a recovery can send its code to, as buttons. Read the step
  from `flow.state`, as [Recovering an account](README.md#recovering-an-account) shows.
- `totpSetup` and `totpUnlinkAction`: link or unlink an authenticator app in settings.
- `lookupSecrets`, `lookupSecretRegenerateAction`, `lookupSecretConfirmAction`,
  `lookupSecretRevealAction`, and `lookupSecretDisableAction`: backup codes in settings.

## After a flow succeeds

When a result carries a session, its token is already stored. Check the result before you show the
app:

| Result                  | Property                 | Next step                                                           |
| ----------------------- | ------------------------ | ------------------------------------------------------------------- |
| `OryLoginResult`        | `secondFactorEnrollment` | A settings flow to set up the second factor that is required        |
| `OryLoginResult`        | `verification`           | A verification flow. The user is already signed in.                 |
| `OryRegistrationResult` | `session`                | `nil` when the project does not sign the user in                    |
| `OryRegistrationResult` | `verification`           | A verification flow to show first. It can come with a `session`.    |
| `OryRecoveryResult`     | `settings`               | A settings flow to set a new password                               |
| `OrySettingsResult`     | `verification`           | A verification flow for a changed address                           |
| `OrySettingsResult`     | `changedMethod`          | The section that changed. After recovery, `.password` completes it. |

Open the flow of an `OrySettingsHandle` with `getSettingsFlow(id: handle.flowID)`, and the flow of
an `OryVerificationHandle` with `getVerificationFlow(id: handle.flowID)`.

Recovery and `secondFactorEnrollment` need the `use_continue_with_transitions` feature flag in the
project. The recovery session has one factor: when the account has a second factor,
`getSettingsFlow(id:)` can throw `secondFactorRequired` until the user completes a second-factor
login.

## Sessions

- `currentSession()` returns the `OrySession`, or throws `notAuthenticated` when no token is stored
  and `sessionExpired` when Ory rejects it.
- `logout()` ends the session on the server and removes the token. When the server cannot be reached
  or the token cannot be read, it still removes the token, then throws.
- `authenticationState` is an `AsyncStream<OryAuthenticationState>`: the current state, then every
  change. The first value can be `.signedOut`, so observe it where a session is needed, such as the
  app's signed-in screens, not on sign-in, registration, or recovery screens:

```swift
.task {
    for await state in ory.authenticationState {
        if state == .signedOut { route = .signIn }
    }
}
```

- `.signedIn(OrySignedInState)` means that a token is stored, not that the sign-in is complete. Its
  `pendingStep` is `.secondFactor` or `.secondFactorEnrollment(_:)` while a step is missing, and
  `isDevicePINLocked` tells whether this device's PIN key was locked at the last `enrolledDevices()`
  call. Read `currentAuthenticationState` once after a sign-in to decide the next screen.

## Handle errors

Calls throw `OryClientError`, or `CancellationError` when you cancel the task that awaits them. See
[Handling errors](README.md#handling-errors).

| Error                                         | What to do                                                                           |
| --------------------------------------------- | ------------------------------------------------------------------------------------ |
| `notAuthenticated`, `sessionExpired`          | Show sign-in.                                                                        |
| `secondFactorRequired`                        | Keep the session. Ask for the second factor with a login flow or a device key.       |
| `secondFactorEnrollmentRequired`              | Let the user set up a second factor in a settings flow.                              |
| `reauthenticationRequired`                    | Run a login with `refresh: true`, then retry the change.                             |
| `addressVerificationRequired(handle)`         | Open `getVerificationFlow(id: handle.flowID)`, then let the user sign in again.      |
| `flowExpired(replacementFlowID:)`             | Show `continueExpired…Flow(replacementFlowID:options:)` with `makeValues(keeping:)`. |
| `captchaRequired`                             | The flow cannot be used in the app. Check `flow.requiresCaptcha` before rendering.   |
| `browserLocationChangeRequired(redirectURL:)` | The user pressed a method the client does not complete. Hide those methods.          |
| `rateLimited(retryAfter:)`                    | Wait before you retry, at least `retryAfter` seconds when it is set.                 |
| `pinPolicyViolation(violation)`               | Show the violation and ask for another PIN.                                          |
| `deviceAuthentication(error)`                 | See [Device authentication](#device-authentication).                                 |
| `server(status:id:messages:)`                 | Show the `localizedText` of `messages`. Match `id` against `OryErrorID` constants.   |
| `network`, `unexpectedResponse`, `storage`    | Show `localizedDescription` and let the user retry.                                  |

## Device authentication

A user who is signed in enrolls this device once. Later the device signs the user in without a
password, or provides the second factor. See
[Device authentication](README.md#device-authentication).

| Task                                 | Call                                                                                      |
| ------------------------------------ | ----------------------------------------------------------------------------------------- |
| Check what the device supports       | `isDeviceAuthenticationAvailable`, `availableDeviceAuthenticationMethods`, `biometryType` |
| Enroll                               | `enrollDevice(name:protection:)` with `.none`, `.pin(pin)`, or `.biometrics`              |
| Read this device's key               | `deviceEnrollment()`: `.notEnrolled` or `.enrolled(_:)`                                   |
| Sign in without a password           | `loginWithDevice(pin:)` for a PIN key, `loginWithDevice()` for a biometric key            |
| Provide the second factor            | `authenticateWithDevice(pin:)` for a PIN key, `authenticateWithDevice()` otherwise        |
| List and revoke devices              | `enrolledDevices()`, `removeDevice(_:)`, `removeDevice()`                                 |
| Remove the key from this device only | `forgetDevice()`                                                                          |
| Set a new PIN for a locked key       | `resetDevicePIN(newPin:)`                                                                 |

- `enrollDevice(name:protection:)` also raises the session to AAL2 and returns it. Do not call
  `authenticateWithDevice(pin:)` after it. When it throws
  `.deviceAuthentication(.stepUpAfterEnrollmentFailed(underlying:))`, read `deviceEnrollment()`. When
  it returns `.enrolled(_:)`, retry only `authenticateWithDevice(pin:)` and do not enroll again. When
  it returns `.notEnrolled`, the step-up forgot a key that cannot be used: enroll again.
- Offer sign-in without a password only when a login flow's `firstFactorDeviceMethods` contains the
  method of this device's key: `.pin` for a PIN key, `.biometric` for a biometric key.
- Check a new PIN with `ory.pinPolicy.violation(for:)` while the user types.
- Only Ory can tell that a PIN is wrong: the call throws `.deviceAuthentication(.invalidPIN)`. After
  too many attempts Ory locks the key. Let the user sign in another way, then set a new PIN with
  `resetDevicePIN(newPin:)`.
- `.deviceAuthentication(.cancelled)` means that the user closed the biometric prompt. Let them try
  again.
- After `.deviceAuthentication(.biometricsChanged)` the client has already forgotten the key on
  this device. Sign the user in another way and offer enrollment again.
- Step-up throws `.deviceAuthentication(.keyNotRegistered)` when the signed-in account does not have
  this device's key and `.deviceAuthentication(.reenrollmentRequired)` when Ory no longer accepts it.
  Offer another second factor, then call `enrolledDevices()` and read `deviceEnrollment()` to decide
  whether to offer enrollment. Do not call `forgetDevice()` for these errors: the key may belong to
  another account.
- `enrolledDevices()` forgets this device's key when the account no longer lists it. Read
  `deviceEnrollment()` after `enrolledDevices()`, not before. Signed out, a removed PIN key fails
  like a wrong PIN with `.deviceAuthentication(.invalidPIN)`.
- When `deviceEnrollment(for: session)` returns `.enrolledForAnotherAccount`, ask the user, then
  call `forgetDevice()` so that the new account can enroll.
- Add `NSFaceIDUsageDescription` to the app's `Info.plist` before you offer Face ID.
- The project must enable the `deviceauthn` method. Sign-in without a password also needs its
  `first_factor` option, and `ios_biometric_first_factor` for biometric keys. A physical device
  needs App Attest and a paid Apple Developer team. To bind keys to the app, add
  `<TeamID>.<BundleID>` to `ios_app_ids`, and on the Simulator pass the same entry as
  `RelaxedDeviceKeyAuthenticator(appID:)`. The Simulator needs a development project with relaxed
  attestation. See [Example app](README.md#example-app).

## Testing

```swift
import Ory
import OryTestDoubles
import Testing

let stub = OryClientStub(
    authenticationState: .signedIn(OrySignedInState()),
    currentSessionResult: .failure(.sessionExpired)
)
let model = ProfileModel(ory: stub)
await model.load()
#expect(await stub.currentSessionCallCount == 1)
```

- `OryClientStub` conforms to `OryClientProtocol`. Pass each result to its initializer or set it
  later with `set…Result(_:)`, for example `setSubmitLoginFlowResult(_:)`. Set every result the test
  reaches: most default to throwing `notAuthenticated`. The stub records call counts and the last
  arguments, such as `submittedValues` and `pressedAction`.
- The stub changes `authenticationState` only through `setAuthenticationState(_:)`, not when a call
  such as `logout()` succeeds.
- Build flows and results for tests and previews with their public initializers, for example
  `OryFlow(id: "flow-1", kind: .login, nodes: nodes, actions: actions)`.
- To test with a real `OryClient` without the Keychain, pass `InMemorySessionStorage()` and
  `InMemoryDeviceKeyStore()`, and call `usingInsecurePINSealingForTests()` on the configuration.
  Never use them in the app target.

## Before you finish

- [ ] No Ory field or button is hardcoded; every screen renders a flow.
- [ ] Unsupported methods and `.deviceAuthn` nodes are hidden.
- [ ] `.pending` re-renders the flow with its messages.
- [ ] Each result is checked for a next step before the app shows its content.
- [ ] Every `switch` over a client enum has `@unknown default:` or `default:`, and every `do` block
      has a plain `catch`.
- [ ] Users see `localizedText` and `localizedDescription`, never `text`.
- [ ] View models depend on `OryClientProtocol` or one of its parts, and tests use `OryClientStub`.
- [ ] The developer knows which Ory project settings the app needs.
