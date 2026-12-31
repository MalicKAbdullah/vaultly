import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';
import 'package:vaultkey/src/features/vault/screens/entry_detail_screen.dart';

import '../fakes/fakes.dart';
import '../fakes/unlocked_vault.dart';

void main() {
  final entry = makeEntry(
    id: 'g',
    title: 'GitHub',
    username: 'ada',
    password: 'current-pw',
    urls: ['github.com', 'androidapp://com.example.git'],
    notes: 'recovery codes in the drawer',
    history: [
      PasswordHistoryEntry(
        password: 'earlier-pw',
        replacedAt: DateTime(2026, 5, 2),
      ),
    ],
  );
  late UnlockedVault vault;
  late FakeClipboard clipboard;
  late List<String> opened;
  late bool canOpen;

  Future<void> pumpDetail(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    clipboard = FakeClipboard();
    opened = [];
    canOpen = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        if (call.method == 'launch') {
          opened.add((call.arguments as Map)['url'] as String);
        }
        return canOpen;
      },
    );
    vault = await UnlockedVault.create(
      [entry],
      overrides: [systemClipboardProvider.overrideWith((_) => clipboard)],
    );
    addTearDown(vault.container.dispose);
    await vault.unlock();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: vault.container,
        child: const MaterialApp(home: EntryDetailScreen(entryId: 'g')),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Lets a copied secret expire so no timer outlives the test.
  Future<void> expire(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 31));

  testWidgets('the password is hidden until revealed and can be hidden again',
      (tester) async {
    await pumpDetail(tester);
    expect(find.text('current-pw'), findsNothing);

    await tester.tap(find.byTooltip('Reveal password'));
    await tester.pumpAndSettle();
    expect(find.text('current-pw'), findsOneWidget);

    await tester.tap(find.byTooltip('Hide password'));
    await tester.pumpAndSettle();
    expect(find.text('current-pw'), findsNothing);
  });

  testWidgets('a copied password leaves the clipboard after 30 seconds',
      (tester) async {
    await pumpDetail(tester);

    await tester.tap(find.byTooltip('Copy password'));
    await tester.pump();
    expect(clipboard.text, 'current-pw');

    await expire(tester);
    expect(clipboard.text, '');
  });

  testWidgets('username, website, app and notes copy what is shown',
      (tester) async {
    await pumpDetail(tester);

    for (final (button, copied) in [
      ('Copy username', 'ada'),
      ('Copy website', 'github.com'),
      ('Copy app', 'com.example.git'),
      ('Copy notes', 'recovery codes in the drawer'),
    ]) {
      await tester.tap(find.byTooltip(button));
      await tester.pump();
      expect(clipboard.text, copied, reason: button);
    }
    await expire(tester);
  });

  testWidgets('an earlier password can be read and copied back',
      (tester) async {
    await pumpDetail(tester);
    expect(find.text('earlier-pw'), findsNothing);
    expect(find.text('Used until 2 May 2026'), findsOneWidget);

    await tester.tap(find.byTooltip('Reveal'));
    await tester.pumpAndSettle();
    expect(find.text('earlier-pw'), findsOneWidget);

    await tester.tap(find.byTooltip('Copy old password'));
    await tester.pump();
    expect(clipboard.text, 'earlier-pw');
    await expire(tester);
    expect(clipboard.text, '');
  });

  testWidgets('a favourite is written to the vault', (tester) async {
    await pumpDetail(tester);

    await tester.tap(find.byTooltip('Add to favorites'));
    await tester.pumpAndSettle();
    expect((await vault.onDisk()).single.favorite, isTrue);

    await tester.tap(find.byTooltip('Remove from favorites'));
    await tester.pumpAndSettle();
    expect((await vault.onDisk()).single.favorite, isFalse);
  });

  testWidgets('a website opens over https, and a failure says so',
      (tester) async {
    await pumpDetail(tester);

    await tester.tap(find.byTooltip('Open website'));
    await tester.pumpAndSettle();
    expect(opened, ['https://github.com']);
    expect(find.text('Could not open that website.'), findsNothing);

    canOpen = false;
    await tester.tap(find.byTooltip('Open website'));
    await tester.pumpAndSettle();
    expect(find.text('Could not open that website.'), findsOneWidget);
  });

  testWidgets('deleting the entry while it is open empties the screen',
      (tester) async {
    await pumpDetail(tester);

    await vault.container.read(vaultEntriesProvider.notifier).replaceAll([]);
    await tester.pumpAndSettle();

    expect(find.text('GitHub'), findsNothing);
    expect(find.text('current-pw'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
