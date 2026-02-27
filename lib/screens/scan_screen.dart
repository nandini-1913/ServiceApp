import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../models/ble_device_model.dart';
import 'qr_scanner_screen.dart';
import '../providers/ble_provider.dart';
import 'dashboard_screen.dart';

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen>
    with WidgetsBindingObserver {
  final TextEditingController _searchCtrl = TextEditingController();

  String searchText = "";
  bool isSearching = false;
  bool gpsDialogShown = false;
  bool _bleInitializing = false;
  String? _selectedDeviceId;
  bool _connecting = false;


  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Start BLE AFTER first frame
    WidgetsBinding.instance.addPostFrameCallback((_) => _initBle());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _initBle();
    }
  }


  Future<void> _initBle() async {
    if (_bleInitializing) return;
    _bleInitializing = true;

    try {
      final bleProvider = context.read<BleProvider>();

      // 🔑 ADD THIS
      await bleProvider.stopScan();
      await Future.delayed(const Duration(seconds: 1));

      await bleProvider.initBle();

      final locationPerm = await Permission.locationWhenInUse.request();
      if (!locationPerm.isGranted) return;

      // Request Bluetooth permissions
      final btScanPerm = await Permission.bluetoothScan.request();
      final btConnectPerm = await Permission.bluetoothConnect.request();
      if (!btScanPerm.isGranted || !btConnectPerm.isGranted) {
        return;
      }

      // Check Location service (GPS)
      final serviceEnabled = await Permission.location.serviceStatus.isEnabled;
      if (!serviceEnabled) {
        _showGpsInfo();
        return;
      }

      if (!await FlutterBluePlus.isOn) {
        await FlutterBluePlus.turnOn();
        return;
      }

      bleProvider.startScan(
        onDeviceFound: (ScanResult result) {
          final existing = bleProvider.devices.any((d) => d.id == result.device.remoteId.toString());
          if (!existing) {
            bleProvider.devices.add(BleDeviceModel(
              device: result.device,
              rssi: result.rssi,
            ));
            bleProvider.notifyListeners(); // Refresh UI
          }
        },
      );
    } finally {
      _bleInitializing = false;
    }
  }

  void _showGpsInfo() {
    if (gpsDialogShown) return;
    gpsDialogShown = true;

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Location is OFF"),
        content: const Text(
          "Please turn ON Location (GPS) to scan nearby BLE devices.\n\n"
              "You can enable it from the quick settings panel.",
        ),
        actions: [
          TextButton(
            onPressed: () {
              gpsDialogShown = false;
              Navigator.pop(context);
            },
            child: const Text("OK"),
          ),
        ],
      ),
    );
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Error"),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("OK"),
          ),
        ],
      ),
    );
  }

  void _connectViaQr(String serial, BleProvider provider) async {
    setState(() => _connecting = true);

    // 1. STOP THE SCAN FIRST
    await provider.stopScan();

    // 2. THE HARDWARE COOLDOWN
    await Future.delayed(const Duration(milliseconds: 1000));
    BleDeviceModel? targetDevice;

    // 3. Find the device in the existing list
    try {
      targetDevice = provider.devices.firstWhere(
              (d) => d.name == serial
      );
    } catch (e) {
      // If not in list, do a very brief 2-second scan
      provider.startScan(onDeviceFound: (result) {
        if (!provider.devices.any((d) => d.id == result.device.remoteId.toString())) {
          provider.devices.add(BleDeviceModel(device: result.device, rssi: result.rssi));
          provider.notifyListeners();
        }
      });

      await Future.delayed(const Duration(seconds: 2));
      await provider.stopScan();
      try {
        targetDevice = provider.devices.firstWhere((d) => d.name == serial);
      } catch (_) {}
    }

    if (targetDevice != null) {
      try {
        // 4. Connect now that the hardware is idle
        await provider.connectToDevice(targetDevice.device);

        if (mounted) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => DashboardScreen(device: targetDevice?.device)),
          );
        }
      } catch (e) {
        if (mounted) {
          _showErrorDialog("Hardware busy. Please wait a moment and try scanning again.");
        }
      }
    } else {
      if (mounted) _showErrorDialog("Device $serial not found in range.");
    }

    if (mounted) setState(() => _connecting = false);
  }



  @override
  Widget build(BuildContext context) {
    final provider = context.watch<BleProvider>();

    final filteredDevices = provider.devices.where((d) {
      if (searchText.isEmpty) return true;
      return d.name.toLowerCase().contains(searchText.toLowerCase());
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF2F4F8),
      body: SafeArea(
        child: Column(
          children: [
            // ===== TOP HEADER (MATCH DASHBOARD STYLE) =====
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xFF5B8FD8),
                    Color(0xFF7AA7E8),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(24),
                  bottomRight: Radius.circular(24),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: isSearching
                            ? Container(
                          height: 42,
                          padding:
                          const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: TextField(
                            controller: _searchCtrl,
                            decoration: const InputDecoration(
                              hintText: "Search device",
                              border: InputBorder.none,
                            ),
                            onChanged: (v) =>
                                setState(() => searchText = v),
                          ),
                        )
                            : const Text(
                          "Scan Devices",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: Icon(
                          isSearching ? Icons.close : Icons.search,
                          color: Colors.white,
                        ),
                        onPressed: () {
                          setState(() {
                            if (isSearching) {
                              _searchCtrl.clear();
                              searchText = "";
                            }
                            isSearching = !isSearching;
                          });
                        },
                      ),

                      // NEW: QR SCAN ICON
                      IconButton(
                        icon: const Icon(Icons.qr_code_scanner, color: Colors.white),
                        onPressed: () async {
                          final String? result = await Navigator.push(
                            context,
                            MaterialPageRoute(builder: (context) => const QrScannerScreen()),
                          );

                          if (result != null && result.length == 10) {
                            // Start your connection logic with 'result'
                            _connectViaQr(result, provider);
                          }
                        },
                      ),

                      IconButton(
                        icon: const Icon(Icons.refresh, color: Colors.white),
                        onPressed: _initBle,
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // ===== DEVICE LIST =====
            Expanded(
              child: filteredDevices.isEmpty
                  ? const Center(
                child: Text(
                  "No devices found",
                  style: TextStyle(
                    color: Color(0xFF6B7280),
                    fontSize: 16,
                  ),
                ),
              )
                  : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: filteredDevices.length,
                itemBuilder: (context, index) {
                  final device = filteredDevices[index];
                  final isSelected = _selectedDeviceId == device.id;

                  return GestureDetector(
                    onTapDown: (_) {
                      setState(() => _selectedDeviceId = device.id);
                    },

                    onTap: () async {
                      if (_connecting) return; // Prevent double taps

                      setState(() {
                        _selectedDeviceId = device.id;
                        _connecting = true;
                      });

                      try {
                        // Attempt connection
                        await provider.connectToDevice(device.device);

                        if (mounted) {
                          setState(() => _connecting = false);
                          Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(builder: (_) => DashboardScreen(device: device.device)),
                          );
                        }
                      } catch (e) {
                        // If first try fails, wait 500ms and try one last time (The "Silent Retry")
                        try {
                          await Future.delayed(const Duration(milliseconds: 500));
                          await provider.connectToDevice(device.device);

                          if (mounted) {
                            setState(() => _connecting = false);
                            Navigator.pushReplacement(
                              context,
                              MaterialPageRoute(builder: (_) => DashboardScreen(device: device.device)),
                            );
                          }
                        } catch (retryError) {
                          if (mounted) {
                            setState(() => _connecting = false);
                            _showErrorDialog("Could not connect. Ensure the device is powered on and in range.");
                          }
                        }
                      }
                    },

                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.only(bottom:6),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFFEAF1FB) // selected background
                            : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isSelected
                              ? const Color(0xFF5B8FD8)
                              : Colors.transparent,
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.04),
                            blurRadius: 12,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ListTile(
                        dense: true, // ⭐ enables compact mode
                        visualDensity: const VisualDensity(
                          vertical: 1, // ⭐ aggressively reduces height
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 0, // ⭐ removes extra vertical space
                        ),
                        title: Text(
                          device.name.isEmpty ? "Unknown Device" : device.name,
                          style: const TextStyle(
                            color: Color(0xFF1F2937),
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            height: 1.1, // ⭐ tighter line height
                          ),
                        ),
                        subtitle: Text(
                          device.id,
                          style: const TextStyle(
                            color: Color(0xFF6B7280),
                            fontSize: 12,
                            height: 1.1, // ⭐ tighter subtitle spacing
                          ),
                        ),
                        trailing: isSelected && _connecting
                            ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                            : const Icon(
                          Icons.chevron_right,
                          size: 20,
                          color: Color(0xFF9CA3AF),
                        ),
                      ),

                    ),

                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
