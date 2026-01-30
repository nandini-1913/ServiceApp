import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class BleConstants {
  // Service & Characteristic UUIDs
  static final Guid serviceUuid =
  Guid("4880c12c-fdcb-4077-8920-a450d7f9b907");

  static final Guid characteristicUuid =
  Guid("fec26ec4-6d71-4442-9f81-55bc21d658d6");

  // Device name rules
  static bool isValidDeviceName(String name) {
    // exactly 10 digits
    final isTenDigitNumber = RegExp(r'^\d{10}$').hasMatch(name);

    // starts with '2'
    final startsWith2 = name.startsWith('2');

    // special allowed device
    final isSpecial = name == "9999999999";

    return (isTenDigitNumber && startsWith2) || isSpecial;
  }
}
