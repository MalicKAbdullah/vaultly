import 'package:core_theme/core_theme.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/features/autofill/providers/autofill_providers.dart';

/// Settings card for the Android autofill feature: what it does, whether
/// it is on, and a button to the system screen where it is turned on.
/// Renders nothing on devices without autofill (e.g. iOS).
class AutofillSection extends ConsumerStatefulWidget {
  const AutofillSection({super.key});

  @override
  ConsumerState<AutofillSection> createState() => _AutofillSectionState();
}

class _AutofillSectionState extends ConsumerState<AutofillSection>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from the system settings screen — re-check the state.
    if (state == AppLifecycleState.resumed) {
      ref
        ..invalidate(autofillStatusProvider)
        ..invalidate(neverOfferedProvider);
    }
  }

  Future<void> _openSettings() async {
    final opened = await ref.read(autofillBridgeProvider).openSettings();
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open the system settings screen.'),
        ),
      );
    }
  }

  Future<void> _openBrowserSettings(String package, String name) async {
    final opened =
        await ref.read(autofillBridgeProvider).openBrowserSettings(package);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'In $name, open Settings, then Autofill services, and choose '
            '"Autofill using another service".',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(autofillStatusProvider).valueOrNull;
    if (status == null || !status.supported) return const SizedBox.shrink();

    final c = SuiteColors.of(context);
    final enabled = status.enabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.lg),
        const SectionHeader(title: 'Autofill'),
        // Until this is done, the browser never asks Vaultly and suggests
        // whatever was typed into it before.
        for (final MapEntry(key: package, value: name)
            in status.browsersToSetUp.entries) ...[
          AppBanner(
            kind: BannerKind.warning,
            icon: Icons.public_rounded,
            title: '$name is not using Vaultly yet',
            message: 'In $name, choose "Autofill using another service", then '
                'restart it. Until then $name shows its own suggestions, such '
                'as email addresses you typed before.',
          ),
          const SizedBox(height: AppSpacing.sm),
          VaultButton(
            compact: true,
            icon: Icons.open_in_new_rounded,
            label: 'Open $name settings',
            onPressed: () => _openBrowserSettings(package, name),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        RowGroup(
          separatorIndent: AppSpacing.md,
          children: [
            AppListRow(
              leading: IconBadge(
                icon: Icons.edit_note_rounded,
                color: enabled ? c.positive : null,
                size: 36,
              ),
              title: 'Fill passwords in other apps',
              subtitle: enabled ? 'On' : 'Off',
              trailing: enabled
                  ? Icon(Icons.check_circle_rounded, color: c.positive)
                  : null,
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    enabled
                        ? 'Tap a login field, then "Vaultly" above the '
                            'keyboard or below the field.'
                        : 'Turn it on to fill logins in apps and websites '
                            'without copying and pasting.',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.smd),
                  VaultButton(
                    compact: true,
                    variant: enabled
                        ? VaultButtonVariant.secondary
                        : VaultButtonVariant.primary,
                    icon: Icons.open_in_new_rounded,
                    label: enabled
                        ? 'Manage in system settings'
                        : 'Turn on in system settings',
                    onPressed: _openSettings,
                  ),
                ],
              ),
            ),
          ],
        ),
        ..._neverOffered(c),
      ],
    );
  }

  /// The "Never offer here" choices, each with a way back.
  List<Widget> _neverOffered(SuiteColors c) {
    final places = ref.watch(neverOfferedProvider).valueOrNull;
    if (places == null || places.isEmpty) return const [];
    return [
      const SizedBox(height: AppSpacing.md),
      const SectionHeader(title: 'Never offer on'),
      RowGroup(
        separatorIndent: AppSpacing.md,
        children: [
          for (final place in places)
            AppListRow(
              title: place.label,
              trailing: IconButton(
                tooltip: 'Offer on ${place.label} again',
                icon: Icon(Icons.close_rounded, color: c.textSecondary),
                onPressed: () async {
                  await ref.read(autofillBridgeProvider).offerAgain(place.key);
                  ref.invalidate(neverOfferedProvider);
                },
              ),
            ),
        ],
      ),
    ];
  }
}
