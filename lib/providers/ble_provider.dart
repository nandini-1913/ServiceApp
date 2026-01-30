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

      // 2. High Performance Scan Mode
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 20),
        androidUsesFineLocation: true,
        androidScanMode: AndroidScanMode.lowLatency, // Forces tablets to scan fast
        continuousUpdates: true,
      );

      _scanSub = FlutterBluePlus.scanResults.listen((results) {
        for (final result in results) {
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

  Future<void> _handleRetryConnection(BluetoothDevice device) async {
    await device.disconnect().catchError((_){});
    await Future.delayed(const Duration(milliseconds: 1000));
    return await connectToDevice(device);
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

  Uint8List _buildEncryptedSerialBlock(String serialString) {
    // 1. Extract 5 pairs of digits from the 10-digit string
    final List<int> bcdBytes = [];
    for (int i = 0; i < 10; i += 2) {
      int pair = int.parse(serialString.substring(i, i + 2));
      bcdBytes.add(_decimalToBCD(pair));
    }

    // 2. Prepare the 16-byte raw data for AES
    final Uint8List rawData = Uint8List(16);
    rawData[0] = 0x05; // Command ID for Serial
    rawData.setRange(1, 6, bcdBytes);

    // 3. Encrypt the 16-byte block using the initialized _encrypter
    final encrypted = _encrypter.encryptBytes(rawData);
    return Uint8List.fromList(encrypted.bytes);
  }

  Future<void> setSerialNumber(String serialString) async {
    if (connectedDevice == null) return;

    try {
      addLog("📝  SET SERIAL NO.: $serialString");
      final characteristic = await _bleService.getCharacteristic(connectedDevice!);

      // 1. Build the packet
      final encryptedBlock = _buildEncryptedSerialBlock(serialString);
      final Uint8List packet = Uint8List(21);
      packet.setRange(0, 4, [0x55, 0x13, 0x09, 0x10]);
      packet.setRange(4, 20, encryptedBlock);
      packet[20] = 0xAA;

      await characteristic.write(packet, withoutResponse: true);

      // 3. WAIT FOR STABILIZATION
      await Future.delayed(const Duration(milliseconds: 500));
      await characteristic.write(packet, withoutResponse: true);

      addLog("✅ Serial Number Updated successfully");

    } catch (e) {
      addLog("❌ Set Serial Error: $e");
    }
  }

  Future<void> setScmValue(String scmString) async {
    if (connectedDevice == null) return;

    try {
      int scmValues = int.parse(scmString);
      // Preserving your previous app logic: multiply by 256
      int scmValue = scmValues * 256;

      addLog("📝 PREPARING SCM: $scmString (Internal: $scmValue)");
      final characteristic = await _bleService.getCharacteristic(connectedDevice!);

      // 1. Build the raw data list (5 bytes based on your previous code)
      final Uint8List rawData = Uint8List(16);
      rawData[0] = 0x04; // Length byte from your code
      rawData[1] = (scmValue >> 24) & 0xFF;
      rawData[2] = (scmValue >> 16) & 0xFF;
      rawData[3] = (scmValue >> 8) & 0xFF;
      rawData[4] = scmValue & 0xFF;

      // 2. Encrypt the 16-byte block
      final encrypted = _encrypter.encryptBytes(rawData);
      final encryptedData = Uint8List.fromList(encrypted.bytes);

      // 3. Assemble full packet [Header: 55 13 0A 10] + [Encrypted: 16] + [AA]
      final Uint8List finalPacket = Uint8List(21);
      finalPacket.setRange(0, 4, [0x55, 0x13, 0x0A, 0x10]);
      finalPacket.setRange(4, 20, encryptedData);
      finalPacket[20] = 0xAA;

      // 4. Double-Pulse for Industrial Wake-up
      await characteristic.write(finalPacket, withoutResponse: true);
      await Future.delayed(const Duration(milliseconds: 500));
      await characteristic.write(finalPacket, withoutResponse: true);

      addLog("✅ SCM Packet Sent Successfully!");
    } catch (e) {
      addLog("❌ SCM Error: $e");
    }
  }

  Future<void> setRTC() async {
    if (connectedDevice == null) return;

    try {
      final now = DateTime.now();
      addLog("📅 SYNCING RTC: ${now.year}-${now.month}-${now.day} || ${now.hour}:${now.minute}:${now.second}");
      final characteristic = await _bleService.getCharacteristic(connectedDevice!);

      // BCD Format: [Length, Year, Month, Day, Weekday, Hour, Minute, Second]
      final Uint8List rawData = Uint8List(16);
      rawData[0] = 0x07; // Data length (7 bytes of time)
      rawData[1] = _decimalToBCD(now.year % 100);
      rawData[2] = _decimalToBCD(now.month);
      rawData[3] = _decimalToBCD(now.day);
      rawData[4] = _decimalToBCD(now.weekday);
      rawData[5] = _decimalToBCD(now.hour);
      rawData[6] = _decimalToBCD(now.minute);
      rawData[7] = _decimalToBCD(now.second);

      final encrypted = _encrypter.encryptBytes(rawData);
      final Uint8List packet = Uint8List(21);
      packet.setRange(0, 4, [0x55, 0x13, 0x04, 0x10]); // CMD 0x04 is RTC
      packet.setRange(4, 20, encrypted.bytes);
      packet[20] = 0xAA;

      // Double pulse
      await characteristic.write(packet, withoutResponse: true);
      await Future.delayed(const Duration(milliseconds: 500));
      await characteristic.write(packet, withoutResponse: true);

      addLog("✅ RTC Time set successfully");
    } catch (e) {
      addLog("❌ RTC Error: $e");
    }
  }

  Future<void> setUplinkTime(String input) async {
    if (connectedDevice == null) return;

    try {
      // 1. Validate format "HH-HH" (e.g., 11-16)
      if (!RegExp(r"^\d{1,2}-\d{1,2}$").hasMatch(input)) {
        addLog("❌ Invalid format! Enter like 11-16");
        return;
      }

      final parts = input.split("-");
      final hourFrom = int.parse(parts[0]);
      final hourTo = int.parse(parts[1]);

      if (hourFrom < 0 || hourFrom > 23 || hourTo < 0 || hourTo > 23) {
        addLog("❌ Hours must be between 0–23");
        return;
      }

      addLog("📝 PREPARING UPLINK: $hourFrom:00 to $hourTo:00");
      final characteristic = await _bleService.getCharacteristic(connectedDevice!);

      // 2. Build Encrypted Payload (16 bytes)
      final Uint8List rawData = Uint8List(16);
      rawData[0] = 0x02; // Command ID for Uplink Time
      rawData[1] = _decimalToBCD(hourFrom); // Convert to BCD
      rawData[2] = _decimalToBCD(hourTo);   // Convert to BCD

      final encrypted = _encrypter.encryptBytes(rawData);
      final encryptedBlock = Uint8List.fromList(encrypted.bytes);

      // 3. Assemble Full Packet
      // Header: 55 13 0B 10 (0B is the sub-command)
      final Uint8List packet = Uint8List(21);
      packet.setRange(0, 4, [0x55, 0x13, 0x0B, 0x10]);
      packet.setRange(4, 20, encryptedBlock);
      packet[20] = 0xAA; // Footer

      // 4. Double-Pulse Wakeup (Ensures single-click success)
      await characteristic.write(packet, withoutResponse: true);
      await Future.delayed(const Duration(milliseconds: 500));
      await characteristic.write(packet, withoutResponse: true);

      addLog("✅ Uplink Time Sent successfully: $hourFrom-$hourTo");
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_uplink_time', input);

    } catch (e) {
      addLog("❌ Uplink Error: $e");
    }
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

  Future<void> setBleNameConfig() async {
    if (connectedDevice == null) return;

    try {
      addLog("📤 Sending BLE Name Config Request...");
      final characteristic = await _bleService.getCharacteristic(connectedDevice!);
      final Uint8List packet = Uint8List.fromList([0x55, 0x10, 0x00, 0xAA]);
      await characteristic.write(packet, withoutResponse: true);
      await Future.delayed(const Duration(milliseconds: 500));
      await characteristic.write(packet, withoutResponse: true);

      addLog("✅ BLE Name Set successfully");
    } catch (e) {
      addLog("❌ Error sending BLE name config: $e");
    }
  }
}