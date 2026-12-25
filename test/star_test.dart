import 'package:core_star/core_star.dart';
import 'package:core_theme/core_theme.dart';
import 'package:core_update/core_update.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaultkey/src/core/appearance_provider.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/features/backup/providers/backup_providers.dart';
import 'package:vaultkey/src/features/settings/screens/settings_screen.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';
import 'package:vaultkey/src/features/vault/providers/star_ready_provider.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';
import 'package:vaultkey/src/features/vault/screens/vault_list_screen.dart';

import 'fakes/fakes.dart';
import 'widgets/helpers.dart';

const _title = 'Vaultly is free, with no ads or tracking.';

class _Updates implements IUpdateService {
  _Updates(this.result);
  final UpdateCheck result;
  @override
  Future<UpdateCheck> check() async => result;
  @override
  Future<bool> openDownload(UpdateInfo info) async => true;
}

class _MemoryStarStore implements StarStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
}

const _update = UpdateAvailable(
  UpdateInfo(
    version: '9.9.9',
    notes: '',
    downloadUrl: 'https://example.test/app.apk',
    releaseUrl: 'https://example.test/release',
  ),
);

void main() {
  late FakeAutofillBridge bridge;
  late List<Uri> opened;
  late UpdateCheck update;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    bridge = FakeAutofillBridge(enabled: true);
    opened = [];
    update = const UpToDate();
  });

  Future<ProviderContainer> start(
    WidgetTester tester, {
    List<VaultEntry>? entries,
    Widget home = const VaultListScreen(),
    List<Override> extra = const [],
  }) async {
    // Wide because the test font draws every glyph a full em wide, and tall so
    // that every row is built.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 4000);
    addTearDown(tester.view.reset);
    final appearance = await AppearanceController.load();
    final container = ProviderContainer(
      overrides: [
        vaultEntriesProvider.overrideWith(
          () => FakeVaultNotifier(entries ?? [makeEntry()]),
        ),
        secureStorageProvider.overrideWithValue(FakeSecureStorage()),
        fileStoreProvider.overrideWithValue(InMemoryFileStore()),
        backgroundWorkerProvider.overrideWithValue(const InlineWorker()),
        clockProvider.overrideWithValue(FixedClock(DateTime(2026, 7, 5))),
        backupFolderProvider.overrideWithValue(FakeBackupFolder()),
        autofillBridgeProvider.overrideWithValue(bridge),
        fillSessionBridgeProvider.overrideWithValue(FakeFillSessionBridge()),
        biometricAuthenticatorProvider.overrideWithValue(
          FakeBiometricAuthenticator(),
        ),
        appearanceProvider.overrideWithValue(appearance),
        updateServiceProvider.overrideWithValue(_Updates(update)),
        starPromptProvider.overrideWith(
          (ref) => StarPrompt(
            const StarProject(
              appName: 'Vaultly',
              owner: 'MalicKAbdullah',
              repo: 'vaultly',
            ),
            store: _MemoryStarStore(),
            installTime: () async => DateTime(2000),
            launch: (link) async {
              opened.add(link);
              return true;
            },
          ),
        ),
        ...extra,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: home),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  void expectCard(ProviderContainer container, {required bool shown}) {
    expect(container.read(starReadyProvider), shown);
    expect(find.text(_title), shown ? findsOneWidget : findsNothing);
  }

  group('ready for the star card', () {
    testWidgets('with autofill on and a password saved', (tester) async {
      expectCard(await start(tester), shown: true);
    });

    testWidgets('not with autofill off', (tester) async {
      bridge.enabled = false;
      expectCard(await start(tester), shown: false);
    });

    testWidgets('not while Chrome is not using Vaultly', (tester) async {
      bridge.browsers = {'com.android.chrome': 'Chrome'};
      expectCard(await start(tester), shown: false);
    });

    testWidgets('not with no password saved', (tester) async {
      expectCard(await start(tester, entries: []), shown: false);
    });

    testWidgets('not beside the backup warning', (tester) async {
      final container = await start(
        tester,
        extra: [backupBannerProvider.overrideWithValue('Backup failed')],
      );
      expectCard(container, shown: false);
    });

    testWidgets('once Chrome is set up and the app resumes', (tester) async {
      bridge.browsers = {'com.android.chrome': 'Chrome'};
      final container = await start(tester);
      bridge.browsers = const {};
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expectCard(container, shown: true);
    });

    testWidgets('not while searching', (tester) async {
      await start(tester);
      await tester.enterText(find.byType(TextField).first, 'exa');
      await tester.pumpAndSettle();
      expect(find.text(_title), findsNothing);
    });

    testWidgets('not beside the update banner', (tester) async {
      update = _update;
      await start(tester);
      // The test font draws every glyph a full em wide, which can overflow the
      // shared banner's button row.
      tester.takeException();
      // A store build has no banner to yield to.
      expect(find.text(_title), storeBuild ? findsOneWidget : findsNothing);
      if (!storeBuild) {
        await tester.tap(find.text('Remind later'));
        await tester.pumpAndSettle();
        expect(find.text(_title), findsOneWidget);
      }
    });
  });

  testWidgets('Settings has the row, opening this repository', (tester) async {
    await start(tester, home: const SettingsScreen());
    await tester.tap(find.text('Star on GitHub'));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://github.com/MalicKAbdullah/vaultly')]);
  });
}
