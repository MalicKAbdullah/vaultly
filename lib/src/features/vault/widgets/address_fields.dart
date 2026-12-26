import 'package:core_theme/core_theme.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vaultkey/src/features/autofill/providers/autofill_providers.dart';
import 'package:vaultkey/src/features/vault/models/entry_address.dart';

/// One website or app being edited. A website is typed; an app is picked.
final class AddressRow {
  AddressRow(String address)
      : controller = TextEditingController(text: address),
        isApp = !EntryAddress.isWebsite(address);

  final TextEditingController controller;
  final bool isApp;
}

/// The websites and apps of one login, the main one first.
class AddressFields extends ConsumerWidget {
  const AddressFields({
    required this.rows,
    required this.onAdd,
    required this.onRemove,
    required this.onChanged,
    super.key,
  });

  final List<AddressRow> rows;
  final ValueChanged<String> onAdd;
  final ValueChanged<AddressRow> onRemove;
  final VoidCallback onChanged;

  Future<void> _addApp(BuildContext context) async {
    final package = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AppPicker(),
    );
    if (package != null) onAdd(EntryAddress.forApp(package));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SuiteColors.of(context);
    final apps = ref.watch(installedAppsProvider).valueOrNull ?? const {};
    final several =
        EntryAddress.clean(rows.map((r) => r.controller.text)).length > 1;
    Widget remove(AddressRow row) => IconButton(
          tooltip: row.isApp ? 'Remove app' : 'Remove website',
          icon: Icon(Icons.close_rounded, color: c.textSecondary),
          onPressed: () => onRemove(row),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in rows) ...[
          if (row.isApp)
            VaultCard(
              child: Row(
                children: [
                  Icon(Icons.android_rounded, color: c.textSecondary),
                  const SizedBox(width: AppSpacing.smd),
                  Expanded(
                    child: Text(
                      EntryAddress.appName(
                        apps,
                        EntryAddress.appPackage(row.controller.text)!,
                      ),
                      style: AppTextStyles.body.copyWith(color: c.textPrimary),
                    ),
                  ),
                  remove(row),
                ],
              ),
            )
          else
            Row(
              key: ObjectKey(row),
              children: [
                Expanded(
                  child: AppTextField(
                    label: 'Website',
                    controller: row.controller,
                    hint: 'example.com',
                    keyboardType: TextInputType.url,
                    prefixIcon: Icons.language_rounded,
                    onChanged: (_) => onChanged(),
                  ),
                ),
                if (rows.length > 1) remove(row),
              ],
            ),
          const SizedBox(height: AppSpacing.smd),
        ],
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            TextButton.icon(
              onPressed: () => onAdd(''),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add website'),
            ),
            TextButton.icon(
              onPressed: () => _addApp(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add app'),
            ),
          ],
        ),
        if (several)
          Text(
            'Other phones need Vaultly 1.14.0 or newer to sync, restore or '
            'receive this login.',
            style: AppTextStyles.bodySmall.copyWith(color: c.textSecondary),
          ),
      ],
    );
  }
}

/// The installed apps, with a search box.
class _AppPicker extends ConsumerStatefulWidget {
  const _AppPicker();

  @override
  ConsumerState<_AppPicker> createState() => _AppPickerState();
}

class _AppPickerState extends ConsumerState<_AppPicker> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final apps = ref.watch(installedAppsProvider).valueOrNull;
    final needle = _search.trim().toLowerCase();
    final shown = [
      if (apps != null)
        for (final app in apps.entries)
          if (app.value.toLowerCase().contains(needle) ||
              app.key.toLowerCase().contains(needle))
            app,
    ]..sort(
        (a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()),
      );
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
              ),
              child: AppSearchField(
                hint: 'Search apps',
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            Expanded(
              child: apps == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, i) => ListTile(
                        title: Text(shown[i].value),
                        subtitle: Text(shown[i].key),
                        onTap: () => Navigator.pop(context, shown[i].key),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
