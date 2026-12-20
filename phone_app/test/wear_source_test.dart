import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:punch_tracker/wear_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('deduplicates punch messages for a source and session', () async {
    const channel = MethodChannel('punch_tracker/wear');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'nodes' || call.method == 'recordings') return [];
      if (call.method == 'storePunch') return true;
      return null;
    });
    final source = WearOsPunchSource();
    addTearDown(source.dispose);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final punch = jsonEncode({
      'v': 1,
      'sessionId': 'session',
      'roundIndex': 0,
      'tWatchMs': 123,
      'wrist': 'left',
      'type': 'jab',
      'speedMs': 5.0,
      'peakG': 4.0,
      'clipped': false,
      'peakGyroDps': 180.0,
      'durationMs': 200,
    });
    Future<void> receive(String node) async {
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('message', {
            'node': node,
            'path': '/punch',
            'payload': punch,
          }),
        ),
        (_) {},
      );
    }

    await receive('watch-a');
    await receive('watch-a');
    await receive('watch-b');
    expect(source.punchCount, 2);
    expect(source.lastPunch!.sourceId, 'watch-b');
  });
}
