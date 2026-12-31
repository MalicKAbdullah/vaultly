import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Android's network service discovery, behind the `nsd` plugin's channel:
/// records what was announced and lets a test make a device appear.
final class FakeNsd {
  static const _channel = 'com.haberey/nsd';
  static const _codec = StandardMethodCodec();

  /// The port of the latest announcement, while it is up.
  int? announcedPort;
  String? _discovery;

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void install() {
    _messenger.setMockMethodCallHandler(const MethodChannel(_channel),
        (call) async {
      final args = Map<String, Object?>.from(call.arguments as Map);
      final handle = args['handle']! as String;
      switch (call.method) {
        case 'register':
          announcedPort = args['service.port']! as int;
          _reply('onRegistrationSuccessful', args);
        case 'unregister':
          announcedPort = null;
          _reply('onUnregistrationSuccessful', {'handle': handle});
        case 'startDiscovery':
          _discovery = handle;
          _reply('onDiscoveryStartSuccessful', {'handle': handle});
        case 'stopDiscovery':
          _discovery = null;
          _reply('onDiscoveryStopSuccessful', {'handle': handle});
        case 'resolve':
          _reply('onResolveSuccessful', args);
      }
      return null;
    });
  }

  void uninstall() => _messenger.setMockMethodCallHandler(
        const MethodChannel(_channel),
        null,
      );

  /// A device with [deviceId] appears on the network at this machine's
  /// [port].
  void appear(String deviceId, int port) => _reply('onServiceDiscovered', {
        'handle': _discovery,
        'service.name': 'Vaultly $deviceId',
        'service.type': '_vaultly._tcp',
        'service.host': '127.0.0.1',
        'service.port': port,
        'service.txt': {'id': Uint8List.fromList(utf8.encode(deviceId))},
      });

  void _reply(String method, Map<String, Object?> arguments) =>
      scheduleMicrotask(
        () => _messenger.handlePlatformMessage(
          _channel,
          _codec.encodeMethodCall(MethodCall(method, arguments)),
          null,
        ),
      );
}
