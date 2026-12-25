import 'dart:io';

import 'package:core_backup/core_backup.dart';
import 'package:core_crypto/core_crypto.dart';
import 'package:core_notify/core_notify.dart';
import 'package:core_star/core_star.dart';
import 'package:core_storage/core_storage.dart';
import 'package:core_update/core_update.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';
import 'package:vaultkey/src/core/app_info.dart';
import 'package:vaultkey/src/core/background_worker.dart';
import 'package:vaultkey/src/core/clock.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/core/interfaces/entry_matching.dart';
import 'package:vaultkey/src/core/interfaces/fill_session_bridge.dart';
import 'package:vaultkey/src/core/interfaces/biometric_key_vault.dart';
import 'package:vaultkey/src/core/interfaces/key_derivation.dart';
import 'package:vaultkey/src/core/interfaces/print_bridge.dart';
import 'package:vaultkey/src/core/interfaces/vault_file_store.dart';
import 'package:vaultkey/src/core/services/clipboard_guard.dart';
import 'package:vaultkey/src/features/auth/services/biometric_service.dart';
import 'package:vaultkey/src/features/auth/services/master_auth_service.dart';
import 'package:vaultkey/src/features/backup/services/backup_codec.dart';
import 'package:vaultkey/src/features/notifications/vault_notifier.dart';
import 'package:vaultkey/src/features/sync/services/sync_ledger.dart';
import 'package:vaultkey/src/features/vault/data/vault_repository.dart';

/// Composition root. Tests override the leaf providers (storage, file store,
/// key derivation, clock, clipboard, backup folder, biometrics, background
/// worker) with in-memory fakes — no platform channels.
final clockProvider = Provider<Clock>((_) => const SystemClock());

final secureStorageProvider = Provider<ISecureStorage>(
  (_) => const SecureStorageImpl(FlutterSecureStorage()),
);

final fileStoreProvider = Provider<IVaultFileStore>(
  (_) => const DocumentsVaultFileStore(),
);

final backgroundWorkerProvider = Provider<IBackgroundWorker>(
  (_) => const IsolateWorker(),
);

/// The one ordered handle on the vault file every component writes through.
final vaultFileProvider = Provider<VaultFile>(
  (ref) => VaultFile(ref.watch(fileStoreProvider)),
);

final cipherServiceProvider = Provider<CipherService>(
  (_) => const CipherService(),
);

final keyDerivationProvider = Provider<IKeyDerivation>(
  (_) => const Argon2KeyDerivation(KeyDerivationService()),
);

final systemClipboardProvider = Provider<ISystemClipboard>(
  (_) => const FlutterSystemClipboard(),
);

final clipboardGuardProvider = Provider<ClipboardGuard>((ref) {
  final guard = ClipboardGuard(clipboard: ref.watch(systemClipboardProvider));
  ref.onDispose(guard.dispose);
  return guard;
});

final printBridgeProvider = Provider<IPrintBridge>(
  (_) => const MethodChannelPrintBridge(),
);

final fillSessionBridgeProvider = Provider<IFillSessionBridge>(
  (_) => const MethodChannelFillSessionBridge(),
);

final autofillBridgeProvider = Provider<IAutofillBridge>(
  (_) => const MethodChannelAutofillBridge(),
);

final entryMatchingProvider = Provider<IEntryMatching>(
  (_) => const MethodChannelEntryMatching(),
);

final biometricAuthenticatorProvider = Provider<IBiometricAuthenticator>(
  (_) => LocalAuthBiometric(),
);

/// Hardware-bound on Android; app-gated secure storage elsewhere.
final biometricKeyVaultProvider = Provider<IBiometricKeyVault>(
  (ref) => Platform.isAndroid
      ? const AndroidKeystoreKeyVault()
      : SecureStorageKeyVault(
          storage: ref.watch(secureStorageProvider),
          authenticator: ref.watch(biometricAuthenticatorProvider),
        ),
);

final biometricServiceProvider = Provider<BiometricUnlockService>(
  (ref) => BiometricUnlockService(
    storage: ref.watch(secureStorageProvider),
    authenticator: ref.watch(biometricAuthenticatorProvider),
    vault: ref.watch(biometricKeyVaultProvider),
  ),
);

final masterAuthServiceProvider = Provider<MasterAuthService>(
  (ref) => MasterAuthService(
    storage: ref.watch(secureStorageProvider),
    keyDerivation: ref.watch(keyDerivationProvider),
    cipher: ref.watch(cipherServiceProvider),
    fileStore: ref.watch(vaultFileProvider),
    clock: ref.watch(clockProvider),
  ),
);

final vaultRepositoryProvider = Provider<VaultRepository>(
  (ref) => VaultRepository(
    file: ref.watch(vaultFileProvider),
    cipher: ref.watch(cipherServiceProvider),
    worker: ref.watch(backgroundWorkerProvider),
  ),
);

/// Device identity, pairings and deletion tombstones for device sync.
final syncLedgerProvider = Provider<SyncLedger>(
  (ref) => SyncLedger(
    storage: ref.watch(secureStorageProvider),
    newDeviceId: const Uuid().v4,
    defaultDeviceName: Platform.isIOS ? 'iPhone' : 'Android',
  ),
);

final backupCodecProvider = Provider<BackupCodec>(
  (ref) => BackupCodec(
    keyDerivation: ref.watch(keyDerivationProvider),
    cipher: ref.watch(cipherServiceProvider),
    appVersion: () => ref.read(appVersionProvider.future),
  ),
);

final backupFolderProvider = Provider<IBackupFolder>(
  (_) =>
      Platform.isAndroid ? SafBackupFolder() : const AppDocumentsBackupFolder(),
);

final autoBackupServiceProvider = Provider<AutoBackupService>(
  (ref) => AutoBackupService(
    storage: ref.watch(secureStorageProvider),
    folder: ref.watch(backupFolderProvider),
    keyPrefix: 'vaultkey',
    fileLabel: 'Vaultly',
    fileExtension: 'vkbackup',
    now: () => ref.read(clockProvider).now(),
  ),
);

// -- In-app update (core_update) ------------------------------------------

/// Set for app-store builds (`--dart-define=OFFLYNE_STORE=fdroid`), whose
/// store delivers updates: the GitHub update check never runs and its
/// Settings section and home banner are not built.
const bool storeBuild = bool.hasEnvironment('OFFLYNE_STORE');

/// Secure-storage key for the auto-check preference.
const String updateAutoCheckKey = 'vaultkey_update_autocheck';

final updateServiceProvider = Provider<IUpdateService>(
  (_) => GithubUpdateService(owner: AppInfo.owner, repo: AppInfo.repo),
);

/// Auto-check preference (persisted; on by default). Toggle in Settings.
final updateAutoCheckProvider = FutureProvider<bool>(
  (ref) async =>
      await ref.watch(secureStorageProvider).read(key: updateAutoCheckKey) !=
      'false',
);

/// The newer release found by the background check; null when there is none
/// or the check is off, skipped in store builds, or failed (a failed check
/// stays silent).
final updateCheckProvider = FutureProvider<UpdateInfo?>((ref) async {
  if (storeBuild) return null;
  if (!await ref.watch(updateAutoCheckProvider.future)) return null;
  return switch (await ref.watch(updateServiceProvider).check()) {
    UpdateAvailable(:final info) => info,
    UpToDate() || UpdateCheckFailed() => null,
  };
});

/// Session-only dismissal of the update banner.
final updateDismissedProvider = StateProvider<bool>((_) => false);

/// The quiet request for a GitHub star (core_star).
final starPromptProvider = Provider<StarPrompt>((ref) {
  final prompt = StarPrompt(
    const StarProject(
      appName: AppInfo.name,
      owner: AppInfo.owner,
      repo: AppInfo.repo,
    ),
  );
  ref.onDispose(prompt.dispose);
  return prompt;
});

// -- Notifications (core_notify) ------------------------------------------

/// Overridden in main() with an initialized [LocalNotify].
final notifyProvider = Provider<INotify>((_) => const NoopNotify());

final vaultNotifierProvider = Provider<VaultNotifier>(
  (ref) => VaultNotifier(
    notify: ref.watch(notifyProvider),
    storage: ref.watch(secureStorageProvider),
  ),
);
