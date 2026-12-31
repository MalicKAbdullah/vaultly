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

  Future<void> submit(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'the fifth wrong password starts a countdown, after which the right '
      'one works', (tester) async {
    await pumpUnlock(tester);

    for (var i = 0; i < 4; i++) {
      await submit(tester, 'wrong $i');
    }
    expect(find.textContaining('Too many attempts'), findsNothing);
    await submit(tester, 'wrong 4');
    expect(find.textContaining('Too many attempts'), findsOneWidget);

    await submit(tester, password);
    expect(containerOf(tester).read(sessionProvider), AuthStatus.locked);

    clock.advance(const Duration(seconds: 31));
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.textContaining('Too many attempts'), findsNothing);

    await submit(tester, password);
    expect(containerOf(tester).read(sessionProvider), AuthStatus.unlocked);
  });

  testWidgets('a cool-down holds the fingerprint back too', (tester) async {
    final biometrics = await enableBiometrics();
    var prompts = 0;
    biometrics.onPrompt = () => prompts++;
    for (var i = 0; i < 5; i++) {
      await auth.unlock('wrong attempt $i');
    }

    await pumpUnlock(tester, biometrics: biometrics);
    await tester.tap(find.byType(LockBiometricButton));
    await tester.pump();

    expect(prompts, 0);
    expect(containerOf(tester).read(sessionProvider), AuthStatus.locked);
    await tester.pumpAndSettle(const Duration(seconds: 31));
  });

  testWidgets('refused fingerprints do not use up password attempts',
      (tester) async {
    final biometrics = await enableBiometrics(result: false);
    await pumpUnlock(tester, biometrics: biometrics);

    for (var i = 0; i < 8; i++) {
      await tester.tap(find.byType(LockBiometricButton));
      await tester.pumpAndSettle();
    }

    expect(find.textContaining('Too many attempts'), findsNothing);
    expect(find.text('That password is not right.'), findsNothing);
    await submit(tester, password);
    expect(containerOf(tester).read(sessionProvider), AuthStatus.unlocked);
  });

  group('forgot password', () {
    Future<void> openRecovery(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpUnlock(tester);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
    }

    Future<void> reset(
      WidgetTester tester, {
      required String key,
      required String next,
      String? confirm,
    }) async {
      await tester.enterText(find.byType(TextField).at(0), key);
      await tester.enterText(find.byType(TextField).at(1), next);
      await tester.enterText(find.byType(TextField).at(2), confirm ?? next);
      await tester.tap(find.text('Reset and unlock'));
      await tester.pump();
    }

    /// The recovery key is stretched by real Argon2id on another isolate,
    /// which only reports back while the real event loop runs.
    Future<void> waitFor(WidgetTester tester, bool Function() done) async {
      while (!done()) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('without a recovery key it says so and offers no reset',
        (tester) async {
      await openRecovery(tester);

      expect(find.textContaining('No recovery key was set up'), findsOneWidget);
      expect(find.text('Reset and unlock'), findsNothing);
      await tester.tap(find.text('Back to unlock'));
      await tester.pumpAndSettle();
      expect(find.text('Unlock'), findsOneWidget);
    });

    group('with a recovery key', () {
      late String key;

      setUp(() async {
        final unlocked = await auth.unlock(password) as UnlockSuccess;
        key = await auth.createRecoveryKey(unlocked.key);
      });

      testWidgets('a mistake in the form keeps the old password',
          (tester) async {
        await openRecovery(tester);

        await reset(tester, key: 'ABCD', next: 'new password 1');
        expect(find.textContaining('A recovery key has'), findsOneWidget);

        await reset(tester, key: key, next: 'short');
        expect(find.textContaining('Use at least'), findsOneWidget);

        await reset(
          tester,
          key: key,
          next: 'new password 1',
          confirm: 'new password 2',
        );
        expect(find.text('The passwords do not match.'), findsOneWidget);

        expect(containerOf(tester).read(sessionProvider), AuthStatus.locked);
        expect(await auth.unlock(password), isA<UnlockSuccess>());
      });

      testWidgets('a wrong recovery key is refused', (tester) async {
        final wrong = '${key.startsWith('A') ? 'B' : 'A'}${key.substring(1)}';
        await openRecovery(tester);

        await reset(tester, key: wrong, next: 'new password 1');
        await waitFor(
          tester,
          () => find
              .text('That recovery key is not right.')
              .evaluate()
              .isNotEmpty,
        );

        expect(find.text('That recovery key is not right.'), findsOneWidget);
        expect(containerOf(tester).read(sessionProvider), AuthStatus.locked);
        expect(await auth.unlock(password), isA<UnlockSuccess>());
      });

      testWidgets(
          'the right key unlocks, and only the new password works from then on',
          (tester) async {
        await openRecovery(tester);

        await reset(tester, key: key, next: 'new password 1');
        final container = containerOf(tester);
        await waitFor(
          tester,
          () => container.read(sessionProvider) == AuthStatus.unlocked,
        );

        expect(await auth.unlock(password), isA<UnlockWrongPassword>());
        expect(await auth.unlock('new password 1'), isA<UnlockSuccess>());
      });
    });
  });
}
