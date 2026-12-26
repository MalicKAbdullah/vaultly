import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/core/interfaces/entry_matching.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';

/// The fill request this launch should answer (null on a normal launch).
/// The router sends unlocked sessions to the picker while this is set.
final autofillRequestProvider =
    AsyncNotifierProvider<AutofillRequestNotifier, AutofillFillRequest?>(
  AutofillRequestNotifier.new,
);

final class AutofillRequestNotifier
    extends AsyncNotifier<AutofillFillRequest?> {
  @override
  Future<AutofillFillRequest?> build() =>
      ref.read(autofillBridgeProvider).pendingRequest();

  /// Fills the form with [entry]; Android closes Vaultly. [belongsHere]
  /// offers it on this page or app from now on.
  Future<void> complete(VaultEntry entry, {required bool belongsHere}) async {
    await ref
        .read(autofillBridgeProvider)
        .complete(entry, belongsHere: belongsHere);
    state = const AsyncData(null);
  }

  /// Abandons the fill request; Android closes Vaultly.
  Future<void> cancel() async {
    await ref.read(autofillBridgeProvider).cancel();
    state = const AsyncData(null);
  }
}

/// What Android decided about the pending request, given the open vault.
final autofillPlanProvider = FutureProvider.autoDispose<AutofillPlan>(
  (ref) async => ref
      .watch(autofillBridgeProvider)
      .plan(await ref.watch(vaultEntriesProvider.future)),
);

/// The entries that belong to a website or app, best first.
final entriesForPlaceProvider =
    FutureProvider.autoDispose.family<List<PlacedEntry>, LoginPlace>(
  (ref, place) async => ref
      .watch(entryMatchingProvider)
      .rank(await ref.watch(vaultEntriesProvider.future), place),
);

/// The login this launch was started to save (null on a normal launch).
/// The router sends unlocked sessions to the save screen while this is set.
final pendingSaveProvider =
    AsyncNotifierProvider<PendingSaveNotifier, CapturedLogin?>(
  PendingSaveNotifier.new,
);

final class PendingSaveNotifier extends AsyncNotifier<CapturedLogin?> {
  @override
  Future<CapturedLogin?> build() =>
      ref.read(autofillBridgeProvider).pendingSave();

  /// Closes Vaultly, back to the page, after [message]. [entryId] is the
  /// entry that holds the login now, when one does.
  ///
  /// The login stays the state while the window closes: without it the
  /// router would show the vault over the page the user is going back to.
  Future<void> finish({String? message, String? entryId}) => ref
      .read(autofillBridgeProvider)
      .finishSave(message: message, entryId: entryId);
}

/// Whether autofill is available on this device, whether Vaultly is the
/// active provider, and which browsers ignore that choice until they are
/// told too, package name to app name (drives the Settings card).
typedef AutofillStatus = ({
  bool supported,
  bool enabled,
  Map<String, String> browsersToSetUp,
});

final autofillStatusProvider =
    FutureProvider.autoDispose<AutofillStatus>((ref) async {
  final bridge = ref.watch(autofillBridgeProvider);
  final supported = await bridge.isSupported();
  final enabled = supported && await bridge.isEnabled();
  return (
    supported: supported,
    enabled: enabled,
    browsersToSetUp: enabled
        ? await bridge.browsersNotUsingAutofill()
        : const <String, String>{},
  );
});

/// The sites and apps Vaultly never offers on.
final neverOfferedProvider = FutureProvider.autoDispose<List<NeverOfferPlace>>(
  (ref) => ref.watch(autofillBridgeProvider).neverOffered(),
);

/// The installed apps a login can be saved for, package name to label.
final installedAppsProvider = FutureProvider.autoDispose<Map<String, String>>(
  (ref) => ref.watch(autofillBridgeProvider).installedApps(),
);
