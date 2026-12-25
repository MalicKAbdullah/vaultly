<div align="center">

# 🔐 Vaultly: offline password manager for Android with autofill and 2FA

### A password manager you actually own.

Master-password + biometric unlock, one-tap autofill, and 2FA codes — all offline, all yours.

![License](https://img.shields.io/badge/License-MIT-059669?style=flat-square)
![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20iOS-059669?style=flat-square)
![Built with Flutter](https://img.shields.io/badge/Built%20with-Flutter-027DFD?style=flat-square&logo=flutter)
![Privacy](https://img.shields.io/badge/Data-Offline%20%26%20Encrypted-34D399?style=flat-square)
![Trackers](https://img.shields.io/badge/Trackers-0-34D399?style=flat-square)

[![Get it on Offlyne](https://img.shields.io/badge/Get_it_on-Offlyne-7341E6?style=for-the-badge)](https://offlyne-store.vercel.app/vaultly)
[![Download APK](https://img.shields.io/github/v/release/MalicKAbdullah/vaultly?label=Download%20APK&style=for-the-badge&color=7341E6)](https://github.com/MalicKAbdullah/vaultly/releases/latest)

</div>

> ### 🔒 Private by design
> Vaultly works **completely offline**. Your passwords are **encrypted on your device and never leave your own devices** — no account, no cloud, no servers, no tracking. You hold the only key.

Most password managers ask you to trust their servers with your entire digital life. Vaultly doesn't have servers. Everything stays on your phone, encrypted, and you decide if and where your backups go — including your own cloud folder.

## ✨ Features

**Unlock & fill**
- One **master password**, with optional **fingerprint / face** unlock
- **Android Autofill** — sign in to other apps *and to websites in your browser*: tap the chip, touch the fingerprint sensor, done. Pick an account once and the next pages of that sign-in (password, then 2FA code) fill with one tap
- **Save and update logins** — submit a login in another app or browser and Vaultly offers to save it or update the saved password
- **Cards and addresses** — checkout forms fill from your saved cards and identities
- **Share one entry** offline (QR codes, or a file plus a one-time code) and print an **emergency kit** with your recovery key
- **Passkeys** (Android 14+) — websites and apps save passkeys in Vaultly and sign you in with them; saved passwords appear in the same sign-in sheet
- Built-in **two-factor (TOTP) codes** — your 2FA lives next to your password

**Everything organised**
- Logins, cards, notes and identities, with favorites and per-entry **password history**
- Instant search, filters, and sorting
- A strong **password generator** with a live strength meter

**Stay secure over time**
- **Vault Health** dashboard flags weak, reused, and old passwords
- Copied passwords auto-clear from the clipboard after 30 seconds
- Screenshot protection and auto-lock

**Never lose access**
- **Encrypted backup & restore** you can export anywhere
- **Scheduled auto-backup** to any folder — including a Google Drive folder, so you can restore on a new phone

**Move in, stay in step**
- **Import** from Chrome / Google Password Manager, Bitwarden (JSON or CSV), 1Password (.1pux or CSV), any CSV (you match the columns), and **Google Authenticator** transfer QR codes — with a preview that finds duplicates and lets you skip, merge, or keep both
- **Phone-to-phone sync** over your own Wi-Fi: pair once with a QR code, then both devices merge their changes directly — no server, end-to-end encrypted

## 🔓 Autofill: what works where

Vaultly registers as an Android **Autofill Service** (Android 8 / API 26+). A login form
shows a **Vaultly** chip, in the keyboard's suggestion strip on Android 11+ and in the
dropdown elsewhere. With biometric unlock on, tapping it opens a small sheet over the
page with the fingerprint prompt; the vault is decrypted natively, without starting the
app, and the login fills. One saved account that belongs to the site fills straight away;
several show a short list, last used first. With none, the sheet says so and lets you
search. Without biometric unlock the chip continues in the full app, where you unlock with
the master password; the same rules apply.

[What Vaultly shows, and when](docs/autofill-behaviour.md) lists every situation.

- **Pick once per sign-in.** After the first page of a sign-in, the chosen account is kept
  in memory for two minutes, for that site or app only (plus a bundled table of
  equivalent domains such as `google.com` / `youtube.com`). The next page shows
  *Continue as ‹account›* and fills with one tap, no prompt. It ends on screen off, after
  two minutes, when the last step is filled, on the in-app inactivity lock, or from the
  entry's **End** button. The *Sign in* button on an entry starts the same thing from the
  app. Switch it off in Settings.
- **2FA codes.** Fields declared as a one-time code (one, or a row of one-digit boxes) are filled
  with the entry's current code at the tap. An optional setting copies the code after a
  password fill and clears it after 30 seconds (off by default).
- **Save and update.** After you submit a login, the system asks to save it; Vaultly then
  opens, unlocks, and offers *Save*, *Update ‹name›* or nothing if it is already saved.
  The same screen answers Credential Manager's password save on Android 14+. **Vault
  Health** has a *Change password* button that opens the site's change-password page and
  sends the new password to the right entry.
- **Cards and addresses.** A form that declares card or address fields
  gets the same chip; it asks for the fingerprint every time. Dropdown (`<select>`)
  fields are left for you to choose.
- **Which site is it?** A web domain is believed only from a browser whose package and
  signing certificate are on the bundled privileged-browser list; any other app that
  claims a domain is treated as an app.
- **Which entries belong to it?** Those saved for the same registrable domain (by the
  bundled Public Suffix List), for the app itself, or for a website Android verified as
  the app's own, and those you chose there before. Titles and package names that merely
  look alike are never enough.
- Fields are found only by what the page or app declares: autofill hints, HTML
  `autocomplete` and `type`, and the Android input type. Search boxes and contact forms get
  no chip.
- **Chrome** has a switch of its own: until *Autofill using another service* is on in
  Chrome's settings, Chrome never asks Vaultly and suggests addresses typed before.
  Vaultly's Settings screen tells you when that is the case and opens the right screen.

| Source | Autofill support |
| :-- | :-- |
| **Android — native app login forms** | ✅ Supported (Autofill Framework, API 26+) |
| **Android — web login forms in a browser** | ✅ Supported (matched by the page's web domain) |
| **iOS — apps & Safari** | ❌ Not supported (see below) |

> **iOS note (future work).** iOS autofill is *not* implemented. It would require an
> `ASCredentialProviderExtension` (a separate app extension using the
> AuthenticationServices framework) rather than the Android Autofill Service, so it is
> tracked as future work. Everything else in Vaultly runs on iOS.
>
> **Limits.** Saving needs Android 9+. Matching an app to its website needs Android 12+.
> Accessibility-service tricks are not used.

## 🔑 Passkeys (Android 14+)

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
| authenticator data, COSE key, attestation object, clientDataJSON, signatures | ✅ JVM unit tests against the W3C WebAuthn L3 test vectors (§16.2) |
| vault model, backup and CSV handling, request screens | ✅ Dart unit and widget tests |
| the full flow on a phone (e.g. registering and signing in at webauthn.io) | ⚠️ Not yet verified on a device |

**Limits.** Without the Public Suffix List on the device, an RP id that is a
multi-label public suffix (such as `co.uk`) is not rejected. Digital Asset Links
`include` statements are not followed. Saving a *new password* through Credential
Manager is offered on Android 14+. On Android 13 and older, the Autofill Service above keeps
filling passwords; passkeys need Android 14.

## 🔄 Sync: how it works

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

## 🔒 Privacy & Security

- **Offline-first.** The network is used only for the optional update check (GitHub builds only); when an Android *app* (not a website) asks for a passkey, to download that site's public Digital Asset Links file; and, when you sync, for the encrypted link between your own paired devices on your Wi-Fi.
- **Unlocked by you.** Your data key is derived from your master password with **Argon2id** (brute-force-resistant), held only in memory while unlocked and wiped on lock.
- **Encrypted at rest.** The vault is stored as a single file encrypted with **AES-256-GCM**.
- **No automatic copies.** Android's own app backup and device transfer are off for
  Vaultly: the vault leaves the phone only in a backup you make.
- **Your backups, your key.** Backups are encrypted with a separate passphrase — a backup file alone is useless to anyone else.
- **No accounts, no telemetry, no ads.**

## 📸 Screenshots

| Vault | Entry & 2FA | Generator | Vault Health |
| :---: | :---: | :---: | :---: |
| _coming soon_ | _coming soon_ | _coming soon_ | _coming soon_ |

## 🚀 Getting Started

**Prerequisites:** [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel) and Android Studio / Xcode.

```sh
# 1. Clone
git clone https://github.com/MalicKAbdullah/vaultly.git
cd vaultly

# 2. Install dependencies (also fetches secure-suite-core)
flutter pub get

# 3. Run on a connected device or emulator
flutter run
```

**Build a release APK:**

```sh
flutter build apk --release
```

**Build for an app store (F-Droid, IzzyOnDroid):**

```sh
flutter build apk --release --dart-define=OFFLYNE_STORE=fdroid
```

`OFFLYNE_STORE` marks a store build, where the store delivers updates: the
GitHub update check never runs, and the *Updates* section in Settings and the
update banner on the home screen are left out. Without the flag you get the
GitHub build, which checks GitHub Releases for a newer version (on by default,
switchable in Settings).

Run the checks the way CI does:

```sh
flutter analyze
flutter test
```

## 🧱 Built With

- **Flutter** & **Dart** — one codebase, Android & iOS
- **Riverpod** (state) · **go_router** (navigation) · **local_auth** (biometrics) · native **Autofill Service**
- [**secure-suite-core**](https://github.com/MalicKAbdullah/secure-suite-core) — shared encryption, storage & design system

## 📄 License

[MIT](LICENSE) © 2026 Abdullah Malik — part of the [Secure Suite](https://github.com/MalicKAbdullah/secure-suite-core).
