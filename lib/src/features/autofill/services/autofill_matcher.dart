import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

/// Ranks vault entries against an autofill request from the entry's own
/// data and the structure of hosts and package names; no word lists:
///
/// * a web page matches an entry saved for the same host (100), for a parent
///   or child of it (80, `accounts.google.com` and `google.com`), or one whose
///   title holds a label of the page's host as a whole word (40, "Google" on
///   accounts.google.com; the last label is the top-level domain and is not
///   compared);
/// * an app matches an entry saved for it as `androidapp://<package>` (100),
///   the form Vaultly saves app logins under and Bitwarden exports, or an
///   entry for the domain its package declares by the reverse-domain
///   convention (60, `com.github.android` declares github.com, and
///   `uk.co.bank.app` bank.co.uk), or a subdomain of it.
///
/// Kotlin's `EntryMatcher` holds the same rules, checked against the shared
/// vectors in `test/fixtures/contract/matcher_vectors.json`.
abstract final class AutofillMatcher {
  static const int exactHost = 100;
  static const int relatedHost = 80;
  static const int sameApp = 100;
  static const int packageDomain = 60;
  static const int titleLabel = 40;

  /// The URL scheme an entry saved for an Android app carries.
  static const String appScheme = 'androidapp://';

  /// How well [entry] matches [request]. 0 means no match.
  static int score(VaultEntry entry, AutofillFillRequest request) {
    final entryHost = normalizeHost(entry.url);
    final domain = request.domain;
    if (domain != null) {
      final host = normalizeHost(domain);
      if (host.isEmpty) return 0;
      if (entryHost.isNotEmpty) {
        if (entryHost == host) return exactHost;
        if (host.endsWith('.$entryHost') || entryHost.endsWith('.$host')) {
          return relatedHost;
        }
      }
      return titleNamesHost(entry.title, host) ? titleLabel : 0;
    }
    final package = request.package?.toLowerCase();
    if (package == null) return 0;
    if (appPackage(entry.url) == package) return sameApp;
    if (entryHost.isNotEmpty &&
        packageDomains(package).any(
          (d) => entryHost == d || entryHost.endsWith('.$d'),
        )) {
      return packageDomain;
    }
    return 0;
  }

  /// The domains a package declares by the reverse-domain convention: its
  /// first two labels reversed (`com.github.android` → github.com) and its
  /// first three (`uk.co.bank.app` → bank.co.uk).
  static List<String> packageDomains(String package) {
    final labels = package.split('.');
    return [
      for (final n in const [2, 3])
        if (labels.length >= n) labels.take(n).toList().reversed.join('.'),
    ];
  }

  /// Whether [title] holds, as a whole word, one of [host]'s labels other
  /// than the last (the top-level domain).
  static bool titleNamesHost(String title, String host) {
    final words = wordsOf(title).toSet();
    final labels = host.split('.');
    return labels
        .take(labels.length - 1)
        .any((label) => label.isNotEmpty && words.contains(label));
  }

  /// Lower-case words of [text], split on anything but letters and digits.
  static List<String> wordsOf(String text) => [
        for (final w in text
            .toLowerCase()
            .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
          if (w.isNotEmpty) w,
      ];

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
