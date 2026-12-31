import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/storage_keys.dart';
import 'package:vaultkey/src/features/auth/providers/auth_providers.dart';
import 'package:vaultkey/src/features/sync/crypto/sync_crypto.dart';
import 'package:vaultkey/src/features/sync/providers/sync_providers.dart';
import 'package:vaultkey/src/features/sync/services/sync_exchange.dart';
import 'package:vaultkey/src/features/sync/services/sync_ledger.dart';
import 'package:vaultkey/src/features/sync/services/sync_merge.dart';
import 'package:vaultkey/src/features/sync/services/sync_network.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

import '../fakes/fake_nsd.dart';
import '../fakes/fakes.dart';
import '../fakes/unlocked_vault.dart';

// This phone has the smaller id, so it connects as soon as the tablet
// appears.
const _me = 'aaaa-phone';
const _tablet = 'zzzz-tablet';
final _key = Uint8List.fromList(List.generate(32, (i) => i));

VaultEntry _entry(String id, String password, int day) => makeEntry(
      id: id,
      title: id,
      password: password,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 6, day),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeNsd nsd;
  late UnlockedVault vault;
  late SyncLedger ledger;

  setUp(() async {
    nsd = FakeNsd()..install();
    vault = await UnlockedVault.create([
      _entry('shared', 'phone-pw', 1),
      _entry('deleted-on-tablet', 'x', 1),
      _entry('only-phone', 'p', 1),
    ]);
    vault.storage.store[VaultKeyKeys.syncDevice] =
        jsonEncode({'id': _me, 'name': 'Phone'});
    await vault.unlock();
    ledger = SyncLedger(
      storage: vault.storage,
      newDeviceId: () => _me,
      defaultDeviceName: 'Phone',
    );
  });

  tearDown(() {
    vault.container.dispose();
    nsd.uninstall();
  });

  Future<void> pair() => ledger.savePeer(PairedDevice(
        id: _tablet,
        name: 'Tablet',
        key: _key,
        pairedAt: DateTime(2026, 6, 1),
      ));

  /// The first status in [phase], from now or later.
  Future<SyncStatus> reach(SyncPhase phase) {
    final reached = Completer<SyncStatus>();
    final subscription = vault.container.listen(
      syncControllerProvider,
      (_, status) {
        if (status.phase == phase && !reached.isCompleted) {
          reached.complete(status);
        }
      },
      fireImmediately: true,
    );
    return reached.future.whenComplete(subscription.close);
  }

  Future<void> start() async {
    // Holds the auto-disposed controller as the Sync screen does.
    vault.container.listen(syncControllerProvider, (_, __) {});
    await vault.container.read(syncControllerProvider.notifier).start();
  }

  SyncStatus status() => vault.container.read(syncControllerProvider);

  final tabletSnapshot = SyncSnapshot(
    entries: [
      _entry('shared', 'tablet-pw', 2),
      _entry('only-tablet', 't', 1),
    ],
    tombstones: {'deleted-on-tablet': DateTime(2026, 6, 3)},
  );

  /// The tablet connecting to the port this phone announced.
  Future<void> tabletConnects({String id = _tablet, Uint8List? key}) async {
    final channel = SyncNetwork.channelFor(
      await SyncNetwork.connect(['127.0.0.1'], nsd.announcedPort!),
    );
    try {
      final secure = await SyncHandshake.initiate(
        channel: channel,
        myId: id,
        peerId: _me,
        pairingKey: key ?? _key,
      );
      await SyncExchange.run(secure, tabletSnapshot);
    } finally {
      await channel.close();
    }
  }

  Future<void> expectMerged() async {
    final stored = {for (final e in await vault.onDisk()) e.id: e};
    expect(stored.keys.toSet(), {'shared', 'only-phone', 'only-tablet'});
    expect(stored['shared']!.password, 'tablet-pw');
    expect(stored['shared']!.history.single.password, 'phone-pw');
    expect(await ledger.tombstones(), {
      'deleted-on-tablet': DateTime(2026, 6, 3),
    });
    expect((await ledger.peer(_tablet))!.lastSyncAt, vault.clock.now());
  }

  Future<void> expectUntouched() async {
    expect(
      (await vault.onDisk()).map((e) => e.id),
      ['shared', 'deleted-on-tablet', 'only-phone'],
    );
  }

  test('with nothing paired it says so and announces nothing', () async {
    await start();

    expect(status().message, 'Pair a device first, then sync.');
    expect(nsd.announcedPort, isNull);
  });

  test('a paired device that appears is synced and the conflict settled',
      () async {
    await pair();
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final tablet = server.first.then((socket) async {
      final channel = SyncNetwork.channelFor(socket);
      final (secure, peer) = await SyncHandshake.respond(
        channel: channel,
        myId: _tablet,
        keyFor: (_) async => _key,
      );
      expect(peer, _me);
      final result = await SyncExchange.run(secure, tabletSnapshot);
      await channel.close();
      return result;
    });
    await start();
    expect(status().phase, SyncPhase.listening);
    final done = reach(SyncPhase.done);

    nsd.appear(_tablet, server.port);

    expect((await done).message, 'Synced 4 changes with Tablet.');
    await expectMerged();
    expect(
      (await tablet).snapshot.entries.map((e) => e.id).toSet(),
      {'shared', 'only-phone', 'only-tablet'},
    );
  });

  test('a paired device that connects first is synced the same way', () async {
    await pair();
    await start();
    final done = reach(SyncPhase.done);

    await tabletConnects();

    expect((await done).message, 'Synced 4 changes with Tablet.');
    await expectMerged();
  });

  test('a device that was never paired is turned away', () async {
    await pair();
    await start();
    final failed = reach(SyncPhase.failed);

    await expectLater(
      tabletConnects(id: 'stranger'),
      throwsA(anything),
    );

    await failed;
    await expectUntouched();
  });

  test('a paired name with the wrong key is turned away', () async {
    await pair();
    await start();
    final failed = reach(SyncPhase.failed);

    await expectLater(
      tabletConnects(key: Uint8List(32)),
      throwsA(anything),
    );

    await failed;
    await expectUntouched();
  });

  test('a locked vault is neither read nor written', () async {
    await pair();
    await start();
    final writes = vault.fileStore.writeCount;
    vault.container.read(sessionProvider.notifier).lock();
    final failed = reach(SyncPhase.failed);

    await expectLater(tabletConnects(), throwsA(anything));

    expect((await failed).message, 'Unlock Vaultly to sync.');
    expect(vault.fileStore.writeCount, writes);
  });

  test('a device that cannot be reached is reported', () async {
    await pair();
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();
    await start();
    final failed = reach(SyncPhase.failed);

    nsd.appear(_tablet, port);

    expect((await failed).message, startsWith('Could not reach'));
    await expectUntouched();
  });

  test('leaving the screen stops listening and announcing', () async {
    await pair();
    final subscription =
        vault.container.listen(syncControllerProvider, (_, __) {});
    await vault.container.read(syncControllerProvider.notifier).start();
    final port = nsd.announcedPort!;

    subscription.close();
    while (nsd.announcedPort != null) {
      await Future<void>.delayed(Duration.zero);
    }

    await expectLater(
      Socket.connect(InternetAddress.loopbackIPv4, port),
      throwsA(isA<SocketException>()),
    );
  });
}
