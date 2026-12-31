import 'package:core_theme/core_theme.dart';
import 'package:core_update/core_update.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaultkey/src/core/appearance_provider.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/features/settings/screens/settings_screen.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';

import '../fakes/fakes.dart';
import 'helpers.dart';

/// Run plain, and with `--dart-define=OFFLYNE_STORE=fdroid`.
void main() {
  testWidgets("Settings opens What's new, above the update check",
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 4000);
    addTearDown(tester.view.reset);
    final appearance = await AppearanceController.load();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vaultEntriesProvider.overrideWith(() => FakeVaultNotifier([])),
          secureStorageProvider.overrideWithValue(FakeSecureStorage()),
          fileStoreProvider.overrideWithValue(InMemoryFileStore()),
          clockProvider.overrideWithValue(FixedClock(DateTime(2026, 7, 5))),
          backupFolderProvider.overrideWithValue(FakeBackupFolder()),
          autofillBridgeProvider.overrideWithValue(FakeAutofillBridge()),
          biometricAuthenticatorProvider.overrideWithValue(
            FakeBiometricAuthenticator(),
          ),
          appearanceProvider.overrideWithValue(appearance),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final row = find.text("What's new");
    expect(find.text('Changes in each version'), findsOneWidget);
    if (!storeBuild) {
      expect(
        tester.getTopLeft(row).dy,
        lessThan(tester.getTopLeft(find.text('Check on open')).dy),
      );
    }

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(WhatsNewScreen), findsOneWidget);
    expect(find.text('Version 1.14.0'), findsOneWidget);
    expect(find.text('Never offer here'), findsOneWidget);
  });
}
