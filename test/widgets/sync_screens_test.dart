import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:vaultkey/src/core/storage_keys.dart';
import 'package:vaultkey/src/features/sync/crypto/frame_channel.dart';
import 'package:vaultkey/src/features/sync/crypto/pairing.dart';
import 'package:vaultkey/src/features/sync/crypto/sync_crypto.dart';
import 'package:vaultkey/src/features/sync/screens/pair_device_screen.dart';
import 'package:vaultkey/src/features/sync/screens/sync_screen.dart';
import 'package:vaultkey/src/features/sync/services/sync_ledger.dart';
import 'package:vaultkey/src/features/sync/services/sync_network.dart';

import '../fakes/fake_nsd.dart';
import '../fakes/unlocked_vault.dart';

void main() {
  late FakeNsd nsd;
  late UnlockedVault vault;
  late SyncLedger ledger;

  setUp(() async {
    nsd = FakeNsd()..install();
    vault = await UnlockedVault.create([]);
    vault.storage.store[VaultKeyKeys.syncDevice] =
        jsonEncode({'id': 'phone-0001', 'name': 'My phone'});
    ledger = SyncLedger(
      storage: vault.storage,
      newDeviceId: () => 'phone-0001',
      defaultDeviceName: 'Phone',
    );
  });

  tearDown(() => nsd.uninstall());

  /// The other device talks over real sockets, which only move while the
  /// real event loop runs.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    final patience = Stopwatch()..start();
    while (!done()) {
      if (patience.elapsed > const Duration(seconds: 20)) {
        fail('Never happened. On screen: '
            '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data)}');
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await tester.pump();
    }
  }

  Future<void> waitForText(WidgetTester tester, String text) =>
      waitFor(tester, () => find.textContaining(text).evaluate().isNotEmpty);

  /// Lets a closed connection stop waiting for the other device to hang up.
  Future<void> hangUp(WidgetTester tester) =>
      tester.pump(FrameChannel.patience);

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(vault.container.dispose);
    await vault.unlock();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: vault.container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => screen),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  group('showing a code', () {
    /// What the other device's camera reads off the screen.
    Future<PairingInvite> shownInvite(WidgetTester tester) async {
      await waitForText(tester, 'This code works once');
      final panel = tester.widget(
        find.byWidgetPredicate((w) => '${w.runtimeType}' == '_QrPanel'),
      );
      // ignore: avoid_dynamic_calls
      return PairingInvite.parse((panel as dynamic).data as String);
    }

    /// The other device scanning the code and waiting at its six digits.
    Future<(FrameChannel, PairingResult)> join(
      WidgetTester tester,
      PairingInvite invite,
    ) async {
      (FrameChannel, PairingResult)? joined;
      () async {
        final channel = SyncNetwork.channelFor(
          await SyncNetwork.connect(['127.0.0.1'], invite.port),
        );
        joined = (
          channel,
          await Pairing.joinerHandshake(
            channel: channel,
            invite: invite,
            myId: 'tablet',
            myName: 'Tablet',
          ),
        );
      }();
      await waitFor(tester, () => joined != null);
      await waitForText(tester, 'Check the code');
      // Closing completes on the real event loop, so it is not awaited.
      addTearDown(() => unawaited(joined!.$1.close()));
      return joined!;
    }

    Future<bool?> Function() answer(
      (FrameChannel, PairingResult) joined, {
      required bool accepted,
    }) {
      bool? both;
      Pairing.exchangeConfirmation(
        channel: joined.$1,
        result: joined.$2,
        inviter: false,
        accepted: accepted,
      ).then((v) => both = v);
      return () async => both;
    }

    testWidgets('pairs once both people say the digits match', (tester) async {
      await open(tester, const PairDeviceScreen());
      final joined = await join(tester, await shownInvite(tester));
      final sas = joined.$2.sas;
      expect(
        find.text('${sas.substring(0, 3)} ${sas.substring(3)}'),
        findsOneWidget,
      );

      final theirs = answer(joined, accepted: true);
      await tester.tap(find.text('Codes match'));
      await waitForText(tester, 'Paired with Tablet.');
      await tester.pumpAndSettle();

      final peer = (await ledger.peers()).single;
      expect(peer.id, 'tablet');
      expect(peer.name, 'Tablet');
      expect(peer.key, joined.$2.syncKey);
      expect(peer.pairedAt, vault.clock.now());
      expect(await theirs(), isTrue);
      expect(find.byType(PairDeviceScreen), findsNothing);
      await hangUp(tester);
    });

    testWidgets('saves nothing when the other person says they differ',
        (tester) async {
      await open(tester, const PairDeviceScreen());
      final invite = await shownInvite(tester);
      final joined = await join(tester, invite);

      answer(joined, accepted: false);
      await tester.tap(find.text('Codes match'));
      await waitForText(tester, 'Not paired');

      expect(
        find.textContaining('The other device said the codes did not match'),
        findsOneWidget,
      );
      expect(await ledger.peers(), isEmpty);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      final next = await shownInvite(tester);
      expect(next.secret, isNot(invite.secret));
      await hangUp(tester);
    });

    testWidgets('saves nothing when this person says they differ',
        (tester) async {
      await open(tester, const PairDeviceScreen());
      final joined = await join(tester, await shownInvite(tester));
      final theirs = answer(joined, accepted: true);

      await tester.tap(find.text('They differ'));
      await waitForText(tester, 'Pairing cancelled. Nothing was saved.');

      expect(await ledger.peers(), isEmpty);
      bool? heard;
      await waitFor(tester, () {
        theirs().then((v) => heard = v);
        return heard != null;
      });
      expect(heard, isFalse);
      await hangUp(tester);
    });
  });

  group('scanning a code', () {
    Future<void> scan(WidgetTester tester, String text) async {
      tester
          .widget<ReaderWidget>(find.byType(ReaderWidget))
          .onScan!(Code(text: text, isValid: true));
      await tester.pump();
    }

    Future<void> openScanner(WidgetTester tester) async {
      await open(tester, const PairDeviceScreen());
      await waitForText(tester, 'This code works once');
      await tester.tap(find.text('Scan code'));
      await waitFor(
        tester,
        () => find.byType(ReaderWidget).evaluate().isNotEmpty,
      );
    }

    testWidgets('pairs with the device whose code was scanned', (tester) async {
      final server = (await tester.runAsync(
        () => ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      ))!;
      addTearDown(() => unawaited(server.close()));
      final keys = await SyncPrimitives.x25519.newKeyPair();
      final invite = PairingInvite(
        deviceId: 'tablet',
        deviceName: 'Tablet',
        publicKey: await SyncPrimitives.publicKeyOf(keys),
        secret: Uint8List.fromList(List.filled(32, 7)),
        hosts: const ['127.0.0.1'],
        port: server.port,
      );
      await openScanner(tester);
      PairingResult? theirs;
      FrameChannel? channel;
      server.first.then((socket) async {
        channel = SyncNetwork.channelFor(socket);
        theirs = await Pairing.inviterHandshake(
          channel: channel!,
          keyPair: keys,
          invite: invite,
        );
        await Pairing.exchangeConfirmation(
          channel: channel!,
          result: theirs!,
          inviter: true,
          accepted: true,
        );
      });

      await scan(tester, invite.toQr());
      await waitForText(tester, 'Check the code');
      await tester.tap(find.text('Codes match'));
      await waitForText(tester, 'Paired with Tablet.');
      await tester.pumpAndSettle();

      final peer = (await ledger.peers()).single;
      expect(peer.id, 'tablet');
      expect(peer.key, theirs!.syncKey);
      unawaited(channel!.close());
      await hangUp(tester);
    });

    testWidgets('ignores other QR codes and keeps scanning', (tester) async {
      await openScanner(tester);

      await scan(tester, 'https://example.com');

      expect(find.byType(ReaderWidget), findsOneWidget);
      expect(find.text('Not paired'), findsNothing);
    });

    testWidgets('says so when a pairing code is damaged', (tester) async {
      await openScanner(tester);

      await scan(tester, 'vaultly-pair://v1?d=tablet');
      await waitForText(tester, 'Not paired');

      expect(
        find.text('That is not a Vaultly pairing code.'),
        findsOneWidget,
      );
      expect(await ledger.peers(), isEmpty);
    });
  });

  group('sync screen', () {
    Future<void> openSync(WidgetTester tester) async {
      await ledger.savePeer(PairedDevice(
        id: 'tablet',
        name: 'Tablet',
        key: Uint8List(32),
        pairedAt: DateTime(2026, 6, 1),
      ));
      await open(tester, const SyncScreen());
      await waitForText(tester, 'Ready to sync');
    }

    testWidgets('lists paired devices and forgets one only when confirmed',
        (tester) async {
      await openSync(tester);
      expect(find.text('Tablet'), findsOneWidget);
      expect(find.text('Not synced yet'), findsOneWidget);
      expect(find.textContaining('This device: My phone'), findsOneWidget);

      await tester.tap(find.text('Unpair'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await ledger.peers(), hasLength(1));

      await tester.tap(find.text('Unpair'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Unpair').last);
      await tester.pumpAndSettle();

      expect(await ledger.peers(), isEmpty);
      expect(find.text('Tablet'), findsNothing);
      expect(find.textContaining('None yet'), findsOneWidget);
    });

    testWidgets('pairing another device asks who you are first',
        (tester) async {
      await openSync(tester);

      await tester.tap(find.text('Pair a device'));
      await tester.pumpAndSettle();

      expect(find.byType(PairDeviceScreen), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('leaving stops announcing this device', (tester) async {
      await openSync(tester);
      expect(nsd.announcedPort, isNotNull);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await waitFor(tester, () => nsd.announcedPort == null);

      expect(find.byType(SyncScreen), findsNothing);
    });
  });
}
