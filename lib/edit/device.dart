import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('retro_phalene/files');

/// Android asks the user before files of other applications are changed.
/// False when refused.
Future<bool> allowWrite(List<String> paths) async {
  if (!Platform.isAndroid || paths.isEmpty) return true;
  return await _channel.invokeMethod<bool>('allowWrite', paths) ?? false;
}
