import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';

import '../fakes/fakes.dart';

/// The method names, argument keys and reply keys here are the ones
/// `AutofillChannel.kt` and `AutofillRequestSession.kt` use.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('vaultly/autofill');
  const bridge = MethodChannelAutofillBridge();
  final calls = <MethodCall>[];
  Object? reply;

  void handle(Future<Object?>? Function(MethodCall call)? handler) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, handler);

  setUp(() {
    calls.clear();
    reply = null;
    handle((call) async {
      calls.add(call);
      return reply;
    });
  });
  tearDown(() => handle(null));

  test('a fill request is read with the kind of form Android names', () async {
    for (final (wire, form) in [
      ('LOGIN', FillForm.login),
      ('CARD', FillForm.card),
      ('ADDRESS', FillForm.address),
    ]) {
      reply = {
        'targetLabel': 'shop.example',
        'form': wire,
        'cleartext': true,
        'newPassword': false,
      };
      expect(
        await bridge.pendingRequest(),
        AutofillFillRequest(
          targetLabel: 'shop.example',
          form: form,
          cleartext: true,
        ),
        reason: wire,
      );
    }
    expect(calls.map((c) => c.method).toSet(), {'getPendingRequest'});
  });

  test('a normal launch has nothing to fill or save', () async {
    expect(await bridge.pendingRequest(), isNull);
    expect(await bridge.pendingSave(), isNull);
  });

  test('planning sends the vault as JSON and reads which entries fit',
      () async {
    final entry = makeEntry(id: 'a');
    reply = {
      'fill': 'a',
      'ranked': <Object?>['a', 'b'],
      'answerable': <Object?>['a', 'b', 'c'],
    };

    final plan = await bridge.plan([entry]);

    expect(calls.single.method, 'planFill');
    final sent =
        jsonDecode((calls.single.arguments as Map)['entries'] as String)
            as List;
    expect(sent.single, entry.toJson());
    expect(plan.fill, 'a');
    expect(plan.ranked, ['a', 'b']);
    expect(plan.answerable, {'a', 'b', 'c'});
  });

  test('a plan with no certain entry fills nothing on its own', () async {
    reply = {
      'fill': null,
      'ranked': <Object?>[],
      'answerable': <Object?>[],
    };
    expect((await bridge.plan([])).fill, isNull);
  });

  test('completing sends the entry and whether to remember it here', () async {
    final entry = makeEntry(id: 'a');
    await bridge.complete(entry, belongsHere: true);

    expect(calls.single.method, 'complete');
    final args = calls.single.arguments as Map;
    expect(jsonDecode(args['entry'] as String), entry.toJson());
    expect(args['remember'], isTrue);
  });

  test('a captured login is read with where it was submitted', () async {
    reply = {
      'username': 'ada',
      'password': 's3cret',
      'host': null,
      'package': 'com.example.shop',
      'claimedDomain': 'shop.example',
      'cleartext': false,
      'sourceName': 'Shop',
      'fixEntryId': 'id-3',
    };

    final save = (await bridge.pendingSave())!;

    expect(calls.single.method, 'pendingSave');
    expect(save.username, 'ada');
    expect(save.password, 's3cret');
    expect(save.host, isNull);
    expect(save.package, 'com.example.shop');
    expect(save.claimedDomain, 'shop.example');
    expect(save.cleartext, isFalse);
    expect(save.sourceName, 'Shop');
    expect(save.fixEntryId, 'id-3');
  });

  test('finishing a save says what to show and which entry now holds it',
      () async {
    await bridge.finishSave(message: 'Saved', entryId: 'id-3');

    expect(calls.single.method, 'finishSave');
    expect(calls.single.arguments, {'message': 'Saved', 'entryId': 'id-3'});
  });

  test('never-offer places are read and one can be offered again', () async {
    reply = <Object?>[
      {'key': 'web:shop.example', 'host': 'shop.example', 'app': null},
      {'key': 'app:com.example.bank', 'host': null, 'app': 'Bank'},
      {'key': 'both', 'host': 'pay.example', 'app': 'Bank'},
    ];
    final places = await bridge.neverOffered();
    reply = null;
    await bridge.offerAgain('web:shop.example');

    expect(
      places.map((p) => p.label),
      ['shop.example', 'Bank', 'pay.example in Bank'],
    );
    expect(places.first.key, 'web:shop.example');
    expect(calls.map((c) => c.method), ['neverOffered', 'offerAgain']);
    expect(calls.last.arguments, {'key': 'web:shop.example'});
  });

  test('installed apps and browsers to fix arrive as package to name',
      () async {
    reply = <Object?, Object?>{'com.android.chrome': 'Chrome'};
    expect(await bridge.installedApps(), {'com.android.chrome': 'Chrome'});
    expect(
      await bridge.browsersNotUsingAutofill(),
      {'com.android.chrome': 'Chrome'},
    );
    reply = true;
    expect(await bridge.openBrowserSettings('com.android.chrome'), isTrue);

    expect(calls.map((c) => c.method), [
      'installedApps',
      'browsersNotUsingAutofill',
      'openBrowserSettings',
    ]);
    expect(calls.last.arguments, {'package': 'com.android.chrome'});
  });

  test('the remaining actions reach Android under their own names', () async {
    await bridge.cancel();
    await bridge.useNewPassword('N3w-password');
    await bridge.neverOfferHere();
    await bridge.forgetFillState();
    reply = true;
    expect(await bridge.isSupported(), isTrue);
    expect(await bridge.isEnabled(), isTrue);
    expect(await bridge.openSettings(), isTrue);

    expect(calls.map((c) => c.method), [
      'cancel',
      'useNewPassword',
      'neverOfferHere',
      'forgetFillState',
      'isSupported',
      'isEnabled',
      'openSettings',
    ]);
    expect(calls[1].arguments, {'password': 'N3w-password'});
  });

  test('without the Android channel autofill reads as unavailable', () async {
    handle(null);

    expect(await bridge.pendingRequest(), isNull);
    expect(await bridge.pendingSave(), isNull);
    expect(await bridge.neverOffered(), isEmpty);
    expect(await bridge.installedApps(), isEmpty);
    expect(await bridge.browsersNotUsingAutofill(), isEmpty);
    expect(await bridge.openBrowserSettings('x'), isFalse);
    expect(await bridge.isSupported(), isFalse);
    expect(await bridge.isEnabled(), isFalse);
    expect(await bridge.openSettings(), isFalse);
    await bridge.cancel();
  });
}
