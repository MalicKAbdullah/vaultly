import 'package:core_update/core_update.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/di.dart';

import 'fakes/fakes.dart';

class _FakeUpdates implements IUpdateService {
  _FakeUpdates(this.result);
  final UpdateCheck result;
  int checks = 0;
  @override
  Future<UpdateCheck> check() async {
    checks++;
    return result;
  }

  @override
  Future<bool> openDownload(UpdateInfo info) async => true;
}

/// Run twice in CI: plain, and with `--dart-define=OFFLYNE_STORE=fdroid`.
void main() {
  const info = UpdateInfo(
    version: '9.9.9',
    notes: '',
    downloadUrl: 'https://example.test/app.apk',
    releaseUrl: 'https://example.test/release',
  );

  Future<(UpdateInfo?, _FakeUpdates)> run(UpdateCheck result) async {
    final updates = _FakeUpdates(result);
    final container = ProviderContainer(
      overrides: [
        updateServiceProvider.overrideWithValue(updates),
        secureStorageProvider.overrideWithValue(FakeSecureStorage()),
      ],
    );
    addTearDown(container.dispose);
    return (await container.read(updateCheckProvider.future), updates);
  }

  test('update requests are made only outside the store build', () async {
    final (_, updates) = await run(const UpToDate());
    expect(updates.checks, storeBuild ? 0 : 1);
  });

  group('the background check surfaces only an available update', () {
    test('an available update is shown', () async {
      final (found, _) = await run(const UpdateAvailable(info));
      expect(found, storeBuild ? isNull : same(info));
    });

    test('up to date shows nothing', () async {
      final (found, _) = await run(const UpToDate());
      expect(found, isNull);
    });

    test('a failed check shows nothing', () async {
      final (found, _) =
          await run(const UpdateCheckFailed('No internet connection.'));
      expect(found, isNull);
    });
  });
}
