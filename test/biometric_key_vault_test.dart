import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/interfaces/biometric_key_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = 'vaultly/biometric_key';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMessageHandler(channel, null));

  test('a released key can be zeroed when the session locks', () async {
    final key = Uint8List.fromList(List.generate(32, (i) => i + 1));
    // The engine hands replies over in a read-only buffer.
    messenger.setMockMessageHandler(channel, (_) async {
      final reply = const StandardMethodCodec()
          .encodeSuccessEnvelope({'status': 'released', 'key': key});
      return reply.asUnmodifiableView();
    });

    final release =
        await const AndroidKeystoreKeyVault().release(reason: 'Unlock');

    final released = (release as KeyReleased).key;
    expect(released, key);
    released.fillRange(0, released.length, 0);
    expect(released.every((b) => b == 0), isTrue);
  });
}
