import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/features/sync/crypto/frame_channel.dart';
import 'package:vaultkey/src/features/sync/services/sync_network.dart';

void main() {
  Future<(FrameChannel, FrameChannel)> connected() async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final incoming = server.first;
    final near = await Socket.connect(server.address, server.port);
    return (
      SyncNetwork.channelFor(near),
      SyncNetwork.channelFor(await incoming),
    );
  }

  test('the last message arrives when the sender leaves with mail unread',
      () async {
    for (var i = 0; i < 200; i++) {
      final (leaving, staying) = await connected();
      staying.send(utf8.encode('match'));
      leaving.send(utf8.encode('cancel'));
      await leaving.close();
      await Future<void>.delayed(const Duration(milliseconds: 2));

      expect(utf8.decode(await staying.receive()), 'cancel', reason: 'run $i');
      await staying.close();
    }
  });

  test('answering a device that has just left is not an error', () async {
    for (var i = 0; i < 50; i++) {
      final (leaving, staying) = await connected();
      leaving.send(utf8.encode('cancel'));
      final left = leaving.close();
      for (var n = 0; n < 5; n++) {
        staying.send(utf8.encode('match'));
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }

      expect(utf8.decode(await staying.receive()), 'cancel', reason: 'run $i');
      await staying.close();
      await left;
    }
  });
}
