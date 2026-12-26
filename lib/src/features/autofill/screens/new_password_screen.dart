import 'package:core_theme/core_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/features/autofill/providers/autofill_providers.dart';
import 'package:vaultkey/src/features/generator/widgets/generator_panel.dart';

/// The generator, opened over a sign-up or change-password form. It reads
/// nothing from the vault, so it needs no unlock; Android offers to save the
/// login once the form is submitted.
class NewPasswordScreen extends ConsumerWidget {
  const NewPasswordScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = ref.watch(autofillRequestProvider).valueOrNull;
    if (request == null) return const Scaffold(body: SizedBox.shrink());
    final bridge = ref.read(autofillBridgeProvider);
    final c = SuiteColors.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Create a password'),
        leading: IconButton(
          tooltip: 'Cancel',
          icon: const Icon(Icons.close),
          onPressed: bridge.cancel,
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'For ${request.targetLabel}. After you submit the form, '
                'Android asks to save it to Vaultly.',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              GeneratorPanel(onUse: bridge.useNewPassword),
              const SizedBox(height: AppSpacing.smd),
              TextButton(
                onPressed: bridge.neverOfferHere,
                child: const Text('Never offer here'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
