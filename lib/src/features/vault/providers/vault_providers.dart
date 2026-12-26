import 'dart:async';
import 'dart:convert';

import 'package:core_backup/core_backup.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/features/auth/providers/auth_providers.dart';
import 'package:vaultkey/src/features/backup/providers/backup_providers.dart';
import 'package:vaultkey/src/features/totp/models/totp_config.dart';
import 'package:vaultkey/src/features/vault/models/card_details.dart';
import 'package:vaultkey/src/features/vault/models/identity_details.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

const _uuid = Uuid();

/// Producer for Settings "Back up now" — encrypts the current vault into the
/// app's `.vkbackup` bytes, fed to the shared auto-backup engine.
final vaultBackupProducerProvider = Provider<BackupProducer>((ref) {
  return (passphrase) async {
    final entries = await ref.read(vaultEntriesProvider.future);
    final raw = await ref.read(backupCodecProvider).encode(
          entries: entries,
          passphrase: passphrase!,
          createdAt: ref.read(clockProvider).now(),
        );
    return Uint8List.fromList(utf8.encode(raw));
  };
});

final vaultEntriesProvider =
    AsyncNotifierProvider<VaultNotifier, List<VaultEntry>>(VaultNotifier.new);

/// Holds and mutates the decrypted vault for the current session. Every
/// mutation is persisted (re-encrypted) immediately.
///
/// The session decrypts the vault before it reports unlocked, so [build]
/// returns the entries synchronously and the first frame after an unlock
/// already has them.
class VaultNotifier extends AsyncNotifier<List<VaultEntry>> {
  @override
  FutureOr<List<VaultEntry>> build() {
    final status = ref.watch(sessionProvider);
    if (status != AuthStatus.unlocked) return const [];

    final entries = ref.read(sessionProvider.notifier).takeOpenedVault();
    // Scheduled auto-backup piggybacks on unlock; it never blocks loading.
    unawaited(
      ref.read(autoBackupControllerProvider.notifier).runIfDue(entries),
    );
    return entries;
  }

  /// Mutations build on the loaded vault. A vault that failed to open has
  /// no entries to build on, and saving over it would destroy it.
  List<VaultEntry> get _current => state.requireValue;

  DateTime _now() => ref.read(clockProvider).now();

  /// Creates a new entry and returns it.
  Future<VaultEntry> create({
    required String title,
    required String username,
    required String password,
    required List<String> urls,
    required String notes,
    required EntryCategory category,
    TotpConfig? totp,
    CardDetails? card,
    IdentityDetails? identity,
    bool favorite = false,
  }) async {
    final now = _now();
    final entry = VaultEntry(
      id: _uuid.v4(),
      title: title,
      username: username,
      password: password,
      urls: urls,
      notes: notes,
      category: category,
      favorite: favorite,
      totp: totp,
      card: card,
      identity: identity,
      createdAt: now,
      updatedAt: now,
      passwordChangedAt: now,
    );
    await commit([..._current, entry]);
    return entry;
  }

  /// Applies edits to an existing entry. When the password changed, the old
  /// one is pushed into the entry's history.
  Future<void> applyEdit(
    String id, {
    required String title,
    required String username,
    required String password,
    required List<String> urls,
    required String notes,
    required EntryCategory category,
    TotpConfig? totp,
    CardDetails? card,
    IdentityDetails? identity,
  }) async {
    final now = _now();
    await commit([
      for (final e in _current)
        if (e.id == id)
          e.withNewPassword(password, now).copyWith(
                title: title,
                username: username,
                urls: urls,
                notes: notes,
                category: category,
                totp: () => totp,
                card: () => card,
                identity: () => identity,
                updatedAt: now,
              )
        else
          e,
    ]);
  }

  /// Adds [entry] as it is (an entry received from another phone, which
  /// already has its own new id).
  Future<void> add(VaultEntry entry) => commit([..._current, entry]);

  /// Sets [id]'s password, keeping the old one in its history.
  Future<void> updatePassword(String id, String password) async {
    final now = _now();
    await commit([
      for (final e in _current)
        if (e.id == id) e.withNewPassword(password, now) else e,
    ]);
  }

  Future<void> toggleFavorite(String id) async {
    final now = _now();
    await commit([
      for (final e in _current)
        if (e.id == id)
          e.copyWith(favorite: !e.favorite, updatedAt: now)
        else
          e,
    ]);
  }

  Future<void> delete(String id) async {
    await commit(_current.where((e) => e.id != id).toList());
  }

  /// Replaces the whole vault (backup restore, imports, device sync).
  Future<void> replaceAll(List<VaultEntry> entries) => commit(entries);

  /// Persists [entries] and publishes them as the new state. Items that
  /// disappear get a sync tombstone first, so a crash between the two
  /// writes can only delete on the next sync, never resurrect.
  @protected
  @visibleForOverriding
  Future<void> commit(List<VaultEntry> entries) async {
    await ref
        .read(syncLedgerProvider)
        .trackWrite(before: _current, after: entries, at: _now());
    final session = ref.read(sessionProvider.notifier);
    await ref
        .read(vaultRepositoryProvider)
        .save(entries, session.vaultKey, session.salt);
    state = AsyncData(entries);
  }
}

/// Sort order for the vault list.
enum VaultSort {
  recent('Recently updated'),
  alphabetical('A to Z');

  const VaultSort(this.label);

  final String label;
}

/// Search/filter/sort state for the vault list.
final vaultQueryProvider =
    NotifierProvider<VaultQueryNotifier, VaultQuery>(VaultQueryNotifier.new);

@immutable
final class VaultQuery {
  const VaultQuery({
    this.search = '',
    this.category,
    this.favoritesOnly = false,
    this.sort = VaultSort.recent,
  });

  final String search;
  final EntryCategory? category;
  final bool favoritesOnly;
  final VaultSort sort;

  VaultQuery copyWith({
    String? search,
    EntryCategory? Function()? category,
    bool? favoritesOnly,
    VaultSort? sort,
  }) =>
      VaultQuery(
        search: search ?? this.search,
        category: category == null ? this.category : category(),
        favoritesOnly: favoritesOnly ?? this.favoritesOnly,
        sort: sort ?? this.sort,
      );
}

final class VaultQueryNotifier extends Notifier<VaultQuery> {
  @override
  VaultQuery build() => const VaultQuery();

  void setSearch(String value) => state = state.copyWith(search: value);

  void setCategory(EntryCategory? category) =>
      state = state.copyWith(category: () => category);

  void toggleFavoritesOnly() =>
      state = state.copyWith(favoritesOnly: !state.favoritesOnly);

  void setSort(VaultSort sort) => state = state.copyWith(sort: sort);
}

/// The vault list after search, filters, and sorting are applied.
final filteredEntriesProvider = Provider<List<VaultEntry>>((ref) {
  final entries = ref.watch(vaultEntriesProvider).valueOrNull ?? const [];
  final query = ref.watch(vaultQueryProvider);

  final needle = query.search.trim().toLowerCase();
  final result = entries.where((e) {
    if (query.favoritesOnly && !e.favorite) return false;
    if (query.category != null && e.category != query.category) return false;
    if (needle.isEmpty) return true;
    return e.title.toLowerCase().contains(needle) ||
        e.username.toLowerCase().contains(needle) ||
        e.urls.any((address) => address.toLowerCase().contains(needle));
  }).toList();

  switch (query.sort) {
    case VaultSort.recent:
      return result..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    case VaultSort.alphabetical:
      // Lower-case each title once, not once per comparison.
      final keyed = [
        for (final e in result) (key: e.title.toLowerCase(), entry: e),
      ]..sort((a, b) => a.key.compareTo(b.key));
      return [for (final k in keyed) k.entry];
  }
});

/// Counts behind the filter chips and the overview, taken in one pass and
/// recomputed only when the vault changes.
final vaultTallyProvider = Provider<VaultTally>((ref) {
  final entries = ref.watch(vaultEntriesProvider).valueOrNull ?? const [];
  final byCategory = {for (final c in EntryCategory.values) c: 0};
  var favorites = 0;
  var withTotp = 0;
  var withPassword = 0;
  for (final e in entries) {
    byCategory[e.category] = byCategory[e.category]! + 1;
    if (e.favorite) favorites++;
    if (e.totp != null) withTotp++;
    if (e.password.isNotEmpty) withPassword++;
  }
  return VaultTally(
    total: entries.length,
    favorites: favorites,
    withTotp: withTotp,
    withPassword: withPassword,
    byCategory: byCategory,
  );
});

@immutable
final class VaultTally {
  const VaultTally({
    required this.total,
    required this.favorites,
    required this.withTotp,
    required this.withPassword,
    required this.byCategory,
  });

  final int total;
  final int favorites;
  final int withTotp;
  final int withPassword;

  /// Every category, including those with no entries.
  final Map<EntryCategory, int> byCategory;
}

/// Looks up one entry by id (detail screen).
final entryByIdProvider = Provider.family<VaultEntry?, String>((ref, id) {
  final entries = ref.watch(vaultEntriesProvider).valueOrNull ?? const [];
  for (final entry in entries) {
    if (entry.id == id) return entry;
  }
  return null;
});
