import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class SavedWorlds {
  static final slotRevision = ValueNotifier<int>(0);

  static Future<String?> grandPrixStatus() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return null;
    try {
      return await const MethodChannel(
        'drivebot/grandprix',
      ).invokeMethod<String>('status');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return 'SPIELSTAND NICHT LESBAR';
    }
  }

  static const livingRoom = 'living-room';
  static const _channel = MethodChannel('drivebot/worlds');

  static Future<List<Map<String, String>>> slots() async {
    try {
      final rows = await _channel.invokeListMethod<dynamic>('slots');
      return [
        for (final row in rows ?? const [])
          if (row is Map) Map<String, String>.from(row),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  static Future<bool> activate(String? id) async {
    try {
      final changed =
          await _channel.invokeMethod<bool>(
            id == null ? 'newGame' : 'switchGame',
            id,
          ) ??
          false;
      if (changed) slotRevision.value++;
      return changed;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<List<String>> list() async {
    try {
      return await _channel.invokeListMethod<String>('list') ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  static Future<bool> open(String id, String? vehicle) async {
    try {
      return await _channel.invokeMethod<bool>(
            'open',
            vehicle == null ? id : {'id': id, 'vehicle': vehicle},
          ) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
