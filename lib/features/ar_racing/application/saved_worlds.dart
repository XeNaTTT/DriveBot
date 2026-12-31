import 'package:flutter/services.dart';

abstract final class SavedWorlds {
  static const livingRoom = 'living-room';
  static const _channel = MethodChannel('drivebot/worlds');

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
