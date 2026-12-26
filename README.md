<div align="center">

<img src="assets/icon/icon.png" alt="Vaultly icon" width="96">

# Vaultly

One safe place for your passwords, passkeys, cards and two-factor codes, ready to fill in when you sign in.

[![Latest release](https://img.shields.io/github/v/release/MalicKAbdullah/vaultly)](https://github.com/MalicKAbdullah/vaultly/releases/latest)
[![MIT licence](https://img.shields.io/github/license/MalicKAbdullah/vaultly)](LICENSE)
[Vaultly on the Offlyne store](https://offlyne-store.vercel.app/vaultly)

</div>

<table>
  <tr>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/1-dark.webp"><img src="docs/screenshots/1-light.webp" alt="The Vaultly list of saved logins, cards and notes." width="100%"></picture></td>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/2-dark.webp"><img src="docs/screenshots/2-light.webp" alt="One saved login showing its username, hidden password and current 2FA code." width="100%"></picture></td>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/3-dark.webp"><img src="docs/screenshots/3-light.webp" alt="Vaultly offering two saved logins on a sign-in page in Chrome." width="100%"></picture></td>
  </tr>
  <tr>
    <td align="center">Vault list</td>
    <td align="center">Login with 2FA code</td>
    <td align="center">Autofill on a sign-in page</td>
  </tr>
</table>

Vaultly is a free, open-source password manager for Android. Your passwords stay on your phone, it fills them in when you sign in, and you choose where backups go. It needs no account. There is no automatic cloud sync.

## Features

- **Autofill**: fill logins, cards and addresses in apps and browsers. A sign-in is offered only the accounts saved for that site or app, and one pick can cover the password and code pages that follow. Sign-up forms are offered a strong password, and any site or app can be set to never offer.
- **One login, several places**: keep every website and app that shares an account on one entry.
- **Unlock**: one master password, with your fingerprint if you want it. Vaultly locks itself after 1, 2, 5 or 10 minutes.
- **2FA codes**: time-based codes stored next to the password and filled into code fields.
- **Passkeys**: save and use them on Android 14 and newer.
- **Import**: from Chrome, Bitwarden, 1Password, CSV and Google Authenticator.
- **Backups**: encrypted, on demand or on a schedule, to a folder you pick.
- **Sharing and sync**: send one entry to another phone with Vaultly, or merge two phones over your own Wi-Fi.
- **Vault Health**: find weak, reused and year-old passwords, and generate new ones.
- **Recovery key**: set a new master password if you forget the old one, and print the key in an emergency kit.
- **Screen and clipboard protection**: screenshots are blocked and copied passwords clear after 30 seconds.

<table>
  <tr>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/4-dark.webp"><img src="docs/screenshots/4-light.webp" alt="The Vault Health screen listing weak, reused and old passwords." width="100%"></picture></td>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/5-dark.webp"><img src="docs/screenshots/5-light.webp" alt="The password generator with length and character options." width="100%"></picture></td>
    <td width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/6-dark.webp"><img src="docs/screenshots/6-light.webp" alt="Saved payment cards and identities in the vault." width="100%"></picture></td>
  </tr>
  <tr>
    <td align="center">Vault health</td>
    <td align="center">Password generator</td>
    <td align="center">Cards and identities</td>
  </tr>
</table>

## Install

1. On your phone, open the [latest release](https://github.com/MalicKAbdullah/vaultly/releases/latest).
2. Under Assets, download the file ending in `arm64-v8a.apk`. It fits most phones made since 2017. If Android says the app is not compatible, download the one ending in `universal.apk`.
3. Open the downloaded file. Android says your browser is not allowed to install unknown apps. Tap Settings, allow it, go back and tap Install.
4. Google Play Protect may warn about an app it has not seen or ask to scan it. The source for this app is in this repository if you want to check it first.
5. Open Vaultly and create a master password of at least 8 characters. Then create a recovery key and keep it somewhere safe.
6. To fill passwords, open Vaultly's Settings and turn on Vaultly as your autofill service. For Chrome, also open Chrome's Settings, then Autofill services, choose "Autofill using another service" and restart Chrome.
7. Vaultly tells you when a new version is out. Tap the card to download it, then confirm the install. You can switch the check off in Settings.

## Privacy and permissions

Logins, cards, notes, identities, 2FA secrets and passkeys are in one file on the phone, encrypted with AES-256-GCM. The key is derived from your master password with Argon2id and is wiped from memory when the vault locks. If you turn on fingerprint unlock, a copy of the key stays on the phone, encrypted by a key in Android Keystore that only your fingerprint (or a face unlock Android rates as strong) can use. Backups use their own passphrase. A CSV export is not encrypted. Android's own app backup and phone-to-phone transfer are turned off for Vaultly, so the vault leaves the phone only when you back it up, export it, share an entry or sync.

Network requests:

- The build from GitHub Releases asks `api.github.com` for the latest version when the app opens. You can switch this off. The `store` file has no update check.
- It downloads an update only when you tap to update.
- When an app (not a website) asks for a passkey, Vaultly downloads `https://<site>/.well-known/assetlinks.json` to check that the app belongs to the site. No vault data is sent.
- Links you tap, such as a saved website or a change-password page, open in your browser.
- During sync, two paired phones talk to each other over your Wi-Fi. The traffic is encrypted and no server is involved.

If you back up into a cloud app's folder, that app uploads the encrypted file.

There are no accounts, ads, analytics or crash reporting.

| Permission | Why | Optional |
| --- | --- | --- |
| Internet | Updates, passkey checks and sync | Used only for those |
| Install packages | Hand a downloaded update to Android's installer | Used only when you update |
| Autofill service | Fill and save logins | Yes |
| Credential provider | Passkeys | Yes |
| Biometrics, fingerprint | Unlock the app and fill | Yes |
| Camera | Scan QR codes | Yes |
| Notifications | Backup alerts and a monthly health summary | Yes |
| Wi-Fi multicast | Find your other phone during sync | Used only for sync |
| Vibrate | Used by notifications | No |

## Limits

- No cloud sync, browser extension or desktop app.
- A field is recognised only by what the app or page declares it to be, so some forms get no suggestion.
- A login saved for another site is not offered. You can search for it and choose to use it there.
- Saving logins needs Android 9, and matching an app to its website needs Android 12.
- Android only. The repository has an iOS project, but no iOS app is released and iOS autofill is not written.
- Passkeys are covered by tests but have not been checked end to end on a phone.
- Sync needs both phones open on the Sync screen on the same network.
- No independent security audit has been published.
- Without the master password or a recovery key, the vault cannot be opened.

## Questions

### Is Vaultly free?

Yes. It is free, open source under the MIT licence, and has no ads or paid tier.

### Does Vaultly work offline?

Yes. Saving, searching and filling passwords need no connection. The GitHub build checks GitHub for updates, and you can switch that off.

### What if I forget my master password?

Create a recovery key while you still know the password. The key lets you set a new one. Without either, the vault cannot be opened.

### Can I import my passwords?

Yes, from Chrome or Google Password Manager, Bitwarden, 1Password, any CSV file and Google Authenticator transfer codes.

### How do I move to a new phone?

Restore an encrypted backup, or pair both phones and sync over the same Wi-Fi.

### Should I use KeePassDX or Bitwarden instead?

Pick KeePassDX if you want the KeePass file format that desktop programs also open. Pick Bitwarden if you want an account that syncs across computers and phones. Vaultly is for people who want the vault on the phone, with no account.

### Has Vaultly been audited?

No independent security audit has been published. The source is open for anyone to read.

## Build from source

You need Flutter 3.41.3 and the Android SDK.

```sh
git clone https://github.com/MalicKAbdullah/vaultly.git
cd vaultly
flutter pub get
flutter test
flutter build apk --release
```

Without `android/key.properties` the release build is signed with your debug key, so it cannot update an installed copy from GitHub. Add `--dart-define=OFFLYNE_STORE=fdroid` for a build with no update check.

[How it works](docs/how-it-works.md) describes the design.

## More from Offlyne

- [OpenLock](https://offlyne-store.vercel.app/openlock): Keeps your private apps private. Lock any app with a PIN or fingerprint, keep its notifications private and choose when it locks.
- [Tessera](https://offlyne-store.vercel.app/tessera): Beautiful widgets for your home screen, from clocks and weather to battery and calendar, styled the way you like.
- [Aithra](https://offlyne-store.vercel.app/aithra): A private AI assistant that lives on your phone. Talk to it, ask about your photos and documents, and let it help with everyday tasks.
- [Budgetly](https://offlyne-store.vercel.app/budgetly): A complete picture of your money: spending, budgets, accounts and what you share with friends, all in one place.
- [Reflect](https://offlyne-store.vercel.app/reflect): A private journal for your thoughts, photos and moods over time.
- [Ledgerly](https://offlyne-store.vercel.app/ledgerly): Helps freelancers send invoices, follow payments and see what they earn.
- [DoseWise](https://offlyne-store.vercel.app/dosewise): Medication reminders for you and the people you care for.

## Licence

[MIT](LICENSE), copyright 2026 Abdullah Malik.
