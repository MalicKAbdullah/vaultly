# How Vaultly works

Vaultly is a Flutter app with native Android services for autofill and passkeys. It is built on [secure-suite-core](https://github.com/MalicKAbdullah/secure-suite-core).

## Storage and keys

The vault is one file encrypted with AES-256-GCM. The key is derived from the master password with Argon2id, held in memory only while the vault is unlocked, and wiped on lock. Backups (`.vkbackup`) are encrypted with a separate passphrase. With biometric unlock on, the vault key is also stored on the phone, encrypted by an Android Keystore key that works only inside a Class 3 biometric prompt and is invalidated when fingerprints change. Android app backup and device transfer are off for the app. The plain CSV export is not encrypted and leaves passkeys out.

## The format number

The vault file, a backup, a shared entry and a sync message each carry a format number: the oldest format that holds everything in them. Format 2 is the base; format 3 means an entry has a second address (`moreUrls`; `url` stays the first). A Vaultly that reads only format 2 opens every format 2 document, and refuses a format 3 backup, shared entry or sync instead of dropping addresses.

In sync each side sends the format its entries need and the newest it reads. When either cannot read what the other holds, both stop before the merge is acknowledged and each says which phone to update.

The CSV export keeps the first address in `url` and, when an entry has more, puts the others in a `more_urls` column, one per line.

## Autofill

Vaultly is an Android autofill service (Android 8 and newer).

- A sign-in form shows a Vaultly suggestion that names no account. With biometric unlock on, a fingerprint prompt opens over the page. Without it, Vaultly opens and asks for the master password.
- One account saved for the site or app fills at once. Several are listed. None gives a search, and an account from elsewhere fills only after you confirm it.
- Accounts belong to a site by host or registrable domain (bundled Public Suffix List), to an app by its `androidapp://` address or the websites Android has verified for it, or because you chose them there before. Titles and look-alike names never count.
- A new-password field is offered a generated password, using the generator's saved settings.
- "Never offer here" keeps a site or app free of Vaultly. The list is stored unencrypted on the phone, so it can be shown and applied while the vault is locked.
- Fields are found only by what the app or page declares: autofill hints, HTML `autocomplete` and `type`, and the Android input type.
- After you submit a login, Android can ask Vaultly to save it or update the saved password.
- Card and address forms can be filled from saved cards and identities.
- A web domain is trusted only when it comes from a browser on the bundled list of privileged browsers. Any other app that claims a domain is treated as an app.
- Chrome fills and saves through Vaultly only when Chrome is set to use another autofill service.

[What Vaultly shows, and when](autofill-behaviour.md) lists every situation.

## Passkeys (Android 14 and newer)

Vaultly is an Android **Credential Manager provider**. Turn it on in *Settings →
Passwords, passkeys & accounts* (or from Vaultly's Settings → Passkeys).

- **Create.** When a site or app offers to create a passkey, choose *Vaultly*,
  unlock, and confirm. Vaultly generates an **ES256 (P-256)** key pair and answers
  with a `"none"` attestation. The private key is stored only inside the encrypted
  vault.
- **Sign in.** The sign-in sheet shows *Unlock Vaultly*; unlocking lists the
  passkeys (and saved passwords) for that site or app. Picking one asks you to unlock
  again, then Vaultly signs the challenge.
- **Who may ask.** A website's origin is accepted only from browsers on Google's
  privileged-browser list (bundled), and the RP id must be that origin's domain or a
  parent of it. An app must be listed in the site's Digital Asset Links file
  (`https://<site>/.well-known/assetlinks.json`, relation
  `delegate_permission/common.get_login_creds`), which Vaultly downloads for the
  check.
- **Flags.** Every passkey reports user verification (your vault unlock) and is
  *backup eligible / backed up*, because it travels in encrypted backups. The
  signature counter stays at 0.
- **Backups.** Passkeys are included in encrypted `.vkbackup` files and are left
  out of the plain CSV export.

| What | How it is verified |
| :-- | :-- |
| authenticator data, COSE key, attestation object, clientDataJSON, signatures | JVM unit tests against the W3C WebAuthn L3 test vectors (§16.2) |
| vault model, backup and CSV handling, request screens | Dart unit and widget tests |
| the full flow on a phone (e.g. registering and signing in at webauthn.io) | Not yet verified on a device |

**Limits.** Without the Public Suffix List on the device, an RP id that is a
multi-label public suffix (such as `co.uk`) is not rejected. Digital Asset Links
`include` statements are not followed. Saving a *new password* through Credential
Manager is offered on Android 14+. On Android 13 and older, the Autofill Service above keeps
filling passwords; passkeys need Android 14.

## Sync

1. **Pair once.** One device shows a QR code holding a one-time secret and its
   X25519 public key; the other scans it. Both derive a shared key with
   X25519 + HKDF-SHA256, prove it to each other, and show the same 6-digit code
   for you to compare before anything is saved.
2. **Sync.** Open *Settings → Sync devices* on both devices, unlocked, on the
   same Wi-Fi. They find each other over mDNS (`_vaultly._tcp`), connect over
   TCP, and run a handshake with fresh ephemeral keys bound to the paired key.
   Every frame is ChaCha20-Poly1305 encrypted with a counter nonce, so altered,
   replayed or reordered data is rejected. Only ciphertext crosses the network.
3. **Merge.** Each item keeps its newest version (by last edit); deletions
   travel as tombstones. When both devices changed the same item, the newest
   wins and the other version's password is kept in password history.

**Verified by tests:** the merge rules, the handshake and encryption
(round-trip, wrong key, tampering, replay), pairing key agreement and SAS, and
a real loopback TCP session. **Needs two real devices to verify:** mDNS
discovery on actual Wi-Fi (including networks with client isolation or
multicast filtering), camera scanning of the pairing code, the iOS
local-network permission prompt, and timing when both devices discover each
other at once.

**Limits:** both devices must be open on the Sync screen at the same time;
item times are stored in local time, so devices should share a time zone;
imported export files and decrypted data live only in memory, but Dart cannot
guarantee every copy of a string is wiped.

## Built with

Flutter, Riverpod, go_router, local_auth and the Android Autofill and Credential Manager APIs.

## Checks

```sh
flutter analyze
flutter test
cd android && ./gradlew :app:testDebugUnitTest
```
