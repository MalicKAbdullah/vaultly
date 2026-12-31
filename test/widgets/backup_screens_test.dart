import 'dart:convert';
import 'dart:io';

import 'package:core_ui/core_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/features/backup/screens/export_screen.dart';
import 'package:vaultkey/src/features/backup/screens/import_screen.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

import '../fakes/fakes.dart';
import '../fakes/passkey_fixtures.dart';
import '../fakes/unlocked_vault.dart';

/// The system file dialogs: [toPick] is what the user chooses, [saved] what
/// was written through "save as".
class _Picker extends FilePicker {
  Uint8List? toPick;
  Uint8List? saved;
  String? savedName;
  bool cancelSave = false;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final bytes = toPick;
    if (bytes == null) return null;
    return FilePickerResult([
      PlatformFile(name: 'picked.vkbackup', size: bytes.length, bytes: bytes),
    ]);
  }

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    if (cancelSave) return null;
    saved = bytes;
    savedName = fileName;
    return '/downloads/$fileName';
  }
}

const _passphrase = 'long backup passphrase';

VaultEntry _login(String id, String title, String password, DateTime updated) =>
    makeEntry(
      id: id,
      title: title,
      password: password,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: updated,
    );

void main() {
  late _Picker picker;

  setUp(() => FilePicker.platform = picker = _Picker());

  /// Opens [screen] over a home route, the way Settings does.
  Future<void> open(
    WidgetTester tester,
    UnlockedVault vault,
    Widget screen,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(vault.container.dispose);
    await vault.unlock();
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => const Scaffold()),
        GoRoute(path: '/screen', builder: (_, __) => screen),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: vault.container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    router.push('/screen');
    await tester.pumpAndSettle();
  }

  Future<void> typePassphrases(
    WidgetTester tester,
    String first,
    String second,
  ) async {
    await tester.enterText(find.byType(TextField).at(0), first);
    await tester.enterText(find.byType(TextField).at(1), second);
    await tester.pumpAndSettle();
  }

  Future<String> backupOf(List<VaultEntry> entries) async {
    final vault = await UnlockedVault.create(entries);
    addTearDown(vault.container.dispose);
    return vault.container.read(backupCodecProvider).encode(
          entries: entries,
          passphrase: _passphrase,
          createdAt: DateTime.utc(2026, 7, 1, 9),
        );
  }

  Future<void> chooseFile(WidgetTester tester, List<int> bytes) async {
    picker.toPick = Uint8List.fromList(bytes);
    await tester.tap(find.text('Choose backup file'));
    await tester.pumpAndSettle();
  }

  Future<void> restore(WidgetTester tester, String passphrase) async {
    await tester.enterText(find.byType(TextField), passphrase);
    await tester.tap(find.text('Import backup'));
    await tester.pumpAndSettle();
  }

  group('export', () {
    testWidgets('a backup saved to a folder restores every entry elsewhere',
        (tester) async {
      final mine = [
        _login('a', 'GitHub', 'gh-secret', DateTime(2026, 6, 1)),
        storedPasskey(),
      ];
      final source = await UnlockedVault.create(mine);
      await open(tester, source, const ExportScreen());

      await typePassphrases(tester, _passphrase, _passphrase);
      await tester.tap(find.text('Save to folder'));
      await tester.pumpAndSettle();

      expect(find.text('Backup saved.'), findsOneWidget);
      expect(picker.savedName, endsWith('.vkbackup'));
      final file = utf8.decode(picker.saved!);
      expect(file, isNot(contains('gh-secret')));
      expect(file, isNot(contains('GitHub')));

      final target = await UnlockedVault.create([]);
      await tester.pumpWidget(const SizedBox());
      await open(tester, target, const ImportScreen());
      await chooseFile(tester, picker.saved!);
      expect(find.text('2 entries'), findsOneWidget);
      await restore(tester, _passphrase);

      expect(await target.onDisk(), mine);
    });

    testWidgets('a short or mistyped passphrase writes no file',
        (tester) async {
      final vault = await UnlockedVault.create([makeEntry()]);
      await open(tester, vault, const ExportScreen());

      await typePassphrases(tester, 'short', 'short');
      await tester.tap(find.text('Save to folder'));
      await tester.pumpAndSettle();
      expect(find.text('Use at least 8 characters.'), findsOneWidget);

      await typePassphrases(tester, _passphrase, '${_passphrase}x');
      await tester.tap(find.text('Save to folder'));
      await tester.pumpAndSettle();
      expect(find.text('The passphrases do not match.'), findsOneWidget);
      expect(picker.saved, isNull);
    });

    testWidgets('closing the save dialog does not claim a backup was saved',
        (tester) async {
      final vault = await UnlockedVault.create([makeEntry()]);
      await open(tester, vault, const ExportScreen());
      picker.cancelSave = true;

      await typePassphrases(tester, _passphrase, _passphrase);
      await tester.tap(find.text('Save to folder'));
      await tester.pumpAndSettle();

      expect(find.text('Backup saved.'), findsNothing);
    });

    testWidgets('sharing hands over an encrypted file and removes the copy',
        (tester) async {
      final temp = await tester.runAsync(
        () => Directory.systemTemp.createTemp('vaultly_share'),
      );
      addTearDown(() => temp!.deleteSync(recursive: true));
      String? sharedPath;
      String? sharedContent;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => temp!.path,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async {
          sharedPath = ((call.arguments as Map)['paths'] as List).single;
          sharedContent = File(sharedPath!).readAsStringSync();
          return 'ok';
        },
      );
      final vault = await UnlockedVault.create(
        [_login('a', 'GitHub', 'gh-secret', DateTime(2026, 6, 1))],
      );
      await open(tester, vault, const ExportScreen());

      await typePassphrases(tester, _passphrase, _passphrase);
      await tester.tap(find.text('Share'));
      // The file is written and deleted by real disk IO.
      for (var i = 0; i < 500; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
        if (sharedPath != null && !File(sharedPath!).existsSync()) break;
      }

      expect(sharedPath, endsWith('.vkbackup'));
      expect(sharedContent, contains('vaultkey.backup'));
      expect(sharedContent, isNot(contains('gh-secret')));
      expect(File(sharedPath!).existsSync(), isFalse);
    });

    testWidgets('the CSV export needs a yes before writing readable passwords',
        (tester) async {
      final vault = await UnlockedVault.create(
        [_login('a', 'GitHub', 'gh-secret', DateTime(2026, 6, 1))],
      );
      await open(tester, vault, const ExportScreen());

      await tester.tap(find.text('Export CSV'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(picker.saved, isNull);

      await tester.tap(find.text('Export CSV'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('I understand, export'));
      await tester.pumpAndSettle();

      expect(picker.savedName, 'vaultly-export.csv');
      expect(utf8.decode(picker.saved!), contains('gh-secret'));
    });

    testWidgets('the CSV card says passkeys are left out', (tester) async {
      final vault = await UnlockedVault.create([storedPasskey()]);
      await open(tester, vault, const ExportScreen());
      expect(find.text('Your passkey is not included'), findsOneWidget);
    });
  });

  group('import', () {
    final older = DateTime(2026, 2, 1);
    final newer = DateTime(2026, 6, 1);
    final mine = [
      _login('same', 'Mail', 'newer-here', newer),
      _login('stale', 'Bank', 'older-here', older),
      _login('local', 'Only here', 'x', older),
    ];
    final backedUp = [
      _login('same', 'Mail', 'older-in-backup', older),
      _login('stale', 'Bank', 'newer-in-backup', newer),
      _login('extra', 'Only in backup', 'y', older),
    ];

    Future<UnlockedVault> openImport(WidgetTester tester) async {
      final vault = await UnlockedVault.create(mine);
      await open(tester, vault, const ImportScreen());
      await chooseFile(tester, utf8.encode(await backupOf(backedUp)));
      return vault;
    }

    testWidgets('merge keeps both vaults and the newer version of each entry',
        (tester) async {
      final vault = await openImport(tester);

      await restore(tester, _passphrase);

      expect(
        {for (final e in await vault.onDisk()) e.id: e.password},
        {
          'same': 'newer-here',
          'stale': 'newer-in-backup',
          'local': 'x',
          'extra': 'y',
        },
      );
      expect(find.text('Backup merged into your vault.'), findsOneWidget);
      expect(find.byType(ImportScreen), findsNothing);
    });

    testWidgets('replace leaves exactly what the backup holds', (tester) async {
      final vault = await openImport(tester);

      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Deletes the current vault'), findsOneWidget);
      await restore(tester, _passphrase);

      expect(await vault.onDisk(), backedUp);
      expect(find.text('Vault replaced from backup.'), findsOneWidget);
    });

    testWidgets(
        'a wrong passphrase says so and changes nothing, even to '
        'replace', (tester) async {
      final vault = await openImport(tester);
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      final writes = vault.fileStore.writeCount;

      await restore(tester, 'not the passphrase');

      expect(find.text('That passphrase is not right.'), findsOneWidget);
      expect(vault.fileStore.writeCount, writes);
      expect(await vault.onDisk(), mine);

      // The same screen still restores with the right one.
      await restore(tester, _passphrase);
      expect(await vault.onDisk(), backedUp);
    });

    testWidgets('a backup with altered contents is refused', (tester) async {
      final vault = await UnlockedVault.create(mine);
      await open(tester, vault, const ImportScreen());
      final doc = jsonDecode(await backupOf(backedUp)) as Map<String, dynamic>;
      final cipher = base64Decode(doc['ciphertext'] as String);
      cipher[0] ^= 1;
      doc['ciphertext'] = base64Encode(cipher);
      await chooseFile(tester, utf8.encode(jsonEncode(doc)));

      await restore(tester, _passphrase);

      expect(find.text('That passphrase is not right.'), findsOneWidget);
      expect(await vault.onDisk(), mine);
    });

    testWidgets('a cut-off or foreign file is named as not a backup',
        (tester) async {
      final vault = await UnlockedVault.create(mine);
      await open(tester, vault, const ImportScreen());
      final whole = await backupOf(backedUp);

      for (final bad in [
        whole.substring(0, whole.length ~/ 2),
        'name,url,username,password',
        '{"format":"something else"}',
      ]) {
        await chooseFile(tester, utf8.encode(bad));
        expect(
          find.text('This is not a Vaultly backup file.'),
          findsOneWidget,
          reason: bad,
        );
        expect(find.text('Import backup'), findsNothing);
      }
    });

    testWidgets('a photo or a damaged file is named as not a backup',
        (tester) async {
      final vault = await UnlockedVault.create(mine);
      await open(tester, vault, const ImportScreen());
      final doc = jsonDecode(await backupOf(backedUp)) as Map<String, dynamic>;
      // The first bytes of a JPEG, which are not UTF-8.
      const photo = [0xFF, 0xD8, 0xFF, 0xE0];

      for (final bytes in [
        photo,
        utf8.encode(
          jsonEncode({...doc, 'ciphertext': '!!!${doc['ciphertext']}'}),
        ),
        utf8.encode(jsonEncode({...doc}..remove('createdAt'))),
      ]) {
        // A readable backup first, so the refusal is seen to replace it.
        await chooseFile(tester, utf8.encode(jsonEncode(doc)));
        picker.toPick = Uint8List.fromList(bytes);
        await tester.tap(find.text('picked.vkbackup'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.text('This is not a Vaultly backup file.'),
          findsOneWidget,
        );
        expect(find.text('Import backup'), findsNothing);
      }
    });

    testWidgets('a photo picked as a shared entry is turned away',
        (tester) async {
      final vault = await UnlockedVault.create(mine);
      await open(tester, vault, const ImportScreen());
      picker.toPick = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);

      await tester.tap(find.text('Shared entry file'));
      await tester.pumpAndSettle();

      expect(
        find.text('That is not a Vaultly shared entry file.'),
        findsOneWidget,
      );
    });

    testWidgets('a backup from a newer Vaultly is not restored',
        (tester) async {
      final vault = await UnlockedVault.create(mine);
      await open(tester, vault, const ImportScreen());
      final doc = jsonDecode(await backupOf(backedUp)) as Map<String, dynamic>
        ..['formatVersion'] = 99;
      await chooseFile(tester, utf8.encode(jsonEncode(doc)));

      await restore(tester, _passphrase);

      expect(
        find.text('This backup was made by a newer version of Vaultly.'),
        findsOneWidget,
      );
      expect(await vault.onDisk(), mine);
    });

    testWidgets('closing the file picker leaves the screen as it was',
        (tester) async {
      final vault = await UnlockedVault.create(mine);
      await open(tester, vault, const ImportScreen());

      await tester.tap(find.text('Choose backup file'));
      await tester.pumpAndSettle();

      expect(find.text('Choose backup file'), findsOneWidget);
      expect(find.byType(VaultButton), findsOneWidget);
    });

    testWidgets('a file that is not a shared entry is turned away',
        (tester) async {
      final vault = await UnlockedVault.create(mine);
      await open(tester, vault, const ImportScreen());
      picker.toPick = Uint8List.fromList(utf8.encode('hello'));

      await tester.tap(find.text('Shared entry file'));
      await tester.pumpAndSettle();

      expect(
        find.text('That is not a Vaultly shared entry file.'),
        findsOneWidget,
      );
    });
  });
}
