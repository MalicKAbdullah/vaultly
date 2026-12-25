import 'package:flutter/services.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

/// Where a login is asked for or was submitted: a website a trusted browser
/// shows ([domain]) or an app ([package]), never both.
typedef LoginPlace = ({String? domain, String? package});

/// Tells which entries belong to a website or app. The rules live in
/// Kotlin's `EntryMatcher`, where the fingerprint sheet uses them too: they
/// need Android's own record of which websites an app is verified for.
abstract interface class IEntryMatching {
  /// The entries of [entries] that belong to [place], best first.
  Future<List<VaultEntry>> rank(List<VaultEntry> entries, LoginPlace place);
}

final class MethodChannelEntryMatching implements IEntryMatching {
  const MethodChannelEntryMatching();

  static const MethodChannel _channel = MethodChannel('vaultly/match');

  @override
  Future<List<VaultEntry>> rank(
    List<VaultEntry> entries,
    LoginPlace place,
  ) async {
    final ids = await _channel.invokeListMethod<String>('rank', {
      'domain': place.domain,
      'package': place.package,
      'entries': [
        for (final e in entries) {'id': e.id, 'title': e.title, 'url': e.url},
      ],
    });
    final byId = {for (final e in entries) e.id: e};
    return [for (final id in ids!) byId[id]!];
  }
}
