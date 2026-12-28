import 'package:flutter/services.dart';

class DeviceBridge {
  static const channel = MethodChannel('caa/device');
  static Future<String> nfcStatus() async =>
      await channel.invokeMethod<String>('nfcStatus') ?? 'unavailable';
  static Future<void> startNfc() => channel.invokeMethod<void>('startNfc');
  static Future<void> stopNfc() => channel.invokeMethod<void>('stopNfc');
  static Future<bool> exportFile(Uint8List bytes) async =>
      await channel.invokeMethod<bool>('exportFile', bytes) ?? false;
  static Future<bool> exportCsv(Uint8List bytes) async =>
      await channel.invokeMethod<bool>('exportCsv', bytes) ?? false;
  static Future<Uint8List?> importFile() =>
      channel.invokeMethod<Uint8List>('importFile');
}
