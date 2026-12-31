import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Static app identity constants.
abstract final class AppInfo {
  static const String name = 'Vaultly';

  /// The GitHub repository: releases to update from, and the page to star.
  static const String owner = 'MalicKAbdullah';
  static const String repo = 'vaultly';

  /// The history of what changed, shipped in the app.
  static const String whatsNewAsset = 'assets/whats_new.md';
}

/// Installed app version from the platform (pubspec `version`), read once.
final appVersionProvider = FutureProvider<String>(
  (ref) async => (await PackageInfo.fromPlatform()).version,
);
