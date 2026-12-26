import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vaultkey/src/core/di.dart';
import 'package:vaultkey/src/core/storage_keys.dart';
import 'package:vaultkey/src/features/generator/models/generator_options.dart';

/// The generator's settings, kept so that every place it appears, autofill
/// included, makes the same kind of password.
final generatorOptionsProvider =
    AsyncNotifierProvider<GeneratorOptionsNotifier, GeneratorOptions>(
  GeneratorOptionsNotifier.new,
);

final class GeneratorOptionsNotifier extends AsyncNotifier<GeneratorOptions> {
  @override
  Future<GeneratorOptions> build() async {
    final stored = await ref
        .watch(secureStorageProvider)
        .read(key: VaultKeyKeys.generatorOptions);
    return stored == null
        ? const GeneratorOptions()
        : GeneratorOptions.fromJson(
            jsonDecode(stored) as Map<String, dynamic>,
          );
  }

  Future<void> set(GeneratorOptions options) {
    state = AsyncData(options);
    return ref.read(secureStorageProvider).write(
          key: VaultKeyKeys.generatorOptions,
          value: jsonEncode(options.toJson()),
        );
  }
}
