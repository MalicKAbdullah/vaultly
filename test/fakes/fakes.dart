import 'dart:async';
import 'dart:typed_data';

import 'package:core_backup/core_backup.dart';
import 'package:core_storage/core_storage.dart';
import 'package:vaultkey/src/core/background_worker.dart';
import 'package:vaultkey/src/core/clock.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/core/interfaces/entry_matching.dart';
import 'package:vaultkey/src/core/interfaces/fill_session_bridge.dart';
import 'package:vaultkey/src/core/interfaces/key_derivation.dart';
import 'package:vaultkey/src/core/interfaces/vault_file_store.dart';
import 'package:vaultkey/src/core/services/clipboard_guard.dart';
import 'package:vaultkey/src/features/auth/services/biometric_service.dart';
import 'package:vaultkey/src/features/totp/models/totp_config.dart';
import 'package:vaultkey/src/features/vault/models/card_details.dart';
import 'package:vaultkey/src/features/vault/models/identity_details.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

/// In-memory ISecureStorage — no platform channels.
final class FakeSecureStorage implements ISecureStorage {
  final Map<String, String> store = {};

  /// Every key read, in order — for asserting what the unlock path touches.
  final List<String> reads = [];

  @override
  Future<void> write({required String key, required String value}) async {
    store[key] = value;
  }

  @override
  Future<String?> read({required String key}) async {
    reads.add(key);
    return store[key];
  }

  @override
  Future<void> delete({required String key}) async {
    store.remove(key);
  }

  @override
  Future<void> deleteAll() async => store.clear();

  @override
  Future<Map<String, String>> readAll() async => Map.of(store);
}

/// Runs worker tasks on the calling isolate. Widget tests need it: their
/// fake-async zone never delivers a real isolate's result.
final class InlineWorker implements IBackgroundWorker {
  const InlineWorker();

  @override
  Future<R> run<R>(FutureOr<R> Function() task) async => task();
}

/// In-memory vault file.
final class InMemoryFileStore implements IVaultFileStore {
  Uint8List? bytes;
  int writeCount = 0;
  int readCount = 0;

  /// When set, writes wait for it — a slow disk, for ordering tests.
  Future<void>? writeGate;

  @override
  Future<Uint8List?> read() async {
    readCount++;
    return bytes;
  }

  @override
  Future<Uint8List?> readHead(int length) async {
    final stored = bytes;
    return stored?.sublist(0, length < stored.length ? length : stored.length);
  }

  @override
  Future<void> write(Uint8List data) async {
    await writeGate;
    bytes = Uint8List.fromList(data);
    writeCount++;
  }

  @override
  Future<void> delete() async {
    bytes = null;
  }
}

/// Fast deterministic KDF (FNV-1a over password+salt) standing in for
/// Argon2id. Different passwords or salts yield different 32-byte keys.
final class FakeKeyDerivation implements IKeyDerivation {
  @override
  Future<Uint8List> deriveKey({
    required String password,
    required Uint8List salt,
  }) async {
    final input = [...password.codeUnits, ...salt];
    final key = Uint8List(32);
    var hash = 0x811c9dc5;
    for (var i = 0; i < key.length; i++) {
      for (final byte in input) {
        hash ^= byte ^ i;
        hash = (hash * 0x01000193) & 0xFFFFFFFF;
      }
      key[i] = hash & 0xFF;
    }
    return key;
  }
}

/// Clock whose current time is controlled by the test.
final class FixedClock implements Clock {
  FixedClock(this.current);

  DateTime current;

  void advance(Duration duration) => current = current.add(duration);

  @override
  DateTime now() => current;
}

/// In-memory clipboard.
final class FakeClipboard implements ISystemClipboard {
  String? text;

  @override
  Future<String?> getText() async => text;

  @override
  Future<void> setText(String value) async => text = value;
}

/// In-memory backup folder that records written files.
final class FakeBackupFolder implements IBackupFolder {
  BackupFolderSelection? selection =
      const BackupFolderSelection(uri: 'fake://backups', name: 'Backups');
  final Map<String, Uint8List> files = {};
  bool failWrites = false;

  @override
  Future<BackupFolderSelection?> pickFolder() async => selection;

  @override
  Future<void> writeFile({
    required String folderUri,
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (failWrites) {
      throw Exception('folder unavailable');
    }
    files[fileName] = bytes;
  }
}

/// Scripted biometric prompt.
final class FakeBiometricAuthenticator implements IBiometricAuthenticator {
  FakeBiometricAuthenticator({this.supported = true, this.result = true});

  bool supported;
  bool result;

  /// Runs as the prompt goes up, before [result] is returned.
  void Function()? onPrompt;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> authenticate(String reason) async {
    onPrompt?.call();
    return result;
  }
}

/// Scripted autofill platform bridge; records what Flutter handed back.
final class FakeAutofillBridge implements IAutofillBridge {
  FakeAutofillBridge(
      {this.request, this.supported = true, this.enabled = false});

  AutofillFillRequest? request;
  bool supported;
  bool enabled;

  /// What Android decides about [request]; by default every entry of the
  /// vault is listed.
  AutofillPlan Function(List<VaultEntry> entries) planFor = (entries) {
    final ids = [for (final e in entries) e.id];
    return AutofillPlan(ranked: ids, answerable: ids.toSet());
  };

  ({VaultEntry entry, bool belongsHere})? completed;
  bool cancelled = false;
  int openSettingsCalls = 0;

  @override
  Future<AutofillFillRequest?> pendingRequest() async => request;

  @override
  Future<AutofillPlan> plan(List<VaultEntry> entries) async => planFor(entries);

  @override
  Future<void> complete(VaultEntry entry, {required bool belongsHere}) async =>
      completed = (entry: entry, belongsHere: belongsHere);

  @override
  Future<void> cancel() async => cancelled = true;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> isEnabled() async => enabled;

  @override
  Future<bool> openSettings() async {
    openSettingsCalls++;
    return true;
  }

  int forgetCalls = 0;
  CapturedLogin? save;
  final List<String?> finishedSaves = [];
  final List<String?> linkedEntries = [];

  @override
  Future<CapturedLogin?> pendingSave() async => save;

  @override
  Future<void> finishSave({String? message, String? entryId}) async {
    finishedSaves.add(message);
    linkedEntries.add(entryId);
    save = null;
  }

  Map<String, String> browsers = const {};
  final List<String> openedBrowserSettings = [];

  @override
  Future<Map<String, String>> browsersNotUsingAutofill() async => browsers;

  @override
  Future<bool> openBrowserSettings(String package) async {
    openedBrowserSettings.add(package);
    return true;
  }

  @override
  Future<void> forgetFillState() async => forgetCalls++;

  String? usedPassword;
  bool neverOfferedHere = false;
  List<NeverOfferPlace> places = [];
  Map<String, String> apps = const {};

  @override
  Future<void> useNewPassword(String password) async => usedPassword = password;

  @override
  Future<void> neverOfferHere() async => neverOfferedHere = true;

  @override
  Future<List<NeverOfferPlace>> neverOffered() async => List.of(places);

  @override
  Future<void> offerAgain(String key) async =>
      places.removeWhere((p) => p.key == key);

  @override
  Future<Map<String, String>> installedApps() async => apps;
}

/// Entries belong to a place when they are saved for exactly it. The real
/// rules are Kotlin's and tested there.
final class FakeEntryMatching implements IEntryMatching {
  @override
  Future<List<PlacedEntry>> rank(
    List<VaultEntry> entries,
    LoginPlace place,
  ) async =>
      [
        for (final e in entries)
          if (e.urls.contains(place.domain ?? 'androidapp://${place.package}'))
            (entry: e, savedHere: true),
      ];
}

/// Builds a [VaultEntry] with sensible defaults for tests.
VaultEntry makeEntry({
  String id = 'id-1',
  String title = 'Example',
  String username = 'user@example.com',
  String password = 'kV9#mQ2x!pW7zR4t',
  String url = 'example.com',
  List<String>? urls,
  String notes = '',
  EntryCategory category = EntryCategory.login,
  bool favorite = false,
  TotpConfig? totp,
  CardDetails? card,
  IdentityDetails? identity,
  DateTime? createdAt,
  DateTime? updatedAt,
  DateTime? passwordChangedAt,
  List<PasswordHistoryEntry> history = const [],
}) {
  final created = createdAt ?? DateTime(2026, 6, 1);
  return VaultEntry(
    id: id,
    title: title,
    username: username,
    password: password,
    urls: urls ?? [if (url.isNotEmpty) url],
    notes: notes,
    category: category,
    favorite: favorite,
    totp: totp,
    card: card,
    identity: identity,
    createdAt: created,
    updatedAt: updatedAt ?? created,
    passwordChangedAt: passwordChangedAt ?? created,
    history: history,
  );
}

/// In-memory fill session.
final class FakeFillSessionBridge implements IFillSessionBridge {
  String? armedEntryId;
  bool enabled = true;
  int clears = 0;

  @override
  Future<void> arm({
    required String entryId,
    required String title,
    required String username,
    required String password,
    required String url,
    Map<String, Object>? totp,
  }) async =>
      armedEntryId = entryId;

  @override
  Future<void> clear() async {
    clears++;
    armedEntryId = null;
  }

  String? fixEntryId;
  String? fixUrl;

  @override
  Future<void> startFix({required String entryId, required String url}) async {
    fixEntryId = entryId;
    fixUrl = url;
  }

  @override
  Future<void> endFix() async => fixEntryId = fixUrl = null;

  @override
  Future<String?> liveEntryId() async => armedEntryId;

  @override
  Future<bool> isEnabled() async => enabled;

  @override
  Future<void> setEnabled(bool value) async => enabled = value;

  bool copyCode = false;

  @override
  Future<bool> isCopyCodeEnabled() async => copyCode;

  @override
  Future<void> setCopyCode(bool value) async => copyCode = value;
}
