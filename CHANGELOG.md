# Changelog

All notable changes to `OryClient` are documented in this file. Versions are
`MAJOR.MINOR.PATCH`. A patch contains only fixes. A minor release may contain breaking changes.

The release workflow publishes the section whose heading matches the released version as the
GitHub release notes, so every release needs a `## <version>` section here before it runs.

## Unreleased

## 0.4.0

This release supports recovery in which the user picks the address to send the code to, which new
Ory Network projects use. Read the breaking changes before you update: a self-hosted server with
another origin than `projectURL` stops working, and so does an `http` project URL that is not local.
The compiler does not warn you about either. The security fixes send passwords and codes only to the
origin of `projectURL`, and leave private values out when an app prints a model.

It also fixes a bug that all earlier versions have. An app that iOS started in the background after
a restart, before the first unlock, could lose the session token and the device key, so the user had
to sign in and enroll the device again.

### Breaking changes

- With a self-hosted server whose `serve.public.base_url` has another origin (scheme, host and port)
  than `projectURL`, sign-in, registration, recovery and verification now fail; give both the same
  origin. The client sends request bodies only to the origin of `projectURL`. A submit whose flow
  names another origin throws `OryClientError.unexpectedResponse` and is not sent. A redirect that
  would repeat the body on another origin is not followed and throws `OryClientError.server` with the
  status of the redirect, such as 307. Ory Network projects need no change.
- `projectURL` must use `https`. `http` works only for `localhost`, `127.0.0.1` and `[::1]`; with any
  other URL every request throws `OryClientError.unexpectedResponse` and is not sent. If your app
  reaches a development server by its address in the network, give that server `https`.
- A PIN is the same PIN on every keyboard. The client reads the decimal digits of every script as
  `0` to `9`, so `٢٥٨٠` is `2580`, also for your PIN policy. A PIN that was set with the digits of
  another script stops working, as if the user forgot it: let the user sign in another way and set a
  new one with `resetDevicePIN(newPin:)`. By default that call needs another second factor, or a key
  that too many wrong PINs locked. Otherwise it throws `OryClientError.secondFactorRequired`.
- The package needs Xcode 26 (Swift 6.2) or later. `swift-certificates` is updated to 1.23.1 and
  `swift-sodium` to 0.12.0; an app that also uses one of them must use the same version.
- `enrollDevice(name:protection:)` also raises the session to AAL2 with the new key and returns
  the `OryAuthenticatedSession`; the upgraded token replaces the stored one. Drop the
  `authenticateWithDevice(pin:)` call apps made right after enrolling. With `.biometrics` the
  user confirms biometrics once, during enrollment, instead of twice. A session that already has
  AAL2 is returned as it is. `OryClientStub.setEnrollDeviceResult(_:)` now takes a
  `Result<OryAuthenticatedSession, OryClientError>`, and the stub's default result is
  `.failure(.notAuthenticated)`.
- The eleven `OryClientError.deviceAuthentication…` cases are grouped under
  `OryClientError.deviceAuthentication(OryDeviceAuthenticationError)`. Replace
  `catch OryClientError.deviceAuthenticationCancelled` with
  `catch OryClientError.deviceAuthentication(.cancelled)`, and likewise for `.unavailable`,
  `.operationInProgress`, `.notEnabled`, `.notEnrolled`, `.enrolledForAnotherAccount`,
  `.failed(underlying:)`, `.biometricsUnavailable`, `.biometricsChanged`, `.invalidPIN` and
  `.pinRequired`.
- Cancelling the task that awaits a client call throws `CancellationError` instead of
  `OryClientError.network` with `URLError.cancelled`.
- `OryUIMessage.id` is an `OryUIMessage.ID` instead of an `Int`. Comparing with an integer
  literal (`message.id == 4_000_006`) still compiles; read the number with `id.rawValue`.
- `OrySessionManagement` requires `authenticationState` and `currentAuthenticationState`.
  Hand-written conformances of `OryClientProtocol` must implement them; `OryClientStub` does.
- `OrySettingsResult.init` takes `changedMethod:` after `identity:`. Only tests and previews that
  create a result need to add it.

### Added

- Recovery in which the user chooses the recovery address, which new Ory Network projects use:
  `OryFlow.recoveryAddressActions` lists the masked addresses to send the code to, as buttons to
  press. `resendCodeAction` also finds the "Resend code" button of these flows, and
  `previousStepAction` their "Back" button. `OryFieldName.recoveryAddress`,
  `recoverySelectAddress` and `recoveryConfirmAddress` name their fields, and
  `OryUIMessage.ID.recoveryCodeSentToMaskedAddress` (1060004) the message that a code was sent.
  Covered by E2E tests. Recovery without the choice works as before.
- `authenticationState: AsyncStream<OryAuthenticationState>` reports whether a session token is
  stored: the current state first, then every change. Sign-in, registration, recovery and device
  sign-in send `.signedIn`; `logout()` and a session the server rejects send `.signedOut`.
  `currentAuthenticationState` reads the latest value once. `OryClientStub(authenticationState:)`
  and `setAuthenticationState(_:)` drive both in tests.
- `.signedIn(OrySignedInState)` tells what the client learned is still missing:
  `pendingStep` (`.secondFactor`, or `.secondFactorEnrollment` with the settings flow the server
  named) and `isDevicePINLocked`. The client learns them from responses it already receives: a
  sign-in session without an identity, the second-factor errors of `currentSession()`, settings
  flows and `enrolledDevices()`, and the device list. It sends one session check of its own only
  when a sign-in falls short of the assurance level without naming the missing step. The token is
  stored first with `.secondFactor`, and the check's answer applies only while that token is still
  stored; if the check fails, the step stays `.secondFactor`.
- Backup codes (lookup secrets). `OryFlow.lookupSecrets` lists the codes a settings flow shows,
  as `OryLookupSecret` values with the code, or with `usedAt` once it was used.
  `lookupSecretRegenerateAction`, `lookupSecretConfirmAction`, `lookupSecretRevealAction` and
  `lookupSecretDisableAction` are the settings buttons that create, save, show and turn off the
  codes. `OryFieldName.lookupSecret` is the field for signing in with a code in a second-factor
  login flow. Printing a code leaves its value out.
- `OryInputField.maxLength` and `OryInputField.inputMode` tell how long a one-time code is and whether
  it has only digits (`.numeric`) or also letters (`.text`). Show a keyboard with letters for `.text`:
  such a code cannot be typed on a number pad.
- Localization into the 83 languages Ory Elements ships. `OryUIMessage.localizedText` returns a
  message from Ory in the app's language, with its context filled in (dates, lists and field
  names), and falls back to the English `text` for a message the client does not know.
  `localizedDescription` of `OryClientError` and the default biometric prompt messages are
  translated too. The client uses the language the app runs in, never a device language the app
  does not support, unless the app sets `CFBundleAllowMixedLocalizations`.
- `continueExpiredLoginFlow(replacementFlowID:options:)`, and the same call for registration,
  verification, recovery and settings, returns the flow to show after
  `OryClientError.flowExpired(replacementFlowID:)`: the replacement the server prepared, or a new
  flow with your options when there is none you can use. A login replacement that lost
  `OryLoginFlowOptions.refresh` is not used. It works on `OryClientStub` and on your own fakes
  without changes.
- `OrySettingsResult.changedMethod` tells which section of the account settings a submit changed, for
  example `.password` or `.profile`. After account recovery, `.password` means the user set a new
  password, so recovery is complete.
- `OryFlow.requiresCaptcha` reports a flow the project protects with a captcha, and a login,
  registration, recovery or verification submit that Ory rejects for a missing captcha throws
  `OryClientError.captchaRequired` instead of returning the same flow as `.pending` again.
  OryClient cannot show a captcha, so these projects cannot be used natively.
- `OryClientConfiguration(pinnedPublicKeys:)` accepts only servers with one of the given public keys
  in their certificate chain. Any other server gets no request, and the call throws
  `OryClientError.network` with the new `OryCertificatePinningError`. Nothing is pinned by default.
  With pins the project URL must use `https`, also on `localhost`.
  Read "Certificate pinning" in the README first: a wrong pin locks everybody out.
- `OryClientConfiguration(requestTimeout:)` sets how many seconds a request may go without new data
  from the server. The default stays 60. Keep it above 30, because a submit can wait that long for
  your project's web hooks.
- `OryClientError.deviceAuthentication(.keyNotRegistered)` and
  `.deviceAuthentication(.reenrollmentRequired)`: step-up names why Ory rejected this device's key.
  `.keyNotRegistered` means the signed-in account does not have it, for example because it was
  removed on another device; `.reenrollmentRequired` means Ory no longer accepts it (enrolled before
  user verification, or relaxed attestation that expired or was turned off). Before, both were
  `OryClientError.server`. The client forgets a key that can never sign again, so
  `deviceEnrollment()` reports `.notEnrolled`. After `.keyNotRegistered` the key stays when Ory does
  not show the account's device list before the second factor, because it may belong to another
  account.
- `OryClientError.deviceAuthentication(.firstFactorNotAllowed)`: `loginWithDevice(pin:)` creates its
  login flow first and throws it, before it unlocks the PIN or shows the biometric prompt, when the
  flow's list of device keys that may sign in without a password leaves out this key's kind, for
  example a biometric key while the project does not allow biometric keys as a first factor.
  Before, the user confirmed Face ID or entered the PIN and Ory rejected the sign-in as an invalid
  signature or, on the PIN path, as `.invalidPIN`. Nothing is sent and the key stays enrolled for
  step-up. A server that sends no list keeps the earlier behavior.
- `OryClientError.deviceAuthentication(.stepUpAfterEnrollmentFailed(underlying:))`: the device was
  enrolled, but the step-up with the new key failed. While `deviceEnrollment()` returns
  `.enrolled(_:)`, retry only the step-up with `authenticateWithDevice(pin:)`.
- `enrolledDevices()` forgets this device's key when the signed-in account no longer lists it, so
  `deviceEnrollment()` reports `.notEnrolled` instead of a key that fails on every use. A failed
  listing, another account's list and a key enrolled while the list loads are left alone.
- `OryUIMessage.ID` constants for the message ids apps check most: `invalidCredentials`,
  `captchaFailed`, the invalid-code messages of login, recovery and verification, and the
  code-sent messages.
- Every request to the project carries an `Ory-Client-Installation-Id` header with a random
  UUID of the app install, so Ory can tell requests from a new install apart. Reinstalling the
  app or moving to another device gives a new ID. Read it with `OryInstallationID.current()`;
  turn it off with `OryClientConfiguration(sendsInstallationID: false)`. Declare it as a
  "Device ID" in your app's privacy details.
- The package ships a privacy manifest (`PrivacyInfo.xcprivacy`) that declares the email
  address, the user ID, the installation ID and the package's use of `UserDefaults`. Declare
  the other traits of your identity schema in your app's privacy details yourself.

### Fixed

- An app that iOS starts in the background after a restart, before the first unlock, keeps the
  session token and the device key. This happens for example to an app with a Live Activity. Versions
  0.1.0 to 0.3.0 could take such a start for a new install and delete both, so the user was signed
  out and the device no longer enrolled. The client now also marks an install with a file that it can
  see before the first unlock, and deletes what an earlier install left only when it can read it.
- Session token reads and writes run one at a time across every client in the process, not
  only within one client. Two clients that share a stored token can no longer clear or overwrite
  a token the other stored in between.
- `logout()` clears the stored token also when reading it fails. It still throws
  `OryClientError.storage`, because the session was not revoked and may still be valid on the server.
  Before, the token stayed on the device.
- `logout()` throws `OryClientError.unexpectedResponse` when the server answers with another success
  status than 204, for example after a redirect. Before, it reported a logout although the session
  was not revoked.
- `logout()` treats a 403 as "already signed out" only when it is Ory's answer for an unknown
  token. A 403 from a proxy in front of Ory is thrown as `OryClientError.server` after the local
  token is cleared, because the session may still be valid on the server.
- PIN sign-in and step-up forget this device's key when its PIN material can no longer be
  opened (its Secure Enclave sealing key is gone or the unwrap fails). They still throw
  `.deviceAuthentication(.notEnrolled)`, and `deviceEnrollment()` now reports `.notEnrolled` instead
  of a PIN key that can never sign in, so an app offers enrollment again. An unwrap that can
  succeed later, such as on a locked device, throws `.deviceAuthentication(.failed)` and keeps the
  key. A wrong PIN is still only judged by the server.
- Biometric sign-in and step-up forget this device's key and its biometric binding when the faces
  or fingerprints on the device changed. They still throw
  `.deviceAuthentication(.biometricsChanged)`, and `deviceEnrollment()` now reports `.notEnrolled`
  instead of a key that can never sign in again, so apps no longer call `forgetDevice()` first.
  The credential stays in `enrolledDevices()` until it is removed.
- A device key whose App Attest key is gone, as after restoring a backup on another device, throws
  `.deviceAuthentication(.notEnrolled)` when it signs instead of `.deviceAuthentication(.failed)`
  on every attempt. The client forgets the key, so `deviceEnrollment()` reports `.notEnrolled` and
  the app offers enrollment again. An App Attest service that is temporarily unavailable throws
  `OryClientError.network`, so the app can offer a retry. A custom `OryDeviceKeyAuthenticator`
  throws `.deviceAuthentication(.notEnrolled)` from `generateAssertion` only for a key that can
  never sign again; `RelaxedDeviceKeyAuthenticator` does so for a key it no longer stores.
- `loginWithDevice(pin:)` and `authenticateWithDevice(pin:)` treat an empty PIN like `nil`: when they
  need the PIN, they throw `OryClientError.deviceAuthentication(.pinRequired)` and submit no sign-in.
  Before, Ory counted it as a wrong PIN. `OryPINPolicy.violation(for:)` finds an empty PIN too short,
  also when your own policy accepts it.
- Decoding an `OryStoredDeviceKey` in a format the client does not know throws instead of returning
  a key it would misread, and a PIN sealed with a recipe it does not know reads as
  `.deviceAuthentication(.notEnrolled)`. This can happen after an app downgrade. In a custom
  `OryDeviceKeyStore`, return `nil` from `enrolledKey()` when decoding fails, so the user can
  enroll again.
- Pressing `OryFlow.resendCodeAction` sends the `code` field empty, whatever the values hold.
  When a link in a verification email was opened, the server prefills the code, and a flow
  loaded again with that code sent the old code with the resend, so no new code went out. Pass
  the form's values; there is no need to press the button with `makeValues()` any more.
- When a second-factor or re-authentication code step lists several addresses, "Resend code"
  sends the code to the address the user chose. Kratos sends one hidden `identifier` input per
  address with the chosen one first; the client submitted the last one and now submits the first,
  as a browser does.
- `OryFlow.previousStepAction` also returns the back button of the one-time-code step of a two-step
  registration, which goes back to the methods.
- `submitSettingsFlow` reports `.success` only for the submit that saved a change. A settings flow
  keeps Ory's `success` state after its first saved change, so showing or creating backup codes
  in a flow fetched again with `getSettingsFlow(id:)` returned `.success` and lost the codes; it
  now returns `.pending` with them.
- A submit that Ory answers with a generic error instead of the flow, such as
  `session_already_available` when a second-factor flow is submitted after the session already
  reached that level, throws `OryClientError.server` with the error id. Before, it threw
  `unexpectedResponse`. This applies to login, registration, settings, verification and recovery.
- Sending a code, a new code or "Back" again in a recovery flow that was already completed returns
  `.pending` with Ory's message instead of a recovery without a session.
- A recovery address is sent without the spaces around it, as email addresses are.

### Security

- Passwords, codes and every other request body go only to the origin (scheme, host and port) of
  `projectURL`, as requests with a session token already did. See "Breaking changes" for self-hosted
  servers.
- `projectURL` must use `https`, except for `localhost`. See "Breaking changes".
- `OryTOTPSetup` leaves its `secret` out of `description`, `debugDescription` and `dump`, so
  printing a setup does not write the authenticator key to logs.
- `OryUIMessage` shows only its `id` and `kind` in `description`, `debugDescription` and `dump`.
  `text` and `context` are left out, because they can contain the authenticator key, a backup code or
  the address the user entered. If you search your logs for the English text of a message, search for
  its id instead, or log `text` yourself. `OryNodeContent.image` leaves out the contents of a `data:`
  URL, because the TOTP QR code encodes the key.
- Printing or `dump`-ing the other models does not write private values to logs either. The
  descriptions leave out the values in `OryFormValues`, `OryInputField.value`,
  `OryFlow.submittedIdentifier` and the hidden values of a flow, such as the CSRF token, the traits
  of an `OryIdentity`, `OryVerificationHandle.address`, the PIN in `OryDeviceProtection.pin(_:)` and
  the sealed bytes of `OryProtectedPINSecret`. This includes the sessions, results and errors that
  contain them. Names, kinds and ids stay, and the properties still return the values.
- The client does not store responses in the HTTP cache of the app. Ory forbids caching them, and now
  they also stay off the disk when a proxy or a server drops that header.
- After a reinstall the client also deletes the PIN sealing key and the biometric binding key of the
  previous install from the Keychain, not only the record that names them.
- Storing a session token or a device key over an item with another Keychain protection class gives
  the item the documented class. Before, an update kept the old one.
- `usingInsecurePINSealingForTests()` from `OryTestDoubles` logs a fault when it is called outside a
  test, also in a release build. Link `OryTestDoubles` to test targets only.

## 0.3.0

This release renames the module, changes how sessions and device keys are stored in the
Keychain, and checks new PINs against a policy. Read "Upgrading from 0.2" before you update.

### Upgrading from 0.2

1. Depend on the `Ory` product and replace `import OryClient` with `import Ory`. In test targets,
   use `OryTestDoubles` and `OrySimulator` instead of `OryClientTestDoubles` and
   `OryClientSimulator`.
2. Expect every user to sign in again after the update, and to enroll the device again. The
   default Keychain stores are now scoped to `projectURL` and do not read the items 0.2 saved.
   If you pass your own Keychain stores, create them with `init(projectURL:accessGroup:)` or pass
   a `service:`.
3. Handle `OryClientError.pinPolicyViolation(_:)` where you call `enrollDevice(name:protection:)`
   with `.pin(_:)` or `resetDevicePIN(newPin:)`. Show the violation to the user, or pass your own
   policy in `OryClientConfiguration(pinPolicy:)`.
4. Handle `OryClientError.addressVerificationRequired(_:)` where you sign users in, and the new
   `OryLoginResult.verification` and `OryLoginResult.secondFactorEnrollment` after a sign-in.
5. Read the session from `OryLoginResult.session` in the result of
   `submitLoginFlow(_:values:pressing:)`.
6. Read `.text` from `OryInputField.label`, `OryNodeContent.text`, and the label of
   `OryNodeContent.link` where you showed them as a `String`.
7. Add `elementsConfiguration()` to hand-written mocks of `OryClientProtocol`.
8. In tests that run without Keychain access, call `usingInsecurePINSealingForTests()` on the
   configuration instead of passing `InsecureEphemeralPINSealingKeyProvider()`.

### Breaking changes

- The module is renamed from `OryClient` to `Ory`, so it no longer shares its name with the
  `OryClient` type. Qualified names such as `Ory.OryClientError` now resolve. Replace
  `import OryClient` with `import Ory` and depend on the `Ory` product. The client type keeps the
  name `OryClient`.
- The `OryClientTestDoubles` and `OryClientSimulator` products and modules are renamed to
  `OryTestDoubles` and `OrySimulator`.
- `OryKeychainSessionStorage` and `OryKeychainDeviceKeyStore` have no default service. Use
  `init(projectURL:accessGroup:)`, or pass your own `service:`. `OryClientConfiguration` takes
  `sessionStorage` and `deviceKeyStore` as optionals; `nil` selects the project-scoped Keychain
  stores. Existing items under the old `com.ory.client` service are not read: after updating,
  users sign in again and enroll the device again. The project-scoped stores delete those items.
- A PIN that breaks the default `OryPINPolicy`, such as `""`, `123`, `0000` or `1234`, can no
  longer be enrolled or set: the call throws `OryClientError.pinPolicyViolation(_:)`. Handle the
  new `OryClientError` case, or pass your own policy in `OryClientConfiguration(pinPolicy:)`.
  `OryDeviceEnrollment` has a new `pinPolicy` requirement with a default implementation.
- `submitLoginFlow(_:values:pressing:)` returns `OryFlowResult<OryLoginResult>` instead of
  `OryFlowResult<OryAuthenticatedSession>`. `OryLoginResult.session` replaces
  `OryAuthenticatedSession.session`.
- `OryInputField.label` is an `OryUIMessage?`, and `OryNodeContent.text` and the label of
  `OryNodeContent.link` are `OryUIMessage`, instead of `String`. They keep the message id and its
  `context`, so an app can show its own translation. Read `.text` where you showed the string.
- `currentSession()` no longer signs the user out on a 401 or 403 it does not recognize. Only a
  401 without an error id or with `session_inactive` is `OryClientError.sessionExpired` and clears
  the stored token. Any other 401 or 403, including one from a proxy in front of Ory, arrives as
  `OryClientError.server(status:id:messages:)` and the token is kept. `logout()` still treats a
  token the server does not know as an already-completed logout.
- `OryClientProtocol` requires `elementsConfiguration()`, through the new
  `OryElementsConfigurationLoading` protocol. Hand-written mocks of `OryClientProtocol` need it.
- `OryPINSealingKeyProvider`, `OrySecureEnclavePINSealingKeyProvider`, and the
  `pinSealingKeyProvider` parameter of `OryClientConfiguration` are no longer public: PIN
  material is always sealed with the Secure Enclave. Tests that ran without Keychain access call
  `usingInsecurePINSealingForTests()` from `OryTestDoubles` on the configuration instead of
  passing `InsecureEphemeralPINSealingKeyProvider()`.
- `OryFieldName.lookupSecret` and `OryFieldName.provider` are removed: OryClient does not complete
  backup codes or social sign-in. The README lists the supported methods, and the docs of the
  `OryNodeGroup` constants for the other methods say to hide their actions.

### Security

- The default session token and device key Keychain items are scoped to `projectURL`: its
  scheme, host, port, and path. Clients configured for different Ory projects in one app keep
  separate sessions and device keys.
- `enrollDevice(name:protection:)` with `.pin(_:)` and `resetDevicePIN(newPin:)` check the PIN
  against `OryClientConfiguration.pinPolicy` before sending anything, and throw
  `OryClientError.pinPolicyViolation(_:)` for a PIN that breaks it. The default,
  `OryPINPolicy.default`, accepts 4 to 32 characters and rejects a PIN that repeats one character
  (`1111`) or is a run of consecutive digits (`1234`, `9876`). Pass your own `OryPINPolicy` to
  replace it. Read the client's policy from `pinPolicy` to check a PIN while the user types.
  Signing in and stepping up with an existing PIN are not checked.

### Added

- `OryFlow.makeValues(keeping:)` fills the values of the next step or of a replacement flow with
  what the user typed into the earlier one. It clears passwords and one-time codes, drops values
  of inputs the new flow no longer has, and keeps the server's prefilled value where the user left
  an input empty.
- `OryNode.inputField` is the node's input, or `nil` for text, images and links, so reading a
  field no longer needs a `case let .input(field)` match.
- `OryClient.elementsConfiguration()` loads the project's Ory Elements configuration as
  `OryElementsConfiguration`: its name and logos, which flows it allows, whether the sign-up link
  and the Ory badge show, and its legal links. It works signed out. `OryClientStub` returns a
  configured value.
- `OryFlow.firstFactorDeviceMethods` lists the device keys that can sign in without a password in
  a login or settings flow: `.pin`, and `.biometric` only when the project allows biometric keys
  as a first factor. Offer `loginWithDevice(pin:)` signed out only for a listed method.
- `OryFlow.activeMethod` and `OryFlow.state` report the method the user is in the middle of and
  the step the flow is at, for example `.code` and `.sentEmail` after Ory emailed a one-time
  code. `OryFlow.submittedIdentifier` is the identifier entered on the first step of an
  identifier-first login, once the flow is past it.
- `OryFlow`, `OryAuthenticatedSession`, the five flow results and `OryFormValues` are `Hashable`,
  and `OryFlowResult` is where its result is. `OryClientError` is `Equatable`; an underlying error
  compares by its `NSError` domain and code. Use them with `onChange(of:)`, navigation paths and
  test assertions.
- `OryErrorID.sessionCredentialRequired` names the 403 Ory returns when a session must sign in
  with a specific credential first, for example to link a sign-in method.
- `OryLoginResult.verification` and `OryLoginResult.secondFactorEnrollment` name the step a
  project asks for after sign-in: an address to verify, or a settings flow to add a required
  second factor. Covered by E2E tests.
- `OryClientError.addressVerificationRequired(_:)` carries the verification flow when the project
  refuses to sign in an unverified address. It used to arrive as `.server(status: 403, …)` without
  the flow. Covered by E2E tests.

### Fixed

- Submitting a recovery flow that can no longer take the submission, for example sending a used
  code again, returns `.pending` with the replacement flow the server created and its message.
  It used to throw an error.
- A sign-in that finishes while `currentSession()` waits for the server is no longer signed out
  when the server rejects the previous token. Only the rejected token is cleared.
- A device step-up that finishes after `logout()` or after another sign-in no longer stores its
  token. `authenticateWithDevice(pin:)` and `removeDevice(_:)` throw
  `OryClientError.notAuthenticated` instead.

## 0.2.0

### Added

- Two-step registration and identifier-first login: `OryFlow.previousStepAction` goes back from the
  credential step to the profile step. Both flow styles are covered by E2E tests.
- TOTP: `OryFlow.totpSetup` gives the QR code as PNG data and the secret for linking an
  authenticator app in a settings flow, and `OryFlow.totpUnlinkAction` unlinks it.
- One-time code sign-in and registration: `OryFlow.resendCodeAction` is the "Resend code" button
  of login, registration, recovery, and verification flows. Code login and code registration are
  covered by E2E tests.
- `OryClientError.browserLocationChangeRequired(redirectURL:)` reports a method that must continue
  in a browser, such as social sign-in, with the page to open. It used to arrive as
  `.server(status: 422, …)` without the URL.
- `getLoginFlow(id:)`, `getRegistrationFlow(id:)`, and `getRecoveryFlow(id:)` fetch an existing
  flow, for example the replacement named by `OryClientError.flowExpired(replacementFlowID:)`.
  A replacement login flow is never a re-authentication; compare `OryFlow.isRefresh` before using
  it. `OryClientStub` configures their results with `getLoginFlowResult`, `getRegistrationFlowResult`,
  and `getRecoveryFlowResult`.
- Method groups: `OryInputField.group` names the method an action submits, and
  `OryFlow.availableMethods`, `nodes(in:)` and `actions(in:)` let a screen offer one method at a
  time. `OryFlow.requestedAAL` and `OryFlow.isRefresh` tell a second-factor or re-authentication
  login flow apart from a regular sign-in.
- Re-authentication and second-factor login: `OryLoginFlowOptions(refresh: true)` and
  `OryLoginFlowOptions(aal: .aal2)` start a login flow for the signed-in user. The client sends
  the stored session token when it creates and submits such a flow.
- `OryClientStub.requestedLoginFlowOptions` records the options of the last
  `createLoginFlow(options:)` call.
- A device key now belongs to the account that enrolled it. `deviceEnrollment(for:)` reports
  `.enrolledForAnotherAccount` when the device is set up for someone else, and enrolling, stepping
  up, or resetting the PIN for another account throws
  `deviceAuthenticationEnrolledForAnotherAccount` instead of replacing the other account's key.
  Call `forgetDevice()` to move device sign-in to the signed-in account.
- `OryNodeGroup`, `OryInputField.Kind`, `OryInputField.Autocomplete`, and `OryUIMessage.Kind`
  keep a value the client does not know under its wire name, for example
  `OryNodeGroup(rawValue: "future_method")`. `OryInputField.Autocomplete.usernameWebAuthn` is
  new; it used to arrive as `.username`.
- A registration response without a top-level `identity`, which Kratos sends for a restricted
  origin, no longer fails to decode. `OryRegistrationResult.identity` falls back to the session's
  identity, and `submitRegistrationFlow` throws `OryClientError.unexpectedResponse` when neither
  is present.

### Security

- Request and response interceptors receive a copy of the JSON body with credential values
  replaced by `"[REDACTED]"`: passwords, one-time codes, PIN proofs, and session tokens. The
  client still sends and decodes the original bodies.

### Breaking changes

- `OryNodeGroup.unknown` and `OryInputField.Kind.unknown` are removed. Compare with
  `init(rawValue:)` instead. `OryUIMessage.Kind.unknown` stays, for a message without a type.
- `OryEnrolledDevice.Platform` is a `RawRepresentable` struct instead of an enum.
  `.unknown("web")` becomes `OryEnrolledDevice.Platform(rawValue: "web")`.
- A request interceptor can change only headers: `OryOutgoingRequest.method`, `url`, and `body`
  are read-only. `OryResponseInterceptor.intercept(_:)` returns `Void`, and `OryReceivedResponse`
  is read-only, so a response interceptor can inspect a response or throw but not change it.

- `OryLoginFlow`, `OryRegistrationFlow`, and `OryRecoveryFlow` have a new `get…Flow(id:)`
  requirement.
- `OryStoredDeviceKey` has a required `identityID` and schema version 2. Device keys enrolled with
  0.1.0 read as not enrolled, so users enroll their device again.
- The create methods of `OryLoginFlow`, `OryRegistrationFlow`, `OryVerificationFlow`,
  `OryRecoveryFlow`, and `OrySettingsFlow` now take an options struct, for example
  `createLoginFlow(options: OryLoginFlowOptions)`. Calls such as `createLoginFlow()` keep
  working. Your own conformances to these protocols must implement the new requirements.

## 0.1.0

First public alpha release.

- Self-service flows: sign-in, registration, email verification, account recovery, and
  settings, exposed as renderable flow data (`OryFlow`, `OryNode`) with submit methods.
- Session handling with Keychain-backed session token storage by default, replaceable through
  `OrySessionStorage`.
- Device authentication with a PIN or Face ID / Touch ID, backed by the Secure Enclave and
  Apple App Attest, including device management.
- Typed errors (`OryClientError`) mapped from Ory's error responses.
- `OryClientTestDoubles`: a stub client and in-memory storage for integrators' tests.
- `OryClientSimulator`: relaxed device attestation for the iOS Simulator.
- `Examples/OryClientExample`: a SwiftUI app showing the full integration.
