import 'package:core_crypto/core_crypto.dart';
import 'package:vaultkey/src/core/app_info.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/core/interfaces/biometric_key_vault.dart';
import 'package:vaultkey/src/core/interfaces/vault_file_store.dart';
import 'package:vaultkey/src/features/auth/providers/auth_providers.dart';
import 'package:vaultkey/src/features/auth/services/master_auth_service.dart';
import 'package:vaultkey/src/features/vault/data/vault_repository.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';

import 'fakes.dart';

/// A real vault on in-memory storage: the real session, vault notifier,
/// repository and encryption, so a test can ask what was written to disk.
final class UnlockedVault {
  UnlockedVault._(this.storage, this.fileStore, this.clock);

  static const password = 'correct horse';

  final FakeSecureStorage storage;
  final InMemoryFileStore fileStore;
  final FixedClock clock;
  late final ProviderContainer container;

  /// Writes a vault holding [entries]; [unlock] then opens it.
  static Future<UnlockedVault> create(
    List<VaultEntry> entries, {
    List<Override> overrides = const [],
    DateTime? now,
  }) async {
    final vault = UnlockedVault._(
      FakeSecureStorage(),
      InMemoryFileStore(),
      FixedClock(now ?? DateTime(2026, 7, 5, 12)),
    );
    final setup = await MasterAuthService(
      storage: vault.storage,
      keyDerivation: FakeKeyDerivation(),
      cipher: const CipherService(),
      fileStore: vault.fileStore,
      clock: vault.clock,
    ).setup(password);
    await VaultRepository(
      file: VaultFile(vault.fileStore),
      cipher: const CipherService(),
      worker: const InlineWorker(),
    ).save(entries, setup.key, setup.salt);
    vault.container = ProviderContainer(
      overrides: [
        secureStorageProvider.overrideWithValue(vault.storage),
        fileStoreProvider.overrideWithValue(vault.fileStore),
        keyDerivationProvider.overrideWithValue(FakeKeyDerivation()),
        backgroundWorkerProvider.overrideWithValue(const InlineWorker()),
        clockProvider.overrideWithValue(vault.clock),
        systemClipboardProvider.overrideWithValue(FakeClipboard()),
        biometricAuthenticatorProvider.overrideWithValue(
          FakeBiometricAuthenticator(supported: false),
        ),
        biometricKeyVaultProvider.overrideWith(
          (ref) => SecureStorageKeyVault(
            storage: vault.storage,
            authenticator: ref.watch(biometricAuthenticatorProvider),
          ),
        ),
        autofillBridgeProvider.overrideWithValue(FakeAutofillBridge()),
        fillSessionBridgeProvider.overrideWithValue(FakeFillSessionBridge()),
        appVersionProvider.overrideWith((ref) async => '1.14.0'),
        ...overrides,
      ],
    );
    return vault;
  }

  Future<void> unlock() async {
    container.listen(sessionProvider, (_, __) {});
    await container.read(sessionProvider.notifier).unlock(password);
    container.listen(vaultEntriesProvider, (_, __) {});
    await container.read(vaultEntriesProvider.future);
  }

  List<VaultEntry> get entries =>
      container.read(vaultEntriesProvider).requireValue;

  /// What the vault file holds now, decrypted.
  Future<List<VaultEntry>> onDisk() async {
    final repository = container.read(vaultRepositoryProvider);
    return repository.open(
      await repository.readPayload(),
      container.read(sessionProvider.notifier).vaultKey,
    );
  }
}
