# What Vaultly shows, and when

The contract for autofill, Credential Manager and saving. A change that makes a row untrue is a bug or a change of this table.

Terms:

- **Chip**: Vaultly's suggestion. It sits in the strip above the keyboard when the keyboard supports inline suggestions, otherwise in a dropdown under the field. Both show the same chips and do the same thing.
- **Sheet**: the panel that opens when a chip is tapped and the fingerprint is confirmed. Without a fingerprint key the full app opens instead, asks for the master password and follows the same rules.
- **Belongs here**: an entry that matches by the rules in [Which entries belong](#which-entries-belong).

## Rules that hold everywhere

1. A locked chip says "Vaultly" and nothing else: no account, no count.
2. Exactly one entry belongs here: it fills without a question.
3. Several belong here: they are listed, last used first, then the surest match. None is filled alone.
4. None belongs here: the sheet says so and offers a search. It never lists the rest of the vault by itself.
5. An entry that does not belong here fills only after the sheet has named both sides and the user chose "Always use here" or "Use once".
6. Asking again for a step that was just filled shows the list, even for a single entry. A remembered choice can be removed: touch and hold it in the sheet.
7. Only fields of the group the user is in are filled: never another form on the page, never a frame from another site.
8. A field Vaultly holds nothing for gets no chip, except a new-password field, which is offered a generated password.
9. A site or app listed under "Never offer here" gets no chip and no offer to save.

## Situations

"Chip" is what the strip or the dropdown shows. Credential Manager is the system's own sign-in sheet, which appears only when an app or page asks for it.

| Situation | Chip | One tap on it | Credential Manager |
|---|---|---|---|
| One entry belongs here | Vaultly | Unlock, filled | Unlock, then that account |
| Several belong here | Vaultly | Unlock, list of those accounts | Unlock, then those accounts |
| None belongs here | Vaultly | Unlock, "No login saved for …" and search | Unlock, then nothing to choose |
| Vault locked | Vaultly | Fingerprint, or master password | "Unlock Vaultly" |
| An account chosen on this site or app in the last two minutes | Continue as ‹account›, then Vaultly | Filled with no prompt; "Vaultly" opens the list | As above |
| Username or email page | Vaultly | The username only; the account is ready for the next page | As above |
| Password page | Continue as ‹account›, or Vaultly | The password | As above |
| 2FA page | Continue as ‹account› · code, or Vaultly | The current code; only entries with a 2FA secret are listed | Not used |
| Sign-up (every password field is for a new password) | Strong password, on the password fields (Android 9+); after submitting, "Save to Vaultly?" | The generator, with no unlock; "Use this password" fills every new-password field | Offers to save when the app asks |
| Change password | Vaultly on the current password, Strong password on the new ones; after submitting, "Update password?" | The current password, or the generator | Not used |
| Card form | Vaultly | The only card fills, several are listed | Not used |
| Address form | Vaultly | The only identity fills, several are listed | Not used |
| Search box or other field that is not one of the above | None | Nothing | Not used |
| Email among other questions (contact form) | None, unless the form declares an address; then the address row applies | Nothing | Not used |
| Email alone in its form (newsletter, or the first page of a sign-in) | Vaultly | As on a username page | As above |
| "Autofill" from the field's own long-press menu | Vaultly on any text field | As on a login page | Not used |

A lone email field carries no sign of what it is for, so a newsletter box and the first page of a sign-in look the same. Vaultly offers its chip on both unless Chrome's crowd data says people give a contact address there. No address is shown and nothing is filled until it is tapped.

| Place | What identifies it |
|---|---|
| Page in a browser on the trusted list | The host the browser reports. The list pins package name and signing certificate |
| Native app | Package name and signing certificate, plus the websites Android verified for it |
| WebView inside an app, or a browser not on the trusted list | The app, narrowed by the page it says it shows. That page proves nothing, so it never adds an entry; it only rules out logins saved for other sites. The app's own login is offered on its own screens and on pages of the websites Android verified for it. A choice made there holds for that page only |
| Page an app shows, listed on an entry that is also saved for that app | Listed, never filled alone, if the user has picked that entry on the app's own screens before (kept per signing certificate) |
| Page loaded over `http` | As above, marked as not encrypted. A login saved for `https`, or without a scheme, does not belong here; the sheet names the page as `http://…` and fills one only after "Always use here" or "Use once" |

## Never offer here

The choice is on the sheet the chip opens, on the generator screen, and behind a long press on a keyboard chip (with a question first). Vaultly's Settings lists every place and removes it.

| Chosen on | What it covers |
|---|---|
| A page in a trusted browser | That one host, `http` and `https`. Not its subdomains or other hosts of the same company |
| An app's own screens | That app, and every page it shows |
| A page an app shows | That host in that app only |

A covered place gets no chip, no generated password and no offer to save. "Autofill" from a field's own long-press menu still answers, because the user is asking. Credential Manager is not affected: the app or page opens that sheet itself.

## Several sites and apps

An entry holds any number of websites and apps. The first is the main one; an app is `androidapp://<package>`. Each address is judged by the rules below on its own, `http` and `https` included, and the entry takes its best match.

## Which entries belong

In this order, and for no other reason:

1. Saved for exactly this host.
2. Chosen here by the user before. A choice is kept for the exact page or app, `http` and `https` apart.
3. Saved for this app (`androidapp://…`). The first time it is listed, not filled: a package name alone does not prove which app is asking.
4. Saved for another host of the same registrable domain, by the [Public Suffix List](https://publicsuffix.org/) (`google.com` on `accounts.google.com`; not `ann.github.io` on `bob.github.io`).
5. Saved for a website that Android itself verified as this app's own through Digital Asset Links (Android 12 and later). Vaultly reads Android's record and needs no network.
6. Saved for a site in `equivalent_domains.json`: sites where one account signs in on all of them (`youtube.com` on `google.com`).

An entry's title, an app's name, words inside a package name and an email address used as a username are not evidence.

## How long a pick stays ready

For two minutes a picked account answers the next pages of the same sign-in: the same app with the same signing certificate, or the same site. For an entry with several websites it reaches only those of the page it was picked on; its other sites and apps take a pick of their own.

## Which fields count

Only standard declarations: Android autofill hints, HTML `autocomplete` and `type`, Chrome's own field type, and the Android input type. Names, ids and labels are not read. The one structural rule: a single undeclared text field in the same container as the password is its username.

## Chrome

Chrome ignores the phone's autofill setting until the user picks *Settings → Autofill services → Autofill using another service* in Chrome and restarts it. Until then Vaultly is never asked, and the suggestions in Chrome are Chrome's own, including every email address typed into any site before. Vaultly's Settings screen shows a warning with a button to that Chrome screen while this is the case.

## Saving

A browser says when a form was submitted, so Vaultly offers to save then. Leaving a half-typed page is not a submit. An app that replaces its login screen inside one activity sends no such signal, so there the fields disappearing counts.

Android offers to save only when a field differs from what autofill put there. Vaultly marks the value of every new-password field so that a generated password counts as new, and removes the mark when it reads the submitted login.

A submitted password updates an entry only when that entry is saved for this place. An entry that is here only because the user chose it holds another site's login, so the submitted one is offered as a new entry.

## Who may ask

Requests reach Vaultly only from Android, through screens no other app can start (`FillUnlockActivity`, `FillSessionActivity`, `AutofillRequestActivity`, `CredentialProviderActivity`). `MainActivity`, the one any app can start, reads nothing from its intent and returns nothing.

## Interruptions

| Event | Result |
|---|---|
| Rotation with the sheet open | The sheet and its list stay |
| Screen locked during the fingerprint prompt | The sheet says Vaultly is still locked and offers the fingerprint again, the master password, or close |
| Vaultly's process killed | The chip still opens the sheet; "Continue as" is gone |
| Screen off, two minutes, the last step filled, or another account picked | "Continue as" ends |
| A chip from an earlier screen | It answers the screen it was made for |

## Sources

- [Build autofill services](https://developer.android.com/identity/autofill/autofill-services)
- [Autofill with keyboards](https://developer.android.com/identity/autofill/ime-autofill)
- [Credential provider services](https://developer.android.com/identity/sign-in/credential-provider)
- [Verify app links](https://developer.android.com/training/app-links/verify-applinks)
