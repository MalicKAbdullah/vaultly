import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/features/autofill/providers/autofill_providers.dart';
import 'package:vaultkey/src/features/autofill/screens/save_login_screen.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';

import '../fakes/fakes.dart';
import 'helpers.dart';

void main() {
  late FakeFillSessionBridge session;
  setUp(() => session = FakeFillSessionBridge());

  Future<(FakeAutofillBridge, ProviderContainer)> pump(
    WidgetTester tester,
    CapturedLogin login,
    List seed, {
    bool writeFails = false,
  }) async {
    final bridge = FakeAutofillBridge()..save = login;
    final container = ProviderContainer(
      overrides: [
        autofillBridgeProvider.overrideWithValue(bridge),
        fillSessionBridgeProvider.overrideWithValue(session),
        entryMatchingProvider.overrideWithValue(FakeEntryMatching()),
        clockProvider.overrideWithValue(FixedClock(DateTime(2026, 7, 5))),
        vaultEntriesProvider.overrideWith(
          () => writeFails
              ? _FailingVaultNotifier([...seed.cast()])
              : FakeVaultNotifier([...seed.cast()]),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SaveLoginScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return (bridge, container);
  }

  testWidgets('a new login is saved and the screen closes', (tester) async {
    final (bridge, container) = await pump(
      tester,
      const CapturedLogin(
          sourceName: 'a.com', username: 'ada', password: 'pw', host: 'a.com'),
      const [],
    );
    expect(find.text('Save password to Vaultly?'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump();
    // Still pending while the window closes, so the router stays here.
    expect(container.read(pendingSaveProvider).valueOrNull, isNotNull);
    final saved = container.read(vaultEntriesProvider).requireValue.single;
    expect((saved.title, saved.username, saved.password, saved.urls.single),
        ('a.com', 'ada', 'pw', 'a.com'));
    expect(bridge.finishedSaves, ['Saved to Vaultly']);
    expect(bridge.linkedEntries, [saved.id]);
  });

  testWidgets('a page that never showed the account asks for it', (
    tester,
  ) async {
    final (_, container) = await pump(
      tester,
      const CapturedLogin(
          sourceName: 'a.com', username: '', password: 'pw', host: 'a.com'),
      const [],
    );
    await tester.enterText(find.byType(TextField), 'ada');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = container.read(vaultEntriesProvider).requireValue.single;
    expect(saved.username, 'ada');
  });

  testWidgets('a changed password updates the entry and keeps the old one', (
    tester,
  ) async {
    final entry = makeEntry(
      id: 'a',
      title: 'A',
      username: 'ada',
      password: 'old',
      url: 'a.com',
    );
    final (bridge, container) = await pump(
      tester,
      const CapturedLogin(
          sourceName: 'a.com', username: 'ada', password: 'new', host: 'a.com'),
      [entry],
    );
    expect(find.text('Update A?'), findsOneWidget);
    await tester.tap(find.text('Update'));
    await tester.pump();
    await tester.pump();
    final e = container.read(vaultEntriesProvider).requireValue.single;
    expect(e.password, 'new');
    expect(e.history.single.password, 'old');
    expect(bridge.finishedSaves, ['Password updated']);
  });

  testWidgets('a login that is already saved only offers Done', (tester) async {
    final entry = makeEntry(
      id: 'a',
      username: 'ada',
      password: 'same',
      url: 'a.com',
    );
    final (bridge, container) = await pump(
      tester,
      const CapturedLogin(
          sourceName: 'a.com',
          username: 'ada',
          password: 'same',
          host: 'a.com'),
      [entry],
    );
    expect(find.text('Already saved'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(bridge.finishedSaves, ['Already saved']);
    expect(container.read(vaultEntriesProvider).requireValue.length, 1);
  });

  testWidgets('Not now leaves the vault untouched', (tester) async {
    final (bridge, container) = await pump(
      tester,
      const CapturedLogin(
          sourceName: 'a.com', username: 'ada', password: 'pw', host: 'a.com'),
      const [],
    );
    await tester.tap(find.text('Not now'));
    await tester.pump();
    expect(bridge.finishedSaves, [null]);
    expect(container.read(vaultEntriesProvider).requireValue, isEmpty);
  });

  testWidgets('a fix sends the new password to that entry and ends', (
    tester,
  ) async {
    final ada = makeEntry(id: 'a', title: 'A', username: 'ada', url: 'a.com');
    final bob = makeEntry(id: 'b', title: 'B', username: 'bob', url: 'a.com');
    session.fixEntryId = 'b';
    final (_, container) = await pump(
      tester,
      const CapturedLogin(
        sourceName: 'a.com',
        username: '',
        password: 'new',
        host: 'a.com',
        fixEntryId: 'b',
      ),
      [ada, bob],
    );
    expect(find.text('Update B?'), findsOneWidget);
    await tester.tap(find.text('Update'));
    await tester.pump();
    await tester.pump();
    final entries = container.read(vaultEntriesProvider).requireValue;
    expect(entries.firstWhere((e) => e.id == 'b').password, 'new');
    expect(entries.firstWhere((e) => e.id == 'a').password, ada.password);
    expect(session.fixEntryId, isNull);
  });

  testWidgets('a login without a fix on two accounts is saved as new', (
    tester,
  ) async {
    final ada = makeEntry(id: 'a', title: 'A', username: 'ada', url: 'a.com');
    final bob = makeEntry(id: 'b', title: 'B', username: 'bob', url: 'a.com');
    await pump(
      tester,
      const CapturedLogin(
          sourceName: 'a.com', username: '', password: 'new', host: 'a.com'),
      [ada, bob],
    );
    expect(find.text('Save password to Vaultly?'), findsOneWidget);
  });

  testWidgets('a failed write says so and leaves the screen usable', (
    tester,
  ) async {
    final (bridge, _) = await pump(
      tester,
      const CapturedLogin(
        sourceName: 'a.com',
        username: 'ada',
        password: 'pw',
        host: 'a.com',
      ),
      [],
      writeFails: true,
    );
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Not saved'), findsOneWidget);
    expect(bridge.finishedSaves, isEmpty);
    await tester.tap(find.text('Not now').last);
    await tester.pump();
    expect(bridge.finishedSaves, [null]);
  });
}

final class _FailingVaultNotifier extends FakeVaultNotifier {
  _FailingVaultNotifier(super.seed);

  @override
  Future<void> commit(List<VaultEntry> entries) async =>
      throw const FileSystemException('disk full');
}
