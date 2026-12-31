import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/interfaces/credential_bridge.dart';

import '../fakes/fakes.dart';
import '../fakes/passkey_fixtures.dart';

/// The method names, argument keys and reply keys here are the ones
/// `CredentialChannel.kt` and `CredentialRequestSession.kt` use.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('vaultly/credentials');
  const bridge = MethodChannelCredentialBridge();
  final calls = <MethodCall>[];
  Object? reply;

  void handle(Future<Object?>? Function(MethodCall call)? handler) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, handler);

  setUp(() {
    calls.clear();
    reply = true;
    handle((call) async {
      calls.add(call);
      return reply;
    });
  });
  tearDown(() => handle(null));

  Future<T> pending<T extends CredentialRequest>(
    Map<String, Object?> map,
  ) async {
    reply = map;
    final request = await bridge.pendingRequest();
    expect(calls.single.method, 'getPendingRequest');
    return request! as T;
  }

  test('a normal launch has no credential request', () async {
    reply = null;
    expect(await bridge.pendingRequest(), isNull);
  });

  test('a request to create a passkey keeps the account and the site',
      () async {
    final request = await pending<PasskeyRegistrationRequest>({
      'kind': 'register',
      'rpId': 'webauthn.io',
      'rpName': 'WebAuthn.io',
      'userName': 'alice',
      'userDisplayName': 'Alice',
      'userHandle': 'dXNlci00Mg',
      'excludeCredentialIds': <Object?>['b25l', 'dHdv'],
      'caller': 'browser.example',
    });

    expect(request.rpId, 'webauthn.io');
    expect(request.rpName, 'WebAuthn.io');
    expect(request.userName, 'alice');
    expect(request.userDisplayName, 'Alice');
    expect(request.userHandle, 'dXNlci00Mg');
    expect(request.excludeCredentialIds, ['b25l', 'dHdv']);
    expect(request.caller, 'browser.example');
  });

  test('a listing request says which sites and whether passwords are wanted',
      () async {
    final request = await pending<CredentialListingRequest>({
      'kind': 'list',
      'rpIds': <Object?>['webauthn.io'],
      'passwords': true,
      'domain': 'webauthn.io',
      'package': null,
    });

    expect(request.rpIds, ['webauthn.io']);
    expect(request.wantsPasswords, isTrue);
    expect(request.domain, 'webauthn.io');
    expect(request.package, isNull);
  });

  test('picking a passkey names the credential and the site', () async {
    final request = await pending<PasskeySignInRequest>({
      'kind': 'passkey',
      'credentialId': 'c3RvcmVk',
      'rpId': 'webauthn.io',
      'caller': 'webauthn.io',
    });

    expect(request.credentialId, 'c3RvcmVk');
    expect(request.rpId, 'webauthn.io');
    expect(request.caller, 'webauthn.io');
  });

  test('picking a password names the entry', () async {
    final request = await pending<PasswordSignInRequest>(
      {'kind': 'password', 'entryId': 'id-7'},
    );
    expect(request.entryId, 'id-7');
  });

  test('a password to save keeps the login and where it came from', () async {
    final request = await pending<PasswordSaveRequest>({
      'kind': 'savePassword',
      'username': 'alice',
      'password': 'hunter2!',
      'domain': null,
      'package': 'com.example.shop',
      'sourceName': 'Shop',
    });

    expect(request.username, 'alice');
    expect(request.password, 'hunter2!');
    expect(request.domain, isNull);
    expect(request.package, 'com.example.shop');
    expect(request.sourceName, 'Shop');
  });

  test('a refused request carries the reason to show', () async {
    final request = await pending<RejectedCredentialRequest>(
      {'kind': 'invalid', 'message': 'The request is missing.'},
    );
    expect(request.message, 'The request is missing.');
  });

  test('a new key pair is read from the reply to register', () async {
    reply = {
      'credentialId': 'aWQ',
      'publicKey': 'cHVi',
      'privateKey': 'cHJpdg',
    };
    final key = await bridge.register();

    expect(calls.single.method, 'register');
    expect(
      key,
      (credentialId: 'aWQ', publicKey: 'cHVi', privateKey: 'cHJpdg'),
    );
  });

  test('listing sends each passkey and password under the keys Android reads',
      () async {
    await bridge.list(
      passkeys: [storedPasskey().passkey!],
      passwords: [
        makeEntry(
            id: 'p', title: 'GitHub', username: 'ada', password: 's3cret'),
      ],
    );

    expect(calls.single.method, 'list');
    expect(calls.single.arguments, {
      'passkeys': [
        {
          'credentialId': 'c3RvcmVk',
          'rpId': 'webauthn.io',
          'userName': 'alice',
          'displayName': 'Alice',
        },
      ],
      'passwords': [
        {'entryId': 'p', 'username': 'ada', 'title': 'GitHub'},
      ],
    });
  });

  test('signing in sends the chosen passkey to be asserted', () async {
    await bridge.signIn(storedPasskey().passkey!);

    expect(calls.single.method, 'assert');
    expect(calls.single.arguments, {
      'credentialId': 'c3RvcmVk',
      'rpId': 'webauthn.io',
      'userHandle': 'dXNlci00Mg',
      'privateKey': 'cHJpdg',
    });
  });

  test('filling a password sends the username and password', () async {
    await bridge.fillPassword(makeEntry(username: 'ada', password: 's3cret'));

    expect(calls.single.method, 'fillPassword');
    expect(calls.single.arguments, {'username': 'ada', 'password': 's3cret'});
  });

  test('finishing sends the method Android answers the caller on', () async {
    await bridge.finishRegistration();
    reply = null;
    await bridge.finishPasswordSave();

    expect(
      calls.map((c) => c.method),
      ['finishRegistration', 'finishPasswordSave'],
    );
  });

  test('cancelling says so when the passkey already exists', () async {
    reply = null;
    await bridge.cancel();
    await bridge.cancel(excluded: true);

    expect(calls.map((c) => c.method), ['cancel', 'cancel']);
    expect(calls.first.arguments, <String, Object?>{});
    expect(calls.last.arguments, {'reason': 'excluded'});
  });

  test('provider status is what Android answers', () async {
    expect(await bridge.isSupported(), isTrue);
    reply = false;
    expect(await bridge.isEnabled(), isFalse);
    reply = true;
    expect(await bridge.openSettings(), isTrue);

    expect(
      calls.map((c) => c.method),
      ['isSupported', 'isEnabled', 'openSettings'],
    );
  });

  test('without the Android channel there is no request and no passkey support',
      () async {
    handle(null);

    expect(await bridge.pendingRequest(), isNull);
    expect(await bridge.isSupported(), isFalse);
    expect(await bridge.isEnabled(), isFalse);
    expect(await bridge.openSettings(), isFalse);
  });
}
