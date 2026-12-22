import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../app/log.dart';

/// "We're live" on the Lock Screen and in the Dynamic Island (iPhone, iOS 17.2+; see
/// ios/BethelLive and ios/Runner/AppDelegate.swift). The phone gives the app two tokens:
/// [start] lets the church's server start the card when the stream goes live, [activity] lets it
/// end the card when the stream ends. Tapping the card opens the app on the live stream.
class LiveActivityBridge {
  LiveActivityBridge._();

  static const _channel = MethodChannel('bethel/live');
  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// [onOpen]: the card was tapped ('live'). [onTokens]: iOS gave a new token: save them again.
  static Future<({String? start, String? activity})> start({required void Function(String route) onOpen, required VoidCallback onTokens}) async {
    if (!supported) return (start: null, activity: null);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open' && call.arguments is String) onOpen(call.arguments as String);
      if (call.method == 'tokens') onTokens();
      return null;
    });
    return tokens(onOpen: onOpen);
  }

  /// The tokens iOS has given so far (and opens the live stream if the app was opened by the card).
  static Future<({String? start, String? activity})> tokens({void Function(String route)? onOpen}) async {
    if (!supported) return (start: null, activity: null);
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('state') ?? const {};
      final route = m['route'];
      if (route is String && route.isNotEmpty) onOpen?.call(route);
      String? s(Object? v) => v is String && v.isNotEmpty ? v : null;
      return (start: s(m['start']), activity: s(m['activity']));
    } catch (err, st) {
      logQuietly('live_activity:tokens', err, st);
      return (start: null, activity: null);
    }
  }
}
