import 'package:flutter/services.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

/// Where a login is asked for or was submitted: a website a trusted browser
/// shows ([domain]) or an app ([package]), never both. [claimedDomain] is
/// the page the app says it shows, which only narrows what belongs there;
/// [cleartext] is an unencrypted (`http`) page.
typedef LoginPlace = ({
  String? domain,
  String? package,
  String? claimedDomain,
  bool cleartext,
});

/// An entry that belongs to a place. [savedHere] is false when it does only
/// because the user chose it there: the entry is saved for somewhere else,
/// so a login submitted at the place must not change it.
typedef PlacedEntry = ({VaultEntry entry, bool savedHere});

/// Tells which entries belong to a website or app. The rules live in
/// Kotlin's `EntryMatcher`, where the fingerprint sheet uses them too: they
/// need Android's own record of which websites an app is verified for.
abstract interface class IEntryMatching {
  /// The entries of [entries] that belong to [place], best first.
  Future<List<PlacedEntry>> rank(List<VaultEntry> entries, LoginPlace place);
}

final class MethodChannelEntryMatching implements IEntryMatching {
  const MethodChannelEntryMatching();

  static const MethodChannel _channel = MethodChannel('vaultly/match');

  @override
  Future<List<PlacedEntry>> rank(
    List<VaultEntry> entries,
    LoginPlace place,
  ) async {
    final ranked =
        await _channel.invokeListMethod<Map<Object?, Object?>>('rank', {
      'domain': place.domain,
      'package': place.package,
      'claimedDomain': place.claimedDomain,
      'cleartext': place.cleartext,
      'entries': [
        for (final e in entries) {'id': e.id, 'title': e.title, 'urls': e.urls},
      ],
    });
    final byId = {for (final e in entries) e.id: e};
    return [
      for (final e in ranked!)
        (entry: byId[e['id']! as String]!, savedHere: e['savedHere']! as bool),
    ];
  }
}
