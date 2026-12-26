/// One place a login is saved for: a website (a host or URL) or an Android
/// app, written `androidapp://<package>`.
abstract final class EntryAddress {
  static const String appScheme = 'androidapp://';

  static String forApp(String package) => '$appScheme$package';

  /// The package of an app's address; null for a website.
  static String? appPackage(String address) =>
      address.toLowerCase().startsWith(appScheme)
          ? address.substring(appScheme.length)
          : null;

  static bool isWebsite(String address) => appPackage(address) == null;

  /// What to call the app of [package]: its label in [apps], or the package
  /// itself for an app that is not installed.
  static String appName(Map<String, String> apps, String package) =>
      apps.containsKey(package) ? apps[package]! : package;

  /// [addresses] as an entry keeps them: trimmed, without blanks and
  /// repeats, in the order given.
  static List<String> clean(Iterable<String> addresses) => {
        for (final address in addresses)
          if (address.trim().isNotEmpty) address.trim(),
      }.toList();
}
