import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../utils/constants.dart';

class BleService {
  StreamSubscription<List<ScanResult>>? _scanSub;

  void startScan({
    required Function(ScanResult) onDeviceFound,
  }) async {
    try {
      await FlutterBluePlus.stopScan();
      await _scanSub?.cancel();

      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 20),
        androidUsesFineLocation: true,
        // Faster discovery by setting scan mode NEW ADDED..................
        continuousUpdates: false,
      );

      _scanSub = FlutterBluePlus.scanResults.listen((results) {
        for (final result in results) {
          // 1. Get the name (platformName is more reliable in newer FBP versions)
          final String name = result.device.platformName.trim();

          // 2. Define the Regex for 10-digit numeric values
          final numericRegex = RegExp(r'^[29]\d{9}$');
          // 3. Apply Filter
          if (name.isNotEmpty && numericRegex.hasMatch(name)) {
            onDeviceFound(result);
          }
        }
      });

    } catch (e) {
      debugPrint("❌ BLE Scan failed: $e");
      rethrow;
    }
  }


  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
    await _scanSub?.cancel();
    _scanSub = null;
  }

  Future<void> enableNotifications(BluetoothCharacteristic characteristic, Function(List<int>) onData) async {
    await characteristic.setNotifyValue(true);
    characteristic.onValueReceived.listen((value) {
      onData(value);
    });
  }

  // In lib/services/ble_service.dart
  Future<BluetoothCharacteristic> getCharacteristic(BluetoothDevice device) async {
    final services = await device.discoverServices();
    final service = services.firstWhere((s) => s.uuid == BleConstants.serviceUuid);

    // Look for the characteristic that specifically supports writing
    return service.characteristics.firstWhere(
            (c) => c.uuid == BleConstants.characteristicUuid &&
            (c.properties.write || c.properties.writeWithoutResponse),
        orElse: () => service.characteristics.firstWhere((c) => c.uuid == BleConstants.characteristicUuid)
    );
  }

}
