# Harbor native account flow

The chat Settings panel invokes the app-owned `dev.lakeport.harbor.account`
plugin. Credential entry stays inside native secure fields. Lean receives only
stored/absent/cancelled/error state; secrets never enter effect payloads, action
logs or rendered text. Keys are scoped to a canonical HTTPS endpoint origin.
The current demo server has no credential authentication contract: saving a
credential does **not** authenticate a chat connection.

Apple uses Security.framework generic-password Keychain items with
WhenUnlockedThisDeviceOnly accessibility and synchronization disabled. Android
uses a per-app AndroidKeyStore AES-256 key, GCM with random IV and endpoint AAD,
and sealed records in private SharedPreferences. The current application
manifest disables Android backup. No plaintext/localStorage fallback exists.
Missing device keys, corrupted records and platform access failures reject.
Delete is idempotent. Native memory erasure is best effort, not a guarantee over
Swift/Java immutable string copies made by OS text controls.

Settings Check/Store/Delete exercise persistence and removal. Store opens a
native password dialog; cancellation leaves the prior credential unchanged.
Android prompts require an Activity observed through resumed lifecycle callbacks;
application Context is never treated as an Activity. Apple requires an active
scene/window. Owner-disposal cancellation and background dismissal remain open
until the coordinated owner context hooks land.

StoreKit methods implement configured product lookup, purchase verification,
non-consumable/subscription reconciliation, pending/cancelled results and explicit
restore via AppStore.sync. Consumables are rejected before starting a purchase;
they require a fulfillment ledger. Purchases are restricted to simulator/local
StoreKit or an existing sandbox receipt, not production charging. No product IDs
are configured, no purchase button is enabled, and no purchase/restore success
has been observed. `LakeportIAPProductIDs` is an app Info.plist array, not a
package-chosen business model. Android Google Play Billing is unavailable until
an app/service/product integration is supplied. The app does not grant paid
features from an unverified client callback.

`tests/HarborSecureInstrumentation.java` runs production secure-store code under
the installed Harbor Chat UID. The shell runner builds/signs its instrumentation
APK with the existing Lakeport debug key, installs the chat and test APKs, then
runs separate write and restart processes without logging values. This tests the
actual emulator AndroidKeyStore, not a JVM crypto substitute. It does not by
itself establish that Settings invokes the plugin correctly.

`tests/SecureStoreProbe.swift` uses the real Keychain in two processes. Its SSH
macOS run failed with errSecInteractionNotAllowed; retain that failure, and use
real app/device tests for acceptance. Typechecking is not runtime evidence.

Proofs in `Domain/AccountState.lean` cover the status reducer actually used by
App.lp: stale responses preserve state, matching responses clear the pending ID,
cancellation reports no success, and a productive saved response is displayed.
They do not prove platform storage, OS prompt lifecycle or store-service behavior.

When sandbox product configuration is supplied, the native-inputs iOS Info.plist
merge accepts the explicit app `LakeportIAPProductIDs` string array. No IDs are
provided by default. Current purchase UI and provider credentials remain gated;
setting a product identifier does not establish App Store sandbox availability.
