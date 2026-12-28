import 'dart:convert';
import 'package:flutter/services.dart';
import '../models/pothole.dart';

/// Bridges Flutter to the native Android foreground location service
/// so mapped pothole warnings keep speaking even while Google Maps is open.
class BackgroundMonitorService {
  static const _channel = MethodChannel('in.gaddhaalert.app/bg_monitor');

  static String encodeZones(List<PotholeItem> potholes) => jsonEncode(
        potholes
            .where((p) => p.status != PotholeStatus.repaired)
            .map((p) => {
                  'id': p.id,
                  'lat': p.lat,
                  'lon': p.lon,
                  'label': p.roadName ?? p.roadInfo.label,
                })
            .toList(),
      );

  static Future<bool> start(List<PotholeItem> potholes) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'start',
        {'zonesJson': encodeZones(potholes)},
      );
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> updateZones(List<PotholeItem> potholes) async {
    try {
      await _channel.invokeMethod<bool>(
        'updateZones',
        {'zonesJson': encodeZones(potholes)},
      );
    } on PlatformException {
      // Service not active
    } on MissingPluginException {
      // Non-Android / unit test environment
    }
  }

  static Future<void> stop() async {
    try {
      await _channel.invokeMethod<bool>('stop');
    } on PlatformException {
      // Ignore
    } on MissingPluginException {
      // Ignore
    }
  }
}
