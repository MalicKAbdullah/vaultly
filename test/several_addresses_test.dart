import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_crypto/core_crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/interfaces/key_derivation.dart';
import 'package:vaultkey/src/features/backup/services/backup_codec.dart';
import 'package:vaultkey/src/features/backup/services/csv_codec.dart';
import 'package:vaultkey/src/features/health/services/change_password_url.dart';
import 'package:vaultkey/src/features/importers/models/imported_item.dart';
import 'package:vaultkey/src/features/importers/parsers/csv_importers.dart';
import 'package:vaultkey/src/features/importers/services/import_planner.dart';
import 'package:vaultkey/src/features/share/crypto/entry_share.dart';
import 'package:vaultkey/src/features/share/services/shared_entry.dart';
import 'package:vaultkey/src/features/sync/crypto/frame_channel.dart';
import 'package:vaultkey/src/features/sync/crypto/sync_crypto.dart';
import 'package:vaultkey/src/features/sync/services/sync_exchange.dart';
import 'package:vaultkey/src/features/sync/services/sync_merge.dart';
import 'package:vaultkey/src/features/vault/data/vault_repository.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

import 'fakes/fakes.dart';

/// Files written by the released 1.13.0 code, not by hand.
const _old = 'test/fixtures/contract/v1_13_0';
const _kdf = Argon2KeyDerivation(KeyDerivationService());
const _cipher = CipherService();

final _two = makeEntry(
  id: 'two',
  urls: ['shop.example', 'androidapp://com.example.shop'],
);

BackupCodec _codec() => const BackupCodec(
      keyDerivation: _kdf,
      cipher: _cipher,
      appVersion: _version,
    );

Future<String> _version() async => '1.14.0';

Future<String> _vaultPlaintext() async {
  final payload =
      EncryptedPayload.fromBytes(File('$_old/vault.enc').readAsBytesSync());
  final key = await _kdf.deriveKey(password: 'master-1130', salt: payload.salt);
  return _cipher.decrypt(payload: payload, keyBytes: key);
}

/// Two connected, authenticated channels.
Future<(SecureChannel, SecureChannel)> _connect() async {
  final aToB = StreamController<List<int>>();
  final bToA = StreamController<List<int>>();
  final a =
      FrameChannel(input: bToA.stream, output: aToB.add, close: aToB.close);
  final b =
      FrameChannel(input: aToB.stream, output: bToA.add, close: bToA.close);
  final psk = List<int>.generate(32, (i) => i);
  final responder = SyncHandshake.respond(
    channel: b,
    myId: 'phone-b',
    keyFor: (_) async => Uint8List.fromList(psk),
  );
  final initiator = SyncHandshake.initiate(
    channel: a,
    myId: 'phone-a',
    peerId: 'phone-b',
    pairingKey: Uint8List.fromList(psk),
  );
  return (await initiator, (await responder).$1);
}

/// Runs this phone's side against a peer that sends [message] by hand, and
/// reports whether this phone acknowledged it.
Future<({Object? error, bool acked, Map<String, dynamic> sent})> _against(
  SyncSnapshot mine,
  String message,
) async {
  final (a, b) = await _connect();
  Object? error;
  final run = SyncExchange.run(a, mine).then<void>(
    (_) {},
    onError: (Object e) => error = e,
  );
  await b.send(utf8.encode(message));
  final sent =
      jsonDecode(utf8.decode(await b.receive())) as Map<String, dynamic>;
  final acked = await b
      .receive(timeout: const Duration(milliseconds: 300))
      .then((_) => true, onError: (Object _) => false);
  if (acked) await b.send([0x61, 0x63, 0x6b]);
  await run;
  return (error: error, acked: acked, sent: sent);
}

void main() {
  group('files made by 1.13.0', () {
    test('the vault opens, and is written back byte for byte', () async {
      final json = await _vaultPlaintext();
      final entries = VaultRepository.decodeEntries(json);

      expect(entries.map((e) => e.id), ['web', 'app', 'none', 'card', 'pk']);
      expect(entries.first.urls, ['https://github.com/login']);
      expect(entries[1].urls, ['androidapp://com.example.bank']);
      expect(entries[2].urls, isEmpty);
      expect(VaultRepository.encodeEntries(entries), json);
    });

    test('the backup restores', () async {
      final entries = await _codec().decode(
        content: File('$_old/backup.vkbackup').readAsStringSync(),
        passphrase: 'backup-1130',
      );
      expect(
        entries,
        VaultRepository.decodeEntries(await _vaultPlaintext()),
      );
    });

    test('the shared entry opens', () async {
      final bytes =
          await const FileShare(keyDerivation: _kdf, cipher: _cipher).open(
        File('$_old/share.vaultlyshare').readAsStringSync(),
        File('$_old/share.code').readAsStringSync(),
      );
      final entry =
          SharedEntry.decode(bytes, id: 'new', now: DateTime(2026, 12, 2));
      expect(entry.urls, ['https://github.com/login']);
      expect(entry.totp, isNotNull);
    });

    test('the CSV export imports with its addresses', () {
      final batch = CsvImporters.chrome(
        CsvTable.parse(File('$_old/export.csv').readAsStringSync()),
      );
      expect(batch.items.first.urls, ['https://github.com/login']);
    });
  });

  group('the format a document is stamped with', () {
    final one = makeEntry();

    test('stays 2 until an entry has a second address', () async {
      expect(VaultRepository.formatFor([one]), 2);
      expect(VaultRepository.formatFor([one, _two]), 3);
      expect(one.toJson().containsKey('moreUrls'), isFalse);
      expect(_two.toJson()['url'], 'shop.example');
      expect(_two.toJson()['moreUrls'], ['androidapp://com.example.shop']);
    });

    test('in backups, which keep every address', () async {
      for (final (entries, format) in [
        ([one], 2),
        ([one, _two], 3),
      ]) {
        final content = await _codec().encode(
          entries: entries,
          passphrase: 'passphrase',
          createdAt: DateTime(2026, 12),
        );
        expect(_codec().peek(content).formatVersion, format);
        expect(
          await _codec().decode(content: content, passphrase: 'passphrase'),
          entries,
        );
      }
    });

    test('in shared entries, which keep every address', () {
      for (final (entry, format) in [(one, 2), (_two, 3)]) {
        final bytes = SharedEntry.encode(entry, includeTotp: false);
        expect((jsonDecode(utf8.decode(bytes)) as Map)['format'], format);
        expect(
          SharedEntry.decode(bytes, id: 'x', now: DateTime(2026)).urls,
          entry.urls,
        );
      }
    });
  });

  group('sync', () {
    final message = File('$_old/sync_message.json').readAsStringSync();
    final single = SyncSnapshot(entries: [makeEntry()], tombstones: const {});
    final several = SyncSnapshot(entries: [_two], tombstones: const {});

    test('with 1.13.0 works while every login has one address', () async {
      final run = await _against(single, message);

      expect(run.error, isNull);
      expect(run.acked, isTrue);
      // 1.13.0 refuses any other number.
      expect(run.sent['format'], 2);
    });

    test(
        'with 1.13.0 stops before anything is applied once this phone has a '
        'second address', () async {
      final run = await _against(several, message);

      expect(run.error, same(SyncExchange.peerTooOld));
      expect(run.acked, isFalse);
      // What makes 1.13.0 say "update Vaultly on this phone".
      expect(run.sent['format'], 3);
    });

    test('between current phones keeps every address', () async {
      final (a, b) = await _connect();
      final results = await Future.wait([
        SyncExchange.run(a, several),
        SyncExchange.run(b, single),
      ]);
      for (final result in results) {
        expect(
          result.snapshot.entries.firstWhere((e) => e.id == 'two').urls,
          _two.urls,
        );
      }
    });

    test('a connection lost before the acknowledgement applies nothing',
        () async {
      final (a, b) = await _connect();
      final run = SyncExchange.run(a, several);
      await b.send(utf8.encode(jsonEncode({
        'format': 2,
        'reads': 3,
        ...single.toJson(),
      })));
      final failed = expectLater(run, throwsA(isA<SyncProtocolException>()));
      await b.receive();
      await b.close();
      await failed;
    });

    test('a removed address stays removed', () {
      final newer = _two.copyWith(
        urls: ['shop.example'],
        updatedAt: DateTime(2026, 7),
      );
      expect(SyncMerge.resolve(_two, newer).urls, ['shop.example']);
    });
  });

  group('readers of the address list', () {
    test('CSV keeps the first in url and the rest in its own column', () {
      final csv = CsvCodec.export([_two, makeEntry(id: 'one')]);
      final rows = CsvCodec.parseCsv(csv);
      expect(rows.first.last, 'more_urls');
      expect(rows[1][1], 'shop.example');
      final items = CsvImporters.chrome(CsvTable.parse(csv)).items;
      expect(items.first.urls, _two.urls);
      expect(items.last.urls, ['example.com']);
    });

    test('CSV is unchanged when no entry has a second address', () {
      expect(
        CsvCodec.export([makeEntry()]),
        startsWith('name,url,username,password,note,totp\r\n'),
      );
    });

    test('an import is a duplicate by any address, and merging adds the rest',
        () {
      final outcome = ImportPlanner.apply(
        current: [_two],
        batch: const ImportBatch(
          source: ImportSource.bitwardenJson,
          items: [
            ImportedItem(
              title: 'Shop',
              username: 'user@example.com',
              urls: ['https://shop.example/login', 'shop.example.net'],
            ),
          ],
        ),
        action: DuplicateAction.merge,
        now: DateTime(2026, 12),
        newId: () => 'n',
      );
      expect(outcome.added, 0);
      expect(outcome.entries.single.urls, [
        ..._two.urls,
        'https://shop.example/login',
        'shop.example.net',
      ]);
    });

    test('change password opens the first website, never an app', () {
      final found = ChangePasswordUrl.forAddresses(
        ['androidapp://com.example.shop', 'shop.example'],
      );
      expect(found!.website, 'shop.example');
      expect(found.page.host, 'shop.example');
      expect(
        ChangePasswordUrl.forAddresses(['androidapp://com.example.shop']),
        isNull,
      );
    });

    test('equality sees every address', () {
      final VaultEntry other = _two.copyWith(urls: ['shop.example']);
      expect(other, isNot(_two));
    });
  });
}
