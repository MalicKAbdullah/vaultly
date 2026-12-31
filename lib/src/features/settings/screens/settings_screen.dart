import 'package:core_backup/core_backup.dart';
import 'package:core_star/core_star.dart';
import 'package:core_theme/core_theme.dart';
import 'package:core_ui/core_ui.dart';
import 'package:core_update/core_update.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:vaultkey/src/core/app_info.dart';
import 'package:vaultkey/src/core/appearance_provider.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/core/router/app_router.dart';
import 'package:vaultkey/src/core/ui/vault_ui.dart';
import 'package:vaultkey/src/features/auth/providers/auth_providers.dart';
import 'package:vaultkey/src/features/auth/widgets/identity_check.dart';
import 'package:vaultkey/src/features/passkeys/widgets/passkey_settings_section.dart';
import 'package:vaultkey/src/features/settings/screens/emergency_kit_screen.dart';
import 'package:vaultkey/src/features/settings/providers/settings_providers.dart';
import 'package:vaultkey/src/features/settings/widgets/autofill_section.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';

/// Settings: security, auto-backup, export/import, about, danger zone.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _toggleBiometrics(
    BuildContext context,
    WidgetRef ref,
    bool enable,
  ) async {
    final notifier = ref.read(biometricStateProvider.notifier);
    if (enable) {
      final ok = await notifier.enable();
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Biometric unlock was not enabled.'),
          ),
        );
      }
    } else {
      await notifier.disable();
    }
  }

  Future<void> _eraseAll(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Erase everything?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This permanently deletes every entry, your master '
              'password, and all settings on this device. Backups you '
              'exported are not touched.\n\nType DELETE to confirm.',
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'DELETE'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(context, controller.text.trim() == 'DELETE'),
            child: const Text('Erase everything'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (confirmed ?? false) {
      await ref.read(sessionProvider.notifier).eraseAll();
    }
  }

  Future<void> _recoveryKey(BuildContext context, WidgetRef ref) async {
    if (!await confirmVaultIdentity(
      context,
      ref,
      reason: 'Create a new recovery key',
    )) {
      return;
    }
    if (await ref.read(masterAuthServiceProvider).hasRecoveryKey()) {
      if (!context.mounted) return;
      final replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace your recovery key?'),
          content: const Text(
            'Your current recovery key will stop working. Recovery keys are '
            'never stored, so the current one cannot be shown again.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Create new key'),
            ),
          ],
        ),
      );
      if (replace != true) return;
    }
    ref.read(recoveryPromptProvider.notifier).state = RecoveryPrompt.show;
  }

  String _autoLockLabel(Duration d) =>
      d.inMinutes == 1 ? '1 minute' : '${d.inMinutes} minutes';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SuiteColors.of(context);
    final biometrics = ref.watch(biometricStateProvider).valueOrNull;
    final hasRecoveryKey = ref.watch(hasRecoveryKeyProvider).valueOrNull;
    final kitDate = ref.watch(emergencyKitDateProvider).valueOrNull;
    final autoLock = ref.watch(autoLockProvider);
    final supported = biometrics?.supported ?? false;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
          children: [
            const TabHeader(eyebrow: 'Vaultly', title: 'Settings'),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RowGroup(
                    children: [
                      AppearanceSetting(
                        controller: ref.watch(appearanceProvider),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const SectionHeader(title: 'Security'),
                  RowGroup(
                    separatorIndent: settingsRowIndent,
                    children: [
                      SettingsTile(
                        icon: Icons.fingerprint_rounded,
                        title: 'Biometric unlock',
                        subtitle: supported
                            ? 'Use fingerprint or face to unlock'
                            : 'Not available on this device',
                        trailing: Switch(
                          value: biometrics?.enabled ?? false,
                          onChanged: supported
                              ? (v) => _toggleBiometrics(context, ref, v)
                              : null,
                        ),
                      ),
                      SettingsTile(
                        icon: Icons.bolt_rounded,
                        title: 'Keep account ready',
                        subtitle:
                            'After you choose one, fill the next pages of '
                            'that sign-in in one tap for 2 minutes',
                        trailing: Switch(
                          value: ref
                                  .watch(fillSessionEnabledProvider)
                                  .valueOrNull ??
                              true,
                          onChanged: (v) async {
                            await ref
                                .read(fillSessionBridgeProvider)
                                .setEnabled(v);
                            ref.invalidate(fillSessionEnabledProvider);
                          },
                        ),
                      ),
                      SettingsTile(
                        icon: Icons.pin_outlined,
                        title: 'Copy 2FA code after filling',
                        subtitle: 'Puts the code on the clipboard for 30 '
                            'seconds after a password fill',
                        trailing: Switch(
                          value:
                              ref.watch(copyCodeEnabledProvider).valueOrNull ??
                                  false,
                          onChanged: (v) async {
                            await ref
                                .read(fillSessionBridgeProvider)
                                .setCopyCode(v);
                            ref.invalidate(copyCodeEnabledProvider);
                          },
                        ),
                      ),
                      PopupMenuButton<Duration>(
                        tooltip: 'Auto-lock',
                        initialValue: autoLock,
                        onSelected: (d) =>
                            ref.read(autoLockProvider.notifier).set(d),
                        itemBuilder: (context) => [
                          for (final choice in autoLockChoices)
                            PopupMenuItem(
                              value: choice,
                              child: Text(_autoLockLabel(choice)),
                            ),
                        ],
                        child: SettingsTile(
                          icon: Icons.timer_outlined,
                          title: 'Auto-lock',
                          subtitle:
                              'After ${_autoLockLabel(autoLock)} of inactivity',
                          trailing: Icon(
                            Icons.unfold_more_rounded,
                            color: c.textTertiary,
                          ),
                        ),
                      ),
                      SettingsTile(
                        icon: Icons.password_rounded,
                        title: 'Change master password',
                        onTap: () =>
                            context.push(AppRoutes.changeMasterPassword),
                      ),
                      SettingsTile(
                        icon: Icons.key_rounded,
                        title: 'Recovery key',
                        subtitle: switch (hasRecoveryKey) {
                          true => 'Set · create a new one if you lost it',
                          false =>
                            'Not set · needed if you forget your password',
                          null => null,
                        },
                        onTap: () => _recoveryKey(context, ref),
                      ),
                      // Printing goes through Android's PrintManager.
                      if (defaultTargetPlatform == TargetPlatform.android)
                        SettingsTile(
                          icon: Icons.print_outlined,
                          title: 'Emergency kit',
                          subtitle: switch (kitDate) {
                            final DateTime d =>
                              'Printed ${DateFormat('d MMM yyyy').format(d)}',
                            null => 'Print your recovery key and backup steps',
                          },
                          onTap: () => context.push(AppRoutes.emergencyKit),
                        ),
                    ],
                  ),
                  // Hides itself entirely on devices without autofill (iOS).
                  const AutofillSection(),
                  const PasskeySettingsSection(),
                  const SizedBox(height: AppSpacing.lg),
                  const SectionHeader(
                    title: 'Auto-backup',
                    subtitle: 'An encrypted copy, saved on a schedule',
                  ),
                  _Panel(
                    child: AutoBackupSection(
                      service: ref.watch(autoBackupServiceProvider),
                      producer: ref.watch(vaultBackupProducerProvider),
                      onRevealGate: () => confirmVaultIdentity(
                        context,
                        ref,
                        reason: 'Show your backup passphrase',
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const SectionHeader(title: 'Your data'),
                  RowGroup(
                    separatorIndent: settingsRowIndent,
                    children: [
                      SettingsTile(
                        icon: Icons.upload_rounded,
                        title: 'Export',
                        subtitle: 'Encrypted backup or CSV',
                        onTap: () => context.push(AppRoutes.export),
                      ),
                      SettingsTile(
                        icon: Icons.download_rounded,
                        title: 'Import',
                        subtitle: 'A backup, another password manager, '
                            'or Google Authenticator',
                        onTap: () => context.push(AppRoutes.import),
                      ),
                      SettingsTile(
                        icon: Icons.sync_rounded,
                        title: 'Sync devices',
                        subtitle: 'Keep your phones in step over Wi-Fi',
                        onTap: () => context.push(AppRoutes.sync),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const SectionHeader(
                    title: storeBuild ? 'About' : 'Updates and about',
                  ),
                  RowGroup(
                    separatorIndent: settingsRowIndent,
                    children: [
                      SettingsTile(
                        icon: Icons.new_releases_rounded,
                        title: "What's new",
                        subtitle: 'Changes in each version',
                        onTap: () =>
                            openWhatsNew(context, AppInfo.whatsNewAsset),
                      ),
                      if (!storeBuild) const UpdateSection(),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  RowGroup(
                    children: [StarTile(prompt: ref.watch(starPromptProvider))],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const SectionHeader(title: 'Danger zone'),
                  RowGroup(
                    children: [
                      SettingsTile(
                        icon: Icons.delete_forever_outlined,
                        iconColor: c.negative,
                        title: 'Erase all data',
                        subtitle: 'Deletes every entry on this device',
                        onTap: () => _eraseAll(context, ref),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xxl),
                  const _About(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Separator inset for a `SettingsTile` row (36 px badge).
const double settingsRowIndent = 66;

/// A card surface for a shared section that renders its own rows.
class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = SuiteColors.of(context);
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        side: BorderSide(color: c.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: child,
      ),
    );
  }
}

class _About extends ConsumerWidget {
  const _About();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SuiteColors.of(context);
    return Column(
      children: [
        const SuiteAppIcon(app: SuiteApp.vaultly, size: 56),
        const SizedBox(height: AppSpacing.smd),
        Text(
          AppInfo.name,
          style: AppTextStyles.h3.copyWith(color: c.textPrimary),
        ),
        Text(
          'Version ${ref.watch(appVersionProvider).valueOrNull ?? ''}',
          style: AppTextStyles.bodySmall.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: AppSpacing.smd),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Text(
            'Your passwords are stored only on your devices, protected '
            'by encryption. Network use is limited to '
            '${storeBuild ? '' : 'the optional update check, '}reading a '
            "website's public app-link file when an app asks for a passkey "
            'and, when you sync, the encrypted link between your paired '
            'devices on the same Wi-Fi.',
            textAlign: TextAlign.center,
            style: AppTextStyles.bodySmall.copyWith(color: c.textSecondary),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const SuiteEndorsement(),
      ],
    );
  }
}

/// "Check for updates on open" toggle + a manual "Check now", backed by
/// core_update. On by default. Absent from store builds.
class UpdateSection extends ConsumerStatefulWidget {
  const UpdateSection({super.key});

  @override
  ConsumerState<UpdateSection> createState() => _UpdateSectionState();
}

class _UpdateSectionState extends ConsumerState<UpdateSection> {
  bool _checking = false;

  Future<void> _checkNow() async {
    setState(() => _checking = true);
    final result = await ref.read(updateServiceProvider).check();
    if (!mounted) return;
    setState(() => _checking = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(updateCheckMessage(result)),
        action: switch (result) {
          UpdateAvailable(:final info) => SnackBarAction(
              label: 'Update',
              onPressed: () =>
                  ref.read(updateServiceProvider).openDownload(info),
            ),
          UpToDate() || UpdateCheckFailed() => null,
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final autoCheck = ref.watch(updateAutoCheckProvider).valueOrNull ?? true;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsTile(
          icon: Icons.system_update_alt_rounded,
          title: 'Check on open',
          subtitle: 'Looks on GitHub. Nothing is uploaded.',
          trailing: Switch(
            value: autoCheck,
            onChanged: (v) async {
              await ref.read(secureStorageProvider).write(
                    key: updateAutoCheckKey,
                    value: v ? 'true' : 'false',
                  );
              ref.invalidate(updateAutoCheckProvider);
              ref.invalidate(updateCheckProvider);
            },
          ),
        ),
        const Divider(height: 1, indent: settingsRowIndent),
        SettingsTile(
          icon: Icons.refresh_rounded,
          title: 'Check now',
          trailing: _checking
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: _checking ? null : _checkNow,
        ),
      ],
    );
  }
}
