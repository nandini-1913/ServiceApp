import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class BleDeviceModel {
  final BluetoothDevice device;
  final int rssi;

  BleDeviceModel({
    required this.device,
    required this.rssi,
  });

  String get name => device.name;
  String get id => device.remoteId.toString();
}
