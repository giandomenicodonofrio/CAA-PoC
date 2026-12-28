import 'package:flutter/services.dart';

class DeviceBridge {
  static const channel = MethodChannel('caa/device');
  static Future<Map<String, dynamic>> bleStatus() async =>
      await channel.invokeMapMethod<String, dynamic>('bleStatus') ?? {};
  static Future<void> bleScan() => channel.invokeMethod<void>('bleScan');
  static Future<void> bleStopScan() => channel.invokeMethod<void>('bleStopScan');
  static Future<void> bleChoose(String id) => channel.invokeMethod<void>('bleChoose', id);
  static Future<void> bleDisconnect() => channel.invokeMethod<void>('bleDisconnect');
  static Future<Map<String, dynamic>> sensoryStatus() async =>
      await channel.invokeMapMethod<String, dynamic>('sensoryStatus') ?? {};
  static Future<void> sensoryStart(Map<String, Object> config) =>
      channel.invokeMethod<void>('sensoryStart', config);
  static Future<void> sensoryStop() => channel.invokeMethod<void>('sensoryStop');
  static Future<void> sensorySession(String mode) =>
      channel.invokeMethod<void>('sensorySession', mode);
  static Future<void> sensoryAnnotate(String id, String code) =>
      channel.invokeMethod<void>('sensoryAnnotate', {'id': id, 'code': code});
  static Future<void> sensorySpeech(bool active) =>
      channel.invokeMethod<void>('sensorySpeech', active);
  static Future<String> nfcStatus() async =>
      await channel.invokeMethod<String>('nfcStatus') ?? 'unavailable';
  static Future<void> startNfc() => channel.invokeMethod<void>('startNfc');
  static Future<void> stopNfc() => channel.invokeMethod<void>('stopNfc');
  static Future<bool> exportFile(Uint8List bytes) async =>
      await channel.invokeMethod<bool>('exportFile', bytes) ?? false;
  static Future<bool> exportCsv(Uint8List bytes) async =>
      await channel.invokeMethod<bool>('exportCsv', bytes) ?? false;
  static Future<String> healthStatus() async =>
      await channel.invokeMethod<String>('healthStatus') ?? 'unavailable';
  static Future<List<String>> requestHealth(String metric) async =>
      (await channel.invokeListMethod<String>('healthPermission', metric)) ?? [];
  static Future<Map<String, dynamic>> readHealth(int start, int end) async =>
      Map<String, dynamic>.from(await channel.invokeMapMethod<String, dynamic>(
          'healthRead', {'start_ms': start, 'end_ms': end}) ?? {});
  static Future<void> healthSettings() => channel.invokeMethod<void>('healthSettings');
  static Future<Uint8List?> importFile() =>
      channel.invokeMethod<Uint8List>('importFile');
}
