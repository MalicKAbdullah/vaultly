import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

/// What to do with a login the user just submitted elsewhere.
sealed class CaptureDecision {
  const CaptureDecision();
}

/// The vault already holds exactly this login.
final class AlreadySaved extends CaptureDecision {
  const AlreadySaved(this.entry);
  final VaultEntry entry;
}

/// The vault holds this account with another password.
final class UpdatePassword extends CaptureDecision {
  const UpdatePassword(this.entry);
  final VaultEntry entry;
}

/// A login the vault does not have yet.
final class SaveNew extends CaptureDecision {
  const SaveNew({required this.title, required this.url});
  final String title;
  final String url;
}

/// Decides between saving, updating and doing nothing. Which entries belong
/// to the page is `IEntryMatching`'s call; this adds the account (username) and
/// the password comparison.
abstract final class LoginCapture {
  /// [belongingHere] are the [entries] that belong to the page or app, best
  /// first. [CapturedLogin.fixEntryId] names the entry the user set out to repair
  /// (the "Change password" button), so the new password goes to exactly
  /// that entry even when other accounts share the site. A login that names
  /// another account is that account's, fix or not.
  static CaptureDecision decide(
    CapturedLogin login, {
    required List<VaultEntry> entries,
    required List<VaultEntry> belongingHere,
  }) {
    final fixEntryId = login.fixEntryId;
    if (fixEntryId != null) {
      for (final e in entries) {
        if (e.id == fixEntryId && _sameAccount(e, login)) {
          return _compare(e, login.password);
        }
      }
    }
    final candidates = [
      for (final e in belongingHere)
        if (e.category == EntryCategory.login && e.passkey == null) e,
    ];
    final username = login.username.trim().toLowerCase();
    for (final e in candidates) {
      if (e.username.trim().toLowerCase() == username) {
        return _compare(e, login.password);
      }
    }
    // A page that never showed us the account (a password-only step) can
    // only belong to the one entry there is.
    if (username.isEmpty && candidates.length == 1) {
      return _compare(candidates.single, login.password);
    }
    return SaveNew(title: login.sourceName, url: _savedFor(login));
  }

  static bool _sameAccount(VaultEntry entry, CapturedLogin login) {
    final username = login.username.trim().toLowerCase();
    return username.isEmpty || entry.username.trim().toLowerCase() == username;
  }

  static const String _appScheme = 'androidapp://';

  /// What a new entry is saved for: the page's host, or the app as
  /// `androidapp://<package>`, so it is found there next time.
  static String _savedFor(CapturedLogin login) => switch ((
        login.host,
        login.package,
      )) {
        (final String host, _) => host,
        (null, final String package) => '$_appScheme$package',
        (null, null) =>
          throw StateError('A captured login names a site or an app'),
      };

  static CaptureDecision _compare(VaultEntry entry, String password) =>
      entry.password == password ? AlreadySaved(entry) : UpdatePassword(entry);
}
