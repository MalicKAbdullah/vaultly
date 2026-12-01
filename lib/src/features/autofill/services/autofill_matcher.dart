import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

/// Ranks vault entries against an autofill request by what the entry is
/// saved for, never by its title or by guessing from names:
///
/// * a web page matches an entry saved for the same host (100) or for a
///   parent or child of it (80, `accounts.google.com` and `google.com`);
/// * an app matches an entry saved for that app as `androidapp://<package>`
///   (100), the form Vaultly saves app logins under and Bitwarden exports.
///
/// Kotlin's `EntryMatcher` holds the same rules, checked against the shared
/// vectors in `test/fixtures/contract/matcher_vectors.json`.
abstract final class AutofillMatcher {
  static const int exactHost = 100;
  static const int relatedHost = 80;
  static const int sameApp = 100;

  /// The URL scheme an entry saved for an Android app carries.
  static const String appScheme = 'androidapp://';

  /// How well [entry] matches [request]. 0 means no match.
  static int score(VaultEntry entry, AutofillFillRequest request) {
    final domain = request.domain;
    if (domain != null) {
      final host = normalizeHost(domain);
      final entryHost = normalizeHost(entry.url);
      if (host.isEmpty || entryHost.isEmpty) return 0;
      if (entryHost == host) return exactHost;
      if (host.endsWith('.$entryHost') || entryHost.endsWith('.$host')) {
        return relatedHost;
      }
      return 0;
    }
    final package = request.package;
    if (package != null && appPackage(entry.url) == package.toLowerCase()) {
      return sameApp;
    }
    return 0;
  }

  /// Entries that match [request], best first (ties by title).
  static List<VaultEntry> rank(
    List<VaultEntry> entries,
    AutofillFillRequest request,
  ) {
    final scored = [
      for (final entry in entries)
        if (score(entry, request) > 0)
          (entry: entry, score: score(entry, request)),
    ]..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        return a.entry.title
            .toLowerCase()
            .compareTo(b.entry.title.toLowerCase());
      });
    return [for (final item in scored) item.entry];
  }

  /// The package of an entry saved for an app, or null for any other URL.
  static String? appPackage(String url) {
    final value = url.trim().toLowerCase();
    if (!value.startsWith(appScheme)) return null;
    final package = value.substring(appScheme.length).split('/').first;
    return package.isEmpty ? null : package;
  }

  /// Lowercased host without scheme, path, port, or a leading `www.`; empty
  /// for an app entry or text that is not a URL.
  static String normalizeHost(String raw) {
    var value = raw.trim().toLowerCase();
    if (value.isEmpty || value.startsWith(appScheme)) return '';
    if (!value.contains('://')) value = 'https://$value';
    final Uri uri;
    try {
      uri = Uri.parse(value);
    } on FormatException {
      return '';
    }
    final host = uri.host;
    return host.startsWith('www.') ? host.substring(4) : host;
  }
}
