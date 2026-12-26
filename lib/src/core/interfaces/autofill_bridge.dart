import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

/// What kind of form a fill request is for. The names are the wire values
/// Kotlin's `FormKind` sends.
enum FillForm { login, card, address }

/// A fill request Vaultly was launched to answer: another app (or a website
/// in a browser) is showing a form. Its fields stay on the Android side.
@immutable
final class AutofillFillRequest {
  const AutofillFillRequest({
    required this.targetLabel,
    this.form = FillForm.login,
    this.cleartext = false,
    this.newPassword = false,
  });

  /// The page's host or the app's name, as the user knows it.
  final String targetLabel;

  final FillForm form;

  /// Whether what is filled travels unencrypted (an `http` page).
  final bool cleartext;

  /// The form asks for a new password to be chosen: Vaultly generates one
  /// and reads nothing from the vault.
  final bool newPassword;

  @override
  bool operator ==(Object other) =>
      other is AutofillFillRequest &&
      other.targetLabel == targetLabel &&
      other.form == form &&
      other.cleartext == cleartext &&
      other.newPassword == newPassword;

  @override
  int get hashCode => Object.hash(targetLabel, form, cleartext, newPassword);
}

/// What Android decided about a fill request once it saw the vault, by the
/// same rules as the fingerprint sheet.
@immutable
final class AutofillPlan {
  const AutofillPlan({
    required this.answerable,
    this.fill,
    this.ranked = const [],
  });

  /// The entry to fill without asking, when exactly one belongs here.
  final String? fill;

  /// The entries that belong to the page or app, best first.
  final List<String> ranked;

  /// Every entry with a value for the form, wherever it is saved for.
  final Set<String> answerable;
}

/// A login the user just submitted in another app or a browser, offered to
/// Vaultly to save.
@immutable
final class CapturedLogin {
  const CapturedLogin({
    required this.username,
    required this.password,
    required this.sourceName,
    this.host,
    this.package,
    this.claimedDomain,
    this.cleartext = false,
    this.fixEntryId,
  });

  /// Where the login was submitted, as the user knows it: the page's host
  /// or the app's name.
  final String sourceName;

  final String username;
  final String password;

  /// The entry a "Change password" from Vault Health is repairing on this
  /// site, when the login was submitted within that fix.
  final String? fixEntryId;

  /// The page's host, set only when a browser whose package and signing
  /// certificate Vaultly trusts reported it.
  final String? host;

  /// The app's package, set only when [host] is not.
  final String? package;

  /// The host of the page [package] says it showed. Any app can say
  /// anything: it only narrows which entries this login may belong to.
  final String? claimedDomain;

  /// Whether the login was submitted on an unencrypted (`http`) page.
  final bool cleartext;
}

/// A site or app the user told Vaultly never to offer on.
@immutable
final class NeverOfferPlace {
  const NeverOfferPlace({required this.key, this.host, this.app});

  /// Names the place to [IAutofillBridge.offerAgain].
  final String key;

  /// The website, when it is one, or the page an app showed.
  final String? host;

  /// The app's name, when it is an app.
  final String? app;

  String get label => switch ((host, app)) {
        (final String host, final String app) => '$host in $app',
        (final String host, null) => host,
        (null, final String app) => app,
        (null, null) => throw StateError('A place names a site or an app'),
      };
}

/// Platform seam for the Android autofill flow. The real implementation
/// talks to Android over a MethodChannel; tests use a fake.
abstract interface class IAutofillBridge {
  /// The fill request this launch should answer, or null on a normal launch.
  Future<AutofillFillRequest?> pendingRequest();

  /// What to do with the pending request, given the unlocked vault.
  Future<AutofillPlan> plan(List<VaultEntry> entries);

  /// Hands [entry] back to Android, which fills the form and closes
  /// Vaultly. [belongsHere] makes the entry belong to the page or app from
  /// now on; without it the values are used this once.
  Future<void> complete(VaultEntry entry, {required bool belongsHere});

  /// Abandons the fill request and closes Vaultly.
  Future<void> cancel();

  /// Puts the generated [password] into the form's new-password fields and
  /// closes Vaultly.
  Future<void> useNewPassword(String password);

  /// Lists the site or app of the pending request as never to be offered,
  /// and closes Vaultly.
  Future<void> neverOfferHere();

  /// The sites and apps Vaultly never offers on.
  Future<List<NeverOfferPlace>> neverOffered();

  /// Takes the place named [key] off that list.
  Future<void> offerAgain(String key);

  /// The apps on the home screen, package name to label.
  Future<Map<String, String>> installedApps();

  /// The login this launch was started to save, or null.
  Future<CapturedLogin?> pendingSave();

  /// Drops the captured login and closes Vaultly. [message] is shown to the
  /// user on the way out; [entryId] is the entry that now holds the login,
  /// which is offered on that page or app from now on.
  Future<void> finishSave({String? message, String? entryId});

  /// Whether this device supports autofill at all (Android 8+).
  Future<bool> isSupported();

  /// Whether Vaultly is the device's current autofill provider.
  Future<bool> isEnabled();

  /// Opens the system screen where the user can pick Vaultly as the
  /// autofill provider. Returns false when the screen could not open.
  Future<bool> openSettings();

  /// Installed Chrome versions that keep autofill to themselves, package
  /// name to app name. Chrome asks Vaultly only after the user picks
  /// "Autofill using another service" in Chrome's own settings.
  Future<Map<String, String>> browsersNotUsingAutofill();

  /// Opens the settings screen of [package] with that choice. Returns
  /// false when this version has none.
  Future<bool> openBrowserSettings(String package);

  /// Forgets what the fill sheet remembered on this device: the entry
  /// chosen for each site or app, the never-offer list, and any armed fill
  /// session.
  Future<void> forgetFillState();
}

/// Talks to `AutofillChannel`. Every call degrades gracefully on platforms
/// without the channel (iOS, tests) instead of throwing.
final class MethodChannelAutofillBridge implements IAutofillBridge {
  const MethodChannelAutofillBridge();

  static const MethodChannel _channel = MethodChannel('vaultly/autofill');

  @override
  Future<AutofillFillRequest?> pendingRequest() async {
    final map = await _invoke<Map<Object?, Object?>>('getPendingRequest');
    if (map == null) return null;
    return AutofillFillRequest(
      targetLabel: map['targetLabel']! as String,
      form: FillForm.values.byName((map['form']! as String).toLowerCase()),
      cleartext: map['cleartext']! as bool,
      newPassword: map['newPassword']! as bool,
    );
  }

  @override
  Future<AutofillPlan> plan(List<VaultEntry> entries) async {
    final map = (await _channel.invokeMapMethod<String, Object?>('planFill', {
      'entries': jsonEncode([for (final e in entries) e.toJson()]),
    }))!;
    return AutofillPlan(
      fill: map['fill'] as String?,
      ranked: (map['ranked']! as List<Object?>).cast<String>(),
      answerable: (map['answerable']! as List<Object?>).cast<String>().toSet(),
    );
  }

  @override
  Future<void> complete(VaultEntry entry, {required bool belongsHere}) =>
      _channel.invokeMethod<void>('complete', {
        'entry': jsonEncode(entry.toJson()),
        'remember': belongsHere,
      });

  @override
  Future<void> cancel() => _invoke<void>('cancel');

  @override
  Future<void> useNewPassword(String password) =>
      _channel.invokeMethod<void>('useNewPassword', {'password': password});

  @override
  Future<void> neverOfferHere() =>
      _channel.invokeMethod<void>('neverOfferHere');

  @override
  Future<List<NeverOfferPlace>> neverOffered() async {
    final places =
        await _invoke<List<Object?>>('neverOffered') ?? const <Object?>[];
    return [
      for (final place in places.cast<Map<Object?, Object?>>())
        NeverOfferPlace(
          key: place['key']! as String,
          host: place['host'] as String?,
          app: place['app'] as String?,
        ),
    ];
  }

  @override
  Future<void> offerAgain(String key) =>
      _invoke<void>('offerAgain', {'key': key});

  @override
  Future<Map<String, String>> installedApps() async {
    final apps = await _invoke<Map<Object?, Object?>>('installedApps');
    return apps == null ? const {} : apps.cast<String, String>();
  }

  @override
  Future<CapturedLogin?> pendingSave() async {
    final map = await _invoke<Map<Object?, Object?>>('pendingSave');
    if (map == null) return null;
    return CapturedLogin(
      username: map['username']! as String,
      password: map['password'] as String,
      host: map['host'] as String?,
      package: map['package'] as String?,
      claimedDomain: map['claimedDomain'] as String?,
      cleartext: map['cleartext']! as bool,
      sourceName: map['sourceName']! as String,
      fixEntryId: map['fixEntryId'] as String?,
    );
  }

  @override
  Future<void> finishSave({String? message, String? entryId}) =>
      _invoke<void>('finishSave', {'message': message, 'entryId': entryId});

  @override
  Future<bool> isSupported() async =>
      await _invoke<bool>('isSupported') ?? false;

  @override
  Future<bool> isEnabled() async => await _invoke<bool>('isEnabled') ?? false;

  @override
  Future<bool> openSettings() async =>
      await _invoke<bool>('openSettings') ?? false;

  @override
  Future<Map<String, String>> browsersNotUsingAutofill() async {
    final map =
        await _invoke<Map<Object?, Object?>>('browsersNotUsingAutofill');
    return map == null ? const {} : map.cast<String, String>();
  }

  @override
  Future<bool> openBrowserSettings(String package) async =>
      await _invoke<bool>('openBrowserSettings', {'package': package}) ?? false;

  @override
  Future<void> forgetFillState() => _invoke<void>('forgetFillState');

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null; // Not on Android (or engine without the channel).
    } on PlatformException {
      return null;
    }
  }
}
