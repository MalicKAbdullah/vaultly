import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/features/autofill/services/login_capture.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

import 'fakes/fakes.dart';

CaptureDecision decide(
  List<VaultEntry> entries,
  CapturedLogin login, {
  List<VaultEntry>? belongingHere,
  Set<String> onlyChosenHere = const {},
}) =>
    LoginCapture.decide(
      login,
      entries: entries,
      belongingHere: [
        for (final e in belongingHere ?? entries)
          (entry: e, savedHere: !onlyChosenHere.contains(e.id)),
      ],
    );

void main() {
  final github = makeEntry(
    id: 'gh',
    title: 'GitHub',
    username: 'Ada',
    password: 'old',
    url: 'github.com',
  );
  final work = makeEntry(
    id: 'gh2',
    title: 'GitHub work',
    username: 'ada-work',
    password: 'w',
    url: 'github.com',
  );
  const web = CapturedLogin(
    sourceName: 'github.com',
    username: 'ada',
    password: 'new',
    host: 'github.com',
  );

  test('the same login is already saved', () {
    final d = decide(
        [github],
        const CapturedLogin(
          sourceName: 'github.com',
          username: 'ADA',
          password: 'old',
          host: 'github.com',
        ));
    expect(d, isA<AlreadySaved>());
  });

  test('the same account with a new password is an update', () {
    final d = decide([github, work], web);
    expect((d as UpdatePassword).entry.id, 'gh');
  });

  test('another account on the same site is saved as new', () {
    final d = decide(
      [github],
      const CapturedLogin(
          sourceName: 'github.com',
          username: 'bob',
          password: 'p',
          host: 'github.com'),
    );
    expect(d, isA<SaveNew>());
    expect((d as SaveNew).title, 'github.com');
    expect(d.url, 'github.com');
  });

  test('a password-only step belongs to the only entry there is', () {
    final d = decide(
      [github],
      const CapturedLogin(
          sourceName: 'github.com',
          username: '',
          password: 'new',
          host: 'github.com'),
    );
    expect((d as UpdatePassword).entry.id, 'gh');
    final two = decide(
      [github, work],
      const CapturedLogin(
          sourceName: 'github.com',
          username: '',
          password: 'new',
          host: 'github.com'),
    );
    expect(two, isA<SaveNew>());
  });

  test('an entry that does not belong here is never updated', () {
    final d = decide(
      [makeEntry(id: 'x', title: 'github fan club', username: 'ada', url: '')],
      web,
      belongingHere: const [],
    );
    expect(d, isA<SaveNew>());
  });

  test('an entry the user only chose here is never updated', () {
    expect(decide([github], web, onlyChosenHere: {'gh'}), isA<SaveNew>());
    // The page did not show the account.
    const passwordOnly = CapturedLogin(
      sourceName: 'github.com',
      username: '',
      password: 'new',
      host: 'github.com',
    );
    expect(
      decide([github], passwordOnly, onlyChosenHere: {'gh'}),
      isA<SaveNew>(),
    );
  });

  test('an entry chosen here that holds this very login is not saved twice',
      () {
    const same = CapturedLogin(
      sourceName: 'github.com',
      username: 'ada',
      password: 'old',
      host: 'github.com',
    );
    expect(
      decide([github], same, onlyChosenHere: {'gh'}),
      isA<AlreadySaved>(),
    );
  });

  test('a login from an unencrypted page is saved for that page', () {
    final d = decide(
      const [],
      const CapturedLogin(
        sourceName: 'router.test',
        username: 'u',
        password: 'p',
        host: 'router.test',
        cleartext: true,
      ),
    );
    expect((d as SaveNew).url, 'http://router.test');
  });

  test('passkeys and non-logins are never updated', () {
    final note = makeEntry(
      id: 'n',
      username: 'ada',
      url: 'github.com',
      category: EntryCategory.note,
    );
    expect(decide([note], web), isA<SaveNew>());
  });

  test('a fix sends a password-only change to the entry being fixed', () {
    final d = decide(
      [github, work],
      const CapturedLogin(
        sourceName: 'github.com',
        username: '',
        password: 'new',
        host: 'github.com',
        fixEntryId: 'gh2',
      ),
    );
    expect((d as UpdatePassword).entry.id, 'gh2');
  });

  test('a fix never takes a login that names another account', () {
    final d = decide(
      [github, work],
      CapturedLogin(
        sourceName: 'github.com',
        username: github.username,
        password: 'new',
        host: 'github.com',
        fixEntryId: 'gh2',
      ),
    );
    expect((d as UpdatePassword).entry.id, github.id);
  });

  test('an app is saved under the name the app shows', () {
    final d = decide(
      const [],
      const CapturedLogin(
        sourceName: 'ShopFast',
        username: 'u',
        password: 'p',
        package: 'com.example.shopfast',
      ),
    );
    expect((d as SaveNew).title, 'ShopFast');
    expect(d.url, 'androidapp://com.example.shopfast');
  });

  test('the best match for the account is the one updated', () {
    final saved = makeEntry(
      id: 'app',
      username: 'u',
      password: 'old',
      url: 'androidapp://com.example.shopfast',
    );
    final site = makeEntry(id: 'site', username: 'u', url: 'shopfast.com');
    final d = decide(
      [site, saved],
      const CapturedLogin(
        sourceName: 'ShopFast',
        username: 'u',
        password: 'new',
        package: 'com.example.shopfast',
      ),
      belongingHere: [saved, site],
    );
    expect((d as UpdatePassword).entry.id, 'app');
  });
}
