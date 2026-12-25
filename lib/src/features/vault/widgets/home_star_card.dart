import 'package:core_star/core_star.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/features/autofill/providers/autofill_providers.dart';
import 'package:vaultkey/src/features/vault/providers/star_ready_provider.dart';

/// The star card on the vault list, fed a current reading of autofill.
class HomeStarCard extends ConsumerStatefulWidget {
  const HomeStarCard({super.key});

  @override
  ConsumerState<HomeStarCard> createState() => _HomeStarCardState();
}

class _HomeStarCardState extends ConsumerState<HomeStarCard>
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
    // The phone's and Chrome's autofill settings can change while the app is
    // away.
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(autofillStatusProvider);
    }
  }

  @override
  Widget build(BuildContext context) => StarCard(
        prompt: ref.watch(starPromptProvider),
        ready: ref.watch(starReadyProvider),
      );
}
