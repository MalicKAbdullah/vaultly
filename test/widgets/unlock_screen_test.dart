import 'package:core_crypto/core_crypto.dart';
import 'package:core_lock/core_lock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/core/interfaces/biometric_key_vault.dart';
import 'package:vaultkey/src/core/storage_keys.dart';
import 'package:vaultkey/src/features/auth/providers/auth_providers.dart';
import 'package:vaultkey/src/features/auth/screens/unlock_screen.dart';
import 'package:vaultkey/src/features/auth/services/biometric_service.dart';
import 'package:vaultkey/src/features/auth/services/master_auth_service.dart';

import '../fakes/fakes.dart';

void main() {
  const password = 'correct horse';
  late FakeSecureStorage storage;
  late InMemoryFileStore fileStore;
  late FixedClock clock;
  late MasterAuthService auth;

  setUp(() async {
    storage = FakeSecureStorage();
    fileStore = InMemoryFileStore();
    clock = FixedClock(DateTime(2026, 7, 5, 12));
    auth = MasterAuthService(
      storage: storage,
      keyDerivation: FakeKeyDerivation(),
      cipher: const CipherService(),
      fileStore: fileStore,
      clock: clock,
    );
    await auth.setup(password);
  });

  Future<void> pumpUnlock(
    WidgetTester tester, {
    FakeBiometricAuthenticator? biometrics,
    AutofillFillRequest? fillRequest,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureStorageProvider.overrideWithValue(storage),
          fileStoreProvider.overrideWithValue(fileStore),
          keyDerivationProvider.overrideWithValue(FakeKeyDerivation()),
          clockProvider.overrideWithValue(clock),
          systemClipboardProvider.overrideWithValue(FakeClipboard()),
          autofillBridgeProvider
              .overrideWithValue(FakeAutofillBridge(request: fillRequest)),
          biometricAuthenticatorProvider.overrideWithValue(
            biometrics ?? FakeBiometricAuthenticator(supported: false),
          ),
        ],
        child: const MaterialApp(home: UnlockScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool passwordHasFocus(WidgetTester tester) => tester
      .widget<TextField>(find.byType(TextField).first)
      .focusNode!
      .hasFocus;

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(UnlockScreen)));

  testWidgets('wrong password shows a friendly error and stays locked',
      (tester) async {
    await pumpUnlock(tester);

    await tester.enterText(find.byType(TextField).first, 'not the password');
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();

    expect(find.text('That password is not right.'), findsOneWidget);
    expect(containerOf(tester).read(sessionProvider), AuthStatus.locked);
  });

  testWidgets('correct password unlocks the session', (tester) async {
    await pumpUnlock(tester);

    await tester.enterText(find.byType(TextField).first, password);
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();

    expect(containerOf(tester).read(sessionProvider), AuthStatus.unlocked);
  });

  testWidgets('without biometrics there is no button and the field has focus',
      (tester) async {
    await pumpUnlock(tester);
    expect(find.byType(LockBiometricButton), findsNothing);
    expect(passwordHasFocus(tester), isTrue);
  });

  /// Enables biometric unlock by wrapping the real derived key in storage,
  /// returning the scripted authenticator the screen will drive.
  Future<FakeBiometricAuthenticator> enableBiometrics({
    bool result = true,
    bool supported = true,
  }) async {
    final setup = await auth.unlock(password) as UnlockSuccess;
    final biometrics = FakeBiometricAuthenticator(supported: supported);
    await BiometricUnlockService(
      storage: storage,
      authenticator: biometrics,
      vault: SecureStorageKeyVault(storage: storage, authenticator: biometrics),
    ).enable(setup.key);
    return biometrics..result = result;
  }

  testWidgets('biometric button is shown whenever biometrics are enabled',
      (tester) async {
    // Prompt fails so the auto-trigger cannot unlock and hide the screen.
    final biometrics = await enableBiometrics(result: false);
    await pumpUnlock(tester, biometrics: biometrics);
    expect(find.byType(LockBiometricButton), findsOneWidget);
    expect(passwordHasFocus(tester), isFalse);
    expect(containerOf(tester).read(sessionProvider), AuthStatus.locked);
  });

  testWidgets('the prompt auto-triggers and unlocks on entering the screen',
      (tester) async {
    final biometrics = await enableBiometrics();
    await pumpUnlock(tester, biometrics: biometrics);
    // No tap: the prompt fired automatically and unlocked the session.
    expect(containerOf(tester).read(sessionProvider), AuthStatus.unlocked);
  });

  testWidgets(
      'a fill that chose the master password is not asked for a fingerprint',
      (tester) async {
    final biometrics = await enableBiometrics();
    var prompts = 0;
    biometrics.onPrompt = () => prompts++;
    await pumpUnlock(
      tester,
      biometrics: biometrics,
      fillRequest: const AutofillFillRequest(targetLabel: 'shop.test'),
    );
    expect(prompts, 0);
    expect(passwordHasFocus(tester), isTrue);
  });

  testWidgets('once the fingerprint matches, only the wrapped key is read',
      (tester) async {
    final biometrics = await enableBiometrics();
    late int readsAtPrompt;
    biometrics.onPrompt = () => readsAtPrompt = storage.reads.length;
    await pumpUnlock(tester, biometrics: biometrics);

    expect(containerOf(tester).read(sessionProvider), AuthStatus.unlocked);
    final afterPrompt = storage.reads.sublist(readsAtPrompt);
    expect(afterPrompt, contains(VaultKeyKeys.biometricKey));
    expect(afterPrompt, isNot(contains(VaultKeyKeys.salt)));
    // The enabled flag is read once to offer the prompt, not again inside it.
    expect(
      storage.reads.where((k) => k == VaultKeyKeys.biometricEnabled),
      hasLength(1),
    );
  });

  testWidgets('the button retries after the auto-prompt fails', (tester) async {
    final biometrics = await enableBiometrics(result: false);
    await pumpUnlock(tester, biometrics: biometrics);
    expect(containerOf(tester).read(sessionProvider), AuthStatus.locked);
    expect(find.byType(LockBiometricButton), findsOneWidget);

    // The retry succeeds this time.
    biometrics.result = true;
    await tester.tap(find.byType(LockBiometricButton));
    await tester.pumpAndSettle();
    expect(containerOf(tester).read(sessionProvider), AuthStatus.unlocked);
  });

  testWidgets('master password still works when biometrics are enabled',
      (tester) async {
    final biometrics = await enableBiometrics(result: false);
    await pumpUnlock(tester, biometrics: biometrics);

    await tester.enterText(find.byType(TextField).first, password);
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(containerOf(tester).read(sessionProvider), AuthStatus.unlocked);
  });

  testWidgets(
      'hides the button and focuses the field when enabled but '
      'unsupported', (tester) async {
    final biometrics = await enableBiometrics(supported: false);
    await pumpUnlock(tester, biometrics: biometrics);
    expect(find.byType(LockBiometricButton), findsNothing);
    // Never auto-unlocks on unsupported hardware; password remains.
    expect(
      containerOf(tester).read(sessionProvider),
      isNot(AuthStatus.unlocked),
    );
    expect(find.byType(TextField), findsOneWidget);
    expect(passwordHasFocus(tester), isTrue);
  });

  testWidgets('a persisted cooldown disables the unlock button',
      (tester) async {
    for (var i = 0; i < 5; i++) {
      await auth.unlock('wrong attempt $i');
    }
    // Pump without settling: pumpAndSettle would fast-forward through the
    // whole countdown.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureStorageProvider.overrideWithValue(storage),
          fileStoreProvider.overrideWithValue(fileStore),
          keyDerivationProvider.overrideWithValue(FakeKeyDerivation()),
          clockProvider.overrideWithValue(clock),
          systemClipboardProvider.overrideWithValue(FakeClipboard()),
          biometricAuthenticatorProvider.overrideWithValue(
            FakeBiometricAuthenticator(supported: false),
          ),
        ],
        child: const MaterialApp(home: UnlockScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // The cooldown notice is visible and Unlock is disabled.
    expect(find.textContaining('Too many attempts. Try again in '),
        findsOneWidget);

    await tester.enterText(find.byType(TextField).first, password);
    await tester.tap(find.text('Unlock'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      containerOf(tester).read(sessionProvider),
      isNot(AuthStatus.unlocked),
    );

    // Drain the countdown timer cleanly.
    await tester.pumpAndSettle(const Duration(seconds: 31));
  });
}
