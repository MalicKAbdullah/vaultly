import 'package:core_crypto/core_crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/interfaces/vault_file_store.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/core/router/app_router.dart';
import 'package:vaultkey/src/features/auth/screens/unlock_screen.dart';
import 'package:vaultkey/src/features/auth/services/master_auth_service.dart';
import 'package:vaultkey/src/features/autofill/screens/autofill_picker_screen.dart';
import 'package:vaultkey/src/features/totp/models/totp_config.dart';
import 'package:vaultkey/src/features/vault/data/vault_repository.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';

import '../fakes/fakes.dart';
import 'helpers.dart';

void main() {
  final entries = [
    makeEntry(
      id: 'gh',
      title: 'GitHub',
      username: 'octocat',
      password: 'gh-secret',
      url: 'github.com',
    ),
    makeEntry(
      id: 'bank',
      title: 'Bank of Dartland',
      username: 'jo@example.com',
      password: 'bank-secret',
      url: 'bank.example',
    ),
    makeEntry(
      id: 'gh-2fa',
      title: 'GitHub work',
      username: 'octo-work',
      password: 'gh-work',
      url: 'github.com',
      totp: const TotpConfig(
        secret: 'JBSWY3DPEHPK3PXP',
        algorithm: TotpAlgorithm.sha1,
        digits: 6,
        period: 30,
      ),
    ),
  ];

  const twoAccounts = AutofillPlan(
    ranked: ['gh', 'gh-2fa'],
    answerable: {'gh', 'gh-2fa', 'bank'},
  );

  group('AutofillPickerScreen', () {
    late FakeAutofillBridge bridge;

    Future<void> pumpPicker(
      WidgetTester tester, {
      AutofillFillRequest? request,
      AutofillPlan plan = twoAccounts,
    }) async {
      bridge = FakeAutofillBridge(
        request:
            request ?? const AutofillFillRequest(targetLabel: 'github.com'),
      )..planFor = (_) => plan;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            vaultEntriesProvider.overrideWith(() => FakeVaultNotifier(entries)),
            autofillBridgeProvider.overrideWithValue(bridge),
            secureStorageProvider.overrideWithValue(FakeSecureStorage()),
            systemClipboardProvider.overrideWithValue(FakeClipboard()),
            clockProvider.overrideWithValue(FixedClock(DateTime(2026, 7, 7))),
          ],
          child: const MaterialApp(home: AutofillPickerScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lists the entries that belong here, best first', (
      tester,
    ) async {
      await pumpPicker(tester);
      expect(find.text('GitHub'), findsOneWidget);
      expect(find.text('GitHub work'), findsOneWidget);
      expect(find.text('Bank of Dartland'), findsNothing);
      await tester.tap(find.text('GitHub'));
      await tester.pumpAndSettle();
      expect(bridge.completed!.entry.id, 'gh');
      expect(bridge.completed!.belongsHere, isTrue);
    });

    testWidgets('the only entry that belongs here fills without a tap', (
      tester,
    ) async {
      await pumpPicker(
        tester,
        plan: const AutofillPlan(fill: 'gh', answerable: {'gh', 'bank'}),
      );
      expect(bridge.completed!.entry.id, 'gh');
    });

    testWidgets('no match shows no entries, only the way to search', (
      tester,
    ) async {
      await pumpPicker(
        tester,
        request: const AutofillFillRequest(targetLabel: 'unknown.example'),
        plan: const AutofillPlan(answerable: {'gh', 'gh-2fa', 'bank'}),
      );
      expect(find.text('No login saved for unknown.example'), findsOneWidget);
      expect(find.text('GitHub'), findsNothing);
      expect(find.text('Bank of Dartland'), findsNothing);
    });

    testWidgets('an entry saved for another site asks before it fills', (
      tester,
    ) async {
      await pumpPicker(tester);
      await tester.enterText(find.byType(TextField), 'bank');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank of Dartland'));
      await tester.pumpAndSettle();
      expect(bridge.completed, isNull);
      expect(find.textContaining('saved for bank.example'), findsOneWidget);
      await tester.tap(find.text('Use once'));
      await tester.pumpAndSettle();
      expect(bridge.completed!.entry.id, 'bank');
      expect(bridge.completed!.belongsHere, isFalse);
    });

    testWidgets('searching finds only entries that can answer', (tester) async {
      await pumpPicker(
        tester,
        plan: const AutofillPlan(ranked: ['gh-2fa'], answerable: {'gh-2fa'}),
      );
      await tester.enterText(find.byType(TextField), 'github');
      await tester.pumpAndSettle();
      expect(find.text('GitHub work'), findsOneWidget);
      expect(find.text('GitHub'), findsNothing);
    });

    testWidgets('the close button abandons the fill request', (tester) async {
      await pumpPicker(tester);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(bridge.cancelled, isTrue);
      expect(bridge.completed, isNull);
    });
  });

  group('autofill launch flow (unlock → picker → fill)', () {
    const password = 'correct horse';

    testWidgets(
        'an autofill launch shows the unlock screen, then the picker, '
        'and filling returns the credentials', (tester) async {
      final storage = FakeSecureStorage();
      final fileStore = InMemoryFileStore();
      final clock = FixedClock(DateTime(2026, 7, 7, 9));
      final kdf = FakeKeyDerivation();
      const cipher = CipherService();

      // Seed a vault exactly as 1.x would have written it.
      final auth = MasterAuthService(
        storage: storage,
        keyDerivation: kdf,
        cipher: cipher,
        fileStore: fileStore,
        clock: clock,
      );
      final setup = await auth.setup(password);
      await VaultRepository(
        file: VaultFile(fileStore),
        cipher: cipher,
        worker: const InlineWorker(),
      ).save(entries, setup.key, setup.salt);

      final bridge = FakeAutofillBridge(
        request: const AutofillFillRequest(targetLabel: 'github.com'),
      )..planFor = (_) => twoAccounts;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(storage),
            fileStoreProvider.overrideWithValue(fileStore),
            backgroundWorkerProvider.overrideWithValue(const InlineWorker()),
            keyDerivationProvider.overrideWithValue(kdf),
            clockProvider.overrideWithValue(clock),
            systemClipboardProvider.overrideWithValue(FakeClipboard()),
            autofillBridgeProvider.overrideWithValue(bridge),
            biometricAuthenticatorProvider.overrideWithValue(
              FakeBiometricAuthenticator(supported: false),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) => MaterialApp.router(
              routerConfig: ref.watch(appRouterProvider),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Locked first: the vault never opens without the master password.
      expect(find.byType(UnlockScreen), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, password);
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();

      // Unlocking during an autofill launch lands on the picker, not the
      // vault, pre-filtered to the requesting site.
      expect(find.byType(AutofillPickerScreen), findsOneWidget);
      expect(find.text('GitHub'), findsOneWidget);
      expect(find.text('Bank of Dartland'), findsNothing);

      await tester.tap(find.text('GitHub'));
      await tester.pumpAndSettle();

      expect(bridge.completed, isNotNull);
      expect(bridge.completed!.entry.id, 'gh');
    });
  });
}
