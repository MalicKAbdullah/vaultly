import 'package:core_theme/core_theme.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/core/ui/vault_ui.dart';
import 'package:vaultkey/src/features/autofill/providers/autofill_providers.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';

/// Answers a fill request after a master-password unlock, with the same
/// decisions as the fingerprint sheet: the only entry that belongs to the
/// page or app fills straight away, several are listed, and the rest of the
/// vault stays behind the search box.
class AutofillPickerScreen extends ConsumerStatefulWidget {
  const AutofillPickerScreen({super.key});

  @override
  ConsumerState<AutofillPickerScreen> createState() =>
      _AutofillPickerScreenState();
}

/// How to use an entry that is not saved for the page or app asking.
enum _UseHere { always, once }

class _AutofillPickerScreenState extends ConsumerState<AutofillPickerScreen> {
  String _search = '';
  bool _busy = false;

  Future<void> _fill(VaultEntry entry, {required bool belongsHere}) async {
    if (_busy) return;
    setState(() => _busy = true);
    // Android finishes the activity; nothing more to do here.
    await ref
        .read(autofillRequestProvider.notifier)
        .complete(entry, belongsHere: belongsHere);
  }

  Future<void> _pick(
    VaultEntry entry,
    AutofillPlan plan,
    AutofillFillRequest request,
  ) async {
    if (plan.ranked.contains(entry.id)) {
      return _fill(entry, belongsHere: true);
    }
    final use = await showDialog<_UseHere>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Use ${entry.title} here?'),
        content: Text(
          '${entry.urls.isEmpty ? 'It does not say which site it is for.' : 'It is saved for ${entry.urls.join(', ')}.'}'
          ' Fill it only if you trust ${request.targetLabel}.'
          '${request.cleartext ? ' This page is not encrypted: others on the network could read what you fill.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _UseHere.once),
            child: const Text('Use once'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _UseHere.always),
            child: const Text('Always use here'),
          ),
        ],
      ),
    );
    if (use != null && mounted) {
      await _fill(entry, belongsHere: use == _UseHere.always);
    }
  }

  Future<void> _cancel() => ref.read(autofillRequestProvider.notifier).cancel();

  @override
  Widget build(BuildContext context) {
    final request = ref.watch(autofillRequestProvider).valueOrNull;
    final entries = ref.watch(vaultEntriesProvider).valueOrNull;
    // The request is gone once it is answered, just before Android closes
    // Vaultly.
    if (request == null || entries == null) {
      return const Scaffold(body: SizedBox.shrink());
    }
    final byId = {for (final e in entries) e.id: e};
    ref.listen(autofillPlanProvider, (_, next) {
      final only = next.valueOrNull?.fill;
      if (only != null) _fill(byId[only]!, belongsHere: true);
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(
          switch (request.form) {
            FillForm.login => 'Fill a login',
            FillForm.card => 'Fill a card',
            FillForm.address => 'Fill an address',
          },
        ),
        leading: IconButton(
          tooltip: 'Cancel',
          icon: const Icon(Icons.close),
          onPressed: _cancel,
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: TextButton(
          onPressed: ref.read(autofillBridgeProvider).neverOfferHere,
          child: const Text('Never offer here'),
        ),
      ),
      body: ref.watch(autofillPlanProvider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => const Padding(
              padding: EdgeInsets.all(AppSpacing.gutter),
              child: AppEmptyState(
                icon: Icons.error_outline_rounded,
                title: 'Vaultly could not answer this',
                message: 'Close it and tap the field again.',
              ),
            ),
            data: (plan) => plan.fill != null
                ? const Center(child: CircularProgressIndicator())
                : _choices(context, request, plan, byId),
          ),
    );
  }

  Widget _choices(
    BuildContext context,
    AutofillFillRequest request,
    AutofillPlan plan,
    Map<String, VaultEntry> byId,
  ) {
    final c = SuiteColors.of(context);
    final needle = _search.trim().toLowerCase();
    final shown = needle.isEmpty
        ? [for (final id in plan.ranked) byId[id]!]
        : [
            for (final e in byId.values)
              if (plan.answerable.contains(e.id) &&
                  (e.title.toLowerCase().contains(needle) ||
                      e.username.toLowerCase().contains(needle) ||
                      e.urls.any((a) => a.toLowerCase().contains(needle))))
                e,
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            AppSpacing.xs,
            AppSpacing.gutter,
            0,
          ),
          child: Text(
            'Choose what to fill into ${request.targetLabel}.',
            style: AppTextStyles.bodyMedium.copyWith(color: c.textSecondary),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(AppSpacing.gutter),
          child: AppSearchField(
            hint: 'Search your vault',
            onChanged: (v) => setState(() => _search = v),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(AppSpacing.gutter),
                  child: AppEmptyState(
                    icon: Icons.search_off_rounded,
                    title: needle.isNotEmpty
                        ? 'Nothing matches'
                        : switch (request.form) {
                            FillForm.login =>
                              'No login saved for ${request.targetLabel}',
                            FillForm.card => 'No card saved yet',
                            FillForm.address => 'No identity saved yet',
                          },
                    message: needle.isNotEmpty
                        ? 'Try another name, username or website.'
                        : switch (request.form) {
                            FillForm.login =>
                              'Search your vault to use another one.',
                            FillForm.card ||
                            FillForm.address =>
                              'Add one in Vaultly to fill it here.',
                          },
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter,
                    0,
                    AppSpacing.gutter,
                    AppSpacing.lg,
                  ),
                  children: [
                    RowGroup(
                      separatorIndent: 72,
                      children: [
                        for (final entry in shown)
                          AppListRow(
                            leading: EntryAvatar(entry: entry, size: 42),
                            title: entry.title,
                            subtitle: [
                              if (entry.username.isNotEmpty) entry.username,
                              ...entry.urls,
                            ].join(' · '),
                            showChevron: true,
                            onTap: () => _pick(entry, plan, request),
                          ),
                      ],
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
