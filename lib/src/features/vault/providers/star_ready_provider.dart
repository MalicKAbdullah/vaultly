import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/features/autofill/providers/autofill_providers.dart';
import 'package:vaultkey/src/features/backup/providers/backup_providers.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';

/// Whether Vaultly is doing its job and nothing needs attention: autofill is
/// on and every installed Chrome uses it, the vault holds passwords, the last
/// scheduled backup did not fail and no update banner shows. False while any of
/// that is still being read.
final starReadyProvider = Provider.autoDispose<bool>((ref) {
  final autofill = ref.watch(autofillStatusProvider);
  final passwords = ref.watch(vaultTallyProvider).withPassword;
  final backup = ref.watch(autoBackupControllerProvider);
  final backupWarning = ref.watch(backupBannerProvider);
  final update = ref.watch(updateCheckProvider);
  final updateDismissed = ref.watch(updateDismissedProvider);
  final status = autofill.valueOrNull;
  // A value being read again may be out of date.
  return !autofill.isLoading &&
      status != null &&
      status.enabled &&
      status.browsersToSetUp.isEmpty &&
      passwords > 0 &&
      backup.hasValue &&
      backupWarning == null &&
      // While the check is still out, its banner may yet take the place.
      !update.isLoading &&
      (update.valueOrNull == null || updateDismissed);
});
