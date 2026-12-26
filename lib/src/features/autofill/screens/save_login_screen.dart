import 'package:core_theme/core_theme.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/features/autofill/providers/autofill_providers.dart';
import 'package:vaultkey/src/features/autofill/services/login_capture.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';
import 'package:vaultkey/src/features/vault/providers/vault_providers.dart';

/// The screen for a login captured by an autofill save request.
class SaveLoginScreen extends ConsumerWidget {
  const SaveLoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final login = ref.watch(pendingSaveProvider).valueOrNull;
    if (login == null) return const Scaffold(body: SizedBox.shrink());
    return LoginCaptureView(
      login: login,
      onFinish: (message, entryId) => ref
          .read(pendingSaveProvider.notifier)
          .finish(message: message, entryId: entryId),
    );
  }
}

/// Asks whether to keep a login the user just submitted in another app or
/// a browser: save it, update the saved password, or leave it. [onFinish]
/// closes the request, with a message and the entry that holds the login
/// when the vault has it.
class LoginCaptureView extends ConsumerStatefulWidget {
  const LoginCaptureView({
    required this.login,
    required this.onFinish,
    super.key,
  });

  final CapturedLogin login;
  final Future<void> Function(String? message, String? entryId) onFinish;

  @override
  ConsumerState<LoginCaptureView> createState() => _LoginCaptureViewState();
}

class _LoginCaptureViewState extends ConsumerState<LoginCaptureView> {
  bool _busy = false;
  String? _error;

  /// The account, asked for when the page never showed it: a login saved
  /// without one cannot be told apart from the next.
  late final _username = TextEditingController(text: widget.login.username);

  @override
  void dispose() {
    _username.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String> Function() action, String message) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final String entryId;
    try {
      entryId = await action();
    } on Exception catch (e) {
      // The vault file was not written, so nothing changed: say so and let
      // the user try again or leave.
      if (mounted) setState(() => _error = 'Vaultly could not save this. $e');
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await widget.onFinish(message, entryId);
  }

  @override
  Widget build(BuildContext context) {
    final c = SuiteColors.of(context);
    final login = widget.login;
    final entries = ref.watch(vaultEntriesProvider).valueOrNull;
    final lookup = ref.watch(
      entriesForPlaceProvider(
        (
          domain: login.host,
          package: login.package,
          claimedDomain: login.claimedDomain,
          cleartext: login.cleartext,
        ),
      ),
    );
    if (lookup.hasError) {
      // Without knowing what is saved here, saving could duplicate a login.
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            child: AppEmptyState(
              icon: Icons.error_outline_rounded,
              title: 'Vaultly could not check your saved logins',
              message: 'Nothing was saved. Add this login in Vaultly instead.',
              action: VaultButton(
                label: 'Close',
                isFullWidth: false,
                onPressed: () => widget.onFinish(null, null),
              ),
            ),
          ),
        ),
      );
    }
    final belongingHere = lookup.valueOrNull;
    if (entries == null || belongingHere == null) {
      return const Scaffold(body: SizedBox.shrink());
    }
    final decision = LoginCapture.decide(
      login,
      entries: entries,
      belongingHere: belongingHere,
    );
    final site = login.sourceName;

    final (String title, String? action, String message) = switch (decision) {
      AlreadySaved() => ('Already saved', null, ''),
      UpdatePassword(:final entry) => (
          'Update ${entry.title}?',
          'Update',
          'Password updated',
        ),
      SaveNew() => ('Save password to Vaultly?', 'Save', 'Saved to Vaultly'),
    };

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Not now',
          icon: const Icon(Icons.close),
          onPressed: _busy ? null : () => widget.onFinish(null, null),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: AppTextStyles.h1),
              const SizedBox(height: AppSpacing.sm),
              Text(
                site,
                style:
                    AppTextStyles.bodyMedium.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: AppSpacing.lg),
              if (decision is SaveNew && login.username.isEmpty) ...[
                AppTextField(
                  controller: _username,
                  label: 'Username or email',
                  hint: 'The page did not show which account this is',
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              RowGroup(
                separatorIndent: AppSpacing.mdl,
                children: [
                  if (login.username.isNotEmpty)
                    AppListRow(title: 'Username', subtitle: login.username),
                  const AppListRow(title: 'Password', subtitle: '••••••••'),
                ],
              ),
              if (_error case final error?) ...[
                const SizedBox(height: AppSpacing.lg),
                AppBanner(
                  kind: BannerKind.error,
                  title: 'Not saved',
                  message: error,
                ),
              ],
              const Spacer(),
              if (action != null) ...[
                VaultButton(
                  label: action,
                  onPressed: _busy
                      ? null
                      : () => _run(() => _apply(decision, login), message),
                ),
                const SizedBox(height: AppSpacing.smd),
              ],
              VaultButton(
                label: action == null ? 'Done' : 'Not now',
                variant: action == null
                    ? VaultButtonVariant.primary
                    : VaultButtonVariant.secondary,
                onPressed: _busy
                    ? null
                    : () => switch (decision) {
                          AlreadySaved(:final entry) =>
                            widget.onFinish('Already saved', entry.id),
                          _ => widget.onFinish(null, null),
                        },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Writes the decision to the vault and returns the entry that holds the
  /// login.
  Future<String> _apply(CaptureDecision decision, CapturedLogin login) async {
    final vault = ref.read(vaultEntriesProvider.notifier);
    switch (decision) {
      case AlreadySaved(:final entry):
        return entry.id;
      case UpdatePassword(:final entry):
        await vault.updatePassword(entry.id, login.password);
        if (entry.id == login.fixEntryId) {
          await ref.read(fillSessionBridgeProvider).endFix();
        }
        return entry.id;
      case SaveNew(:final title, :final url):
        final entry = await vault.create(
          title: title,
          username: _username.text.trim(),
          password: login.password,
          urls: [url],
          notes: '',
          category: EntryCategory.login,
        );
        return entry.id;
    }
  }
}
