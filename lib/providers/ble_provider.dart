import 'dart:async';
import 'dart:io';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:encrypt/encrypt.dart' as encrypt_pkg;
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../models/ble_device_model.dart';
import '../services/ble_service.dart';
import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';

enum BleStatus {
  idle,
  scanning,
  connected, disconnected,
}

class BleProvider extends ChangeNotifier {
  final BleService _bleService = BleService();
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  BleStatus bleStatus = BleStatus.idle;
  final List<BleDeviceModel> devices = [];
  BluetoothDevice? connectedDevice;
  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<List<int>>? _notifySubscription;

  final List<String> _operationLogs = [];
  List<String> get operationLogs => _operationLogs;

  // AES setup components
  late final encrypt.Key _aesKey;
  late final encrypt.Encrypter _encrypter;

  // AES Key for encryption and description.........
  final List<int> _aesKeyBytes = [
    0x61, 0x21, 0x31, 0x41, 0x51, 0x61, 0x71, 0x81,
    0x12, 0x22, 0x32, 0x42, 0x52, 0x62, 0x72, 0x82
  ];

  // Update this in ble_provider.dart
  BleProvider() {
    _aesKey = encrypt_pkg.Key(Uint8List.fromList(_aesKeyBytes));
    _encrypter = encrypt_pkg.Encrypter(
      encrypt_pkg.AES(
        _aesKey,
        mode: encrypt_pkg.AESMode.ecb,
        padding: null, // This forces the decrypter to treat the 16 bytes as-is
      ),
    );
  }
  /// Lightweight BLE initialization
  Future<void> initBle() async {
    bleStatus = BleStatus.idle;
    notifyListeners();
  }

  void startScan({required Function(ScanResult) onDeviceFound}) async {
    try {
      // 1. Clean previous state
      await FlutterBluePlus.stopScan();
      await _scanSub?.cancel();
      devices.clear();

      bleStatus = BleStatus.scanning;
      notifyListeners();

      _scanSub = FlutterBluePlus.scanResults.listen((results) {
        for (final result in results) {
          debugPrint("Found device: ${result.device.platformName}");
          final String name = result.device.platformName.trim();
          final numericRegex = RegExp(r'^[29]\d{9}$');
          if (name.isNotEmpty && numericRegex.hasMatch(name)) {

            if (!devices.any((d) => d.id == result.device.remoteId.toString())) {
              devices.add(BleDeviceModel(device: result.device, rssi: result.rssi));
              notifyListeners();
            }
            onDeviceFound(result);
          }
        }
      });
      // 3. High Performance Scan Mode
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 10),
        androidUsesFineLocation: true,
        androidScanMode: AndroidScanMode.lowLatency,
        continuousUpdates: false,
      );

    } catch (e) {
      debugPrint("❌ BLE Scan failed: $e");
      bleStatus = BleStatus.idle;
      notifyListeners();
    }
  }

  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
    await _scanSub?.cancel();
    _scanSub = null;
    bleStatus = BleStatus.idle;
    notifyListeners();
  }

  Future<void> setupAutoNotification() async {
    if (connectedDevice == null) return;
    try {
      final characteristic = await _bleService.getCharacteristic(connectedDevice!);
      // Enable Notifications on the meter hardware
      await characteristic.setNotifyValue(true);
      await Future.delayed(const Duration(milliseconds: 300));

      _notifySubscription?.cancel();
      _notifySubscription = characteristic.onValueReceived.listen((value) {
        if (value.isEmpty) return;

        // Logic to distinguish between Config Data (16 bytes) and Logs (variable)
        if (value.length == 16) {
          _handleConfigResponse(Uint8List.fromList(value));
        } else {
          final rawStr = _cleanAscii(value);
          if (rawStr.trim().isNotEmpty) {
            addLog("📥 Logs: $rawStr");
          }
        }
      });

      addLog("🔔 Auto-Log Listener Active");
    } catch (e) {
      addLog("⚠️ Auto-Notification Error: $e");
    }
  }

  /// RELIABLE CONNECTION: Solves Tablet Connection Timeouts
  Future<void> connectToDevice(BluetoothDevice device) async {
    await stopScan();
    await Future.delayed(const Duration(milliseconds: 500));
    try {
      await device.connect(
        timeout: const Duration(seconds: 15),
        autoConnect: false, // Immediate connection
      );

      if (Platform.isAndroid) {
        await device.requestConnectionPriority(connectionPriorityRequest: ConnectionPriority.high);
        await device.requestMtu(251);
        await Future.delayed(const Duration(milliseconds: 400));
      }

      await device.discoverServices();

      connectedDevice = device;
      bleStatus = BleStatus.connected;
      await setupAutoNotification();
      _setupConnectionListener(device);
      notifyListeners();

    } catch (e) {
      debugPrint("Connect Error: $e");
      await _handleRetryConnection(device);
    }
  }

  int _retryCount = 0;
  Future<void> _handleRetryConnection(BluetoothDevice device) async {
    if (_retryCount >= 3) {
      _retryCount = 0;
      return;
    }

    _retryCount++;
    await device.disconnect();
    await Future.delayed(const Duration(seconds: 2));
    await connectToDevice(device);
  }



  void _setupConnectionListener(BluetoothDevice device) {
    _connectionSubscription?.cancel();
    _connectionSubscription = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected) {
        connectedDevice = null;
        bleStatus = BleStatus.idle;
        _notifySubscription?.cancel();
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    FlutterBluePlus.stopScan();
    _scanSub?.cancel();
    _notifySubscription?.cancel();
    _connectionSubscription?.cancel();
    super.dispose();
  }

  void addLog(String message) {
    final time = DateTime.now();
    final timestamp = "${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}";
    _operationLogs.add("$timestamp - $message");
    notifyListeners();
  }

  // Add this inside the BleProvider class
  void clearLogs() {
    _operationLogs.clear();
    notifyListeners();
  }

  /// Disconnects the current device and resets status
  Future<void> disconnectDevice() async {
    try {
      if (connectedDevice != null) {
        addLog("🔌 Disconnecting from ${connectedDevice!.platformName}...");
        await connectedDevice!.disconnect();
        connectedDevice = null;
        bleStatus = BleStatus.disconnected;
        notifyListeners();
      }
    } catch (e) {
      addLog("❌ Disconnect Error: $e");
    }
  }

  Future<void> readConfiguration() async {
    if (connectedDevice == null) {
      addLog("Error: Device not connected");
      return;
    }
    try {
      addLog("🔍 INITIALIZING READ & LOG LISTENER...");
      final characteristic = await _bleService.getCharacteristic(connectedDevice!);

      // 1. Enable Notifications
      await characteristic.setNotifyValue(true);
      await Future.delayed(const Duration(milliseconds: 300));

      // 2. Setup Persistent Listener for Uplinks/Logs
      _notifySubscription?.cancel();
      _notifySubscription = characteristic.onValueReceived.listen((value) {
        if (value.isEmpty) return;

        // Logic: Meter responses are 16 bytes (Encrypted Config)
        if (value.length == 16) {
          _handleConfigResponse(Uint8List.fromList(value));
        } else {
          // This handles the internal "Meter Logs" sent during Uplink
          final rawStr = _cleanAscii(value);
          if (rawStr.trim().isNotEmpty) {
            addLog("📥LOG: $rawStr");
          }
        }
      });

      // 3. Send the Read Command (55 15 00 AA)
      List<int> command = [0x55, 0x15, 0x00, 0xAA];

      addLog("⚡ Waking up meter...");
      await characteristic.write(command, withoutResponse: true);
      await Future.delayed(const Duration(milliseconds: 500));

      addLog("🔄 Requesting Internal Data...");
      await characteristic.write(command, withoutResponse: true);

      addLog("📡 Listener Active. Waiting for Meter data...");

    } catch (e) {
      addLog("❌ Config Error: $e");
    }
  }

  void _handleConfigResponse(Uint8List data) {
    try {
      final decrypted = _encrypter.decryptBytes(encrypt_pkg.Encrypted(data));
      // 1. Convert to Hex String
      final hexResult = decrypted
          .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
          .join('');

      addLog("✅ COMPLETE DATA: $hexResult");
      // 2. Example Parsing (Adjust indices based on your meter's protocol)
      if (hexResult.length >= 32) {
      }
    } catch (e) {
      final rawHex = data.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' ');
      addLog("⚠️ Incomplete/Corrupt: $rawHex");
    }
  }

  String _cleanAscii(List<int> bytes) {
    return String.fromCharCodes(
        bytes.map((b) => (b == 10 || (b >= 32 && b <= 126)) ? b : 32)
    ).replaceAll("\r", "\n");
  }
  int _decimalToBCD(int val) {
    return ((val ~/ 10) << 4) | (val % 10);
  }


  Future<void> sendValveCommand(bool isValveOn) async {
    if (connectedDevice == null) {
      addLog("❌ ERROR: Device not connected.");
      return;
    }

    try {
      int valveFlagByte = isValveOn ? 0x01 : 0x00;
      addLog("🔧 Valve flag: $valveFlagByte");

      final characteristic = await _bleService.getCharacteristic(connectedDevice!);

      // 1. Build the exact 2-byte payload from your code
      final dataEncrypt = Uint8List(16);
      dataEncrypt[0] = 0x01;
      dataEncrypt[1] = valveFlagByte;

      // 2. Encrypt using your AES setup
      final encrypted = _encrypter.encryptBytes(
        dataEncrypt,
        iv: encrypt_pkg.IV(Uint8List(16)),
      ).bytes;

      // 3. Assemble the frame using your specific header: 0x1C
      final frame = BytesBuilder();
      frame.add([0x55, 0x13, 0x1C, 0x10]);
      frame.add(encrypted);
      frame.add([0xAA]);

      final packet = frame.toBytes();

      // 4. Execute with Double-Pulse for reliability
      await characteristic.write(packet, withoutResponse: true);
      await Future.delayed(const Duration(milliseconds: 500));
      await characteristic.write(packet, withoutResponse: true);

      addLog("✅ Valve Command Sent Successfully!");
    } catch (e) {
      addLog("❌ Valve Command ERROR: $e");
    }
  }


}