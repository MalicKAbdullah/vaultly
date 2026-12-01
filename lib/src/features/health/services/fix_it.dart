import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/features/health/services/change_password_url.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

/// "Change password" on a Vault Health row: keeps the entry ready to fill
/// (its current password is the first thing the site asks for), marks it as
/// the entry being fixed, and opens the site's change-password page. Returns
/// false for an entry with no website.
///
/// The fix is held natively: the save request for the new password opens a
/// fresh Flutter engine, which cannot see this one's state.
Future<bool> startFix(WidgetRef ref, VaultEntry entry) async {
  final url = ChangePasswordUrl.forEntry(entry.url);
  if (url == null) return false;
  final totp = entry.totp;
  final bridge = ref.read(fillSessionBridgeProvider);
  await bridge.arm(
    entryId: entry.id,
    title: entry.title,
    username: entry.username,
    password: entry.password,
    url: entry.url,
    totp: totp == null
        ? null
        : {
            'secret': totp.secret,
            'algorithm': totp.algorithm.label,
            'digits': totp.digits,
            'period': totp.period,
          },
  );
  await bridge.startFix(entryId: entry.id, url: entry.url);
  await launchUrl(url, mode: LaunchMode.externalApplication);
  return true;
}
