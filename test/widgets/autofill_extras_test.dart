import 'package:core_crypto/core_crypto.dart';
import 'package:core_theme/core_theme.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/core/router/app_router.dart';
import 'package:vaultkey/src/features/auth/services/master_auth_service.dart';
import 'package:vaultkey/src/features/autofill/screens/autofill_picker_screen.dart';
import 'package:vaultkey/src/features/autofill/screens/new_password_screen.dart';
import 'package:vaultkey/src/features/generator/providers/generator_providers.dart';
import 'package:vaultkey/src/features/generator/widgets/generator_panel.dart';
import 'package:vaultkey/src/features/settings/widgets/autofill_section.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';
import 'package:vaultkey/src/features/vault/screens/entry_editor_screen.dart';
import 'package:vaultkey/src/features/vault/widgets/detail_action_buttons.dart';

import '../fakes/fakes.dart';
import 'helpers.dart';

void main() {
  testWidgets(
      'a sign-up opens the generator without unlocking, and hands the '
      'password back', (tester) async {
    final storage = FakeSecureStorage();
    final fileStore = InMemoryFileStore();
    final clock = FixedClock(DateTime(2026, 7, 7));
    // A vault exists and is locked.
    await MasterAuthService(
      storage: storage,
      keyDerivation: FakeKeyDerivation(),
      cipher: const CipherService(),
      fileStore: fileStore,
      clock: clock,
    ).setup('correct horse');
    final bridge = FakeAutofillBridge(
      request: const AutofillFillRequest(
        targetLabel: 'shop.example',
        newPassword: true,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureStorageProvider.overrideWithValue(storage),
          fileStoreProvider.overrideWithValue(fileStore),
          keyDerivationProvider.overrideWithValue(FakeKeyDerivation()),
          backgroundWorkerProvider.overrideWithValue(const InlineWorker()),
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

    expect(find.byType(NewPasswordScreen), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Use this password'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Use this password'));
    await tester.pumpAndSettle();

    expect(bridge.usedPassword, hasLength(20));
  });

  testWidgets('the generator keeps its settings for the next time',
      (tester) async {
    final storage = FakeSecureStorage();
    Future<ProviderContainer> show() async {
      final container = ProviderContainer(
        overrides: [secureStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          key: UniqueKey(),
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: GeneratorPanel()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    await show();
    await tester.ensureVisible(find.text('Symbols'));
    await tester.tap(find.text('Symbols'));
    await tester.pumpAndSettle();

    final next = await show();
    expect(next.read(generatorOptionsProvider).requireValue.symbols, isFalse);
  });

  testWidgets('the picker can stop offering on this site', (tester) async {
    final bridge = FakeAutofillBridge(
      request: const AutofillFillRequest(targetLabel: 'shop.example'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vaultEntriesProvider.overrideWith(() => FakeVaultNotifier([])),
          autofillBridgeProvider.overrideWithValue(bridge),
        ],
        child: const MaterialApp(home: AutofillPickerScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Never offer here'));

    expect(bridge.neverOfferedHere, isTrue);
  });

  testWidgets('Settings lists the never-offer places and takes one back',
      (tester) async {
    final bridge = FakeAutofillBridge(enabled: true)
      ..places = [
        const NeverOfferPlace(key: 'web:shop.example', host: 'shop.example'),
        const NeverOfferPlace(key: 'app:com.example.bank', app: 'Bank'),
      ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [autofillBridgeProvider.overrideWithValue(bridge)],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: AutofillSection())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Never offer on'), findsOneWidget);
    expect(find.text('Bank'), findsOneWidget);

    await tester.ensureVisible(find.byTooltip('Offer on shop.example again'));
    await tester.tap(find.byTooltip('Offer on shop.example again'));
    await tester.pumpAndSettle();

    expect(find.text('shop.example'), findsNothing);
    expect(bridge.places.single.label, 'Bank');
  });

  testWidgets('the editor adds websites and apps and keeps their order',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bridge = FakeAutofillBridge()
      ..apps = const {'com.example.shop': 'Shop'};
    final container = ProviderContainer(
      overrides: [
        vaultEntriesProvider.overrideWith(
          () => FakeVaultNotifier([makeEntry(id: 'e', url: 'shop.example')]),
        ),
        autofillBridgeProvider.overrideWithValue(bridge),
        secureStorageProvider.overrideWithValue(FakeSecureStorage()),
        clockProvider.overrideWithValue(FixedClock(DateTime(2026, 7, 7))),
      ],
    );
    addTearDown(container.dispose);
    await container.read(vaultEntriesProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: EntryEditorScreen(entryId: 'e')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Vaultly 1.14.0'), findsNothing);

    await tester.tap(find.text('Add app'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shop'));
    await tester.pumpAndSettle();

    expect(find.text('Shop'), findsOneWidget);
    expect(find.textContaining('Vaultly 1.14.0'), findsOneWidget);
    await tester.tap(find.text('Add website'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove website').last);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove website'), findsOneWidget);
  });

  testWidgets('no action label is cut off at any width or text size',
      (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (var width = 320.0; width <= 640; width += 8) {
      for (final scale in [1.0, 1.15, 1.3]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(Brightness.light, accent: AppAccents.vaultly),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(AppSpacing.gutter),
                child: DetailActionButtons(
                  children: [
                    VaultButton(
                      label: 'Sign in',
                      icon: Icons.login_rounded,
                      onPressed: () {},
                    ),
                    VaultButton(
                      label: 'Copy password',
                      icon: Icons.copy_rounded,
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // A label that alone is wider than the screen has nowhere to go.
        final label = tester.renderObject<RenderParagraph>(
          find.text('Copy password'),
        );
        final room = width - 2 * AppSpacing.gutter - 2 * AppSpacing.lg - 26;
        if (label.getMaxIntrinsicWidth(double.infinity) <= room) {
          expect(label.didExceedMaxLines, isFalse, reason: '$width x$scale');
          expect(
            label.size.width,
            greaterThanOrEqualTo(
              label.getMaxIntrinsicWidth(double.infinity) - 0.5,
            ),
            reason: '$width x$scale',
          );
        }
      }
    }
  });
}
