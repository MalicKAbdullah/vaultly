import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/features/settings/widgets/autofill_section.dart';

import '../fakes/fakes.dart';

void main() {
  testWidgets('each visit shows whether Chrome uses Vaultly now',
      (tester) async {
    final bridge = FakeAutofillBridge(enabled: true);
    final container = ProviderContainer(
      overrides: [autofillBridgeProvider.overrideWithValue(bridge)],
    );
    addTearDown(container.dispose);

    Future<void> show(Widget child) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: Scaffold(body: child)),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(const AutofillSection());
    expect(find.text('Chrome is not using Vaultly yet'), findsNothing);

    // The switch changes while another screen, or the lock, is showing.
    await show(const SizedBox());
    bridge.browsers = {'com.android.chrome': 'Chrome'};
    await show(const AutofillSection());
    expect(find.text('Chrome is not using Vaultly yet'), findsOneWidget);
    expect(find.text('Open Chrome settings'), findsOneWidget);
  });
}
