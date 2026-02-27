import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ble_valve/screens/scan_screen.dart';
import '../providers/ble_provider.dart';

class DashboardScreen extends StatefulWidget {
  final dynamic device;
  const DashboardScreen({super.key, required this.device});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _isValveOpen = false;

  @override
  Widget build(BuildContext context) {
    final bleProvider = context.watch<BleProvider>();
    final String deviceName = widget.device?.platformName ?? "Unknown Device";
    bool isActuallyConnected = bleProvider.bleStatus == BleStatus.connected;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        context.read<BleProvider>().disconnectDevice();
        Navigator.of(context).pushReplacementNamed('/scan');
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF1F4F9),
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 1,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.black),
            onPressed: () {
              context.read<BleProvider>().disconnectDevice();
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (context) => const ScanScreen()),
                    (route) => false,
              );
            },
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "DeviceName: $deviceName",
                style: const TextStyle(color: Colors.black87, fontSize: 16, fontWeight: FontWeight.bold),
              ),
              Row(
                children: [
                  Icon(Icons.circle, color: isActuallyConnected ? Colors.green : Colors.red, size: 12),
                  const SizedBox(width: 4),
                  Text(
                    isActuallyConnected ? "Connected" : "Disconnected",
                    style: TextStyle(color: isActuallyConnected ? Colors.green : Colors.red, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              // Valve Control Card
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Card(
                  elevation: 4,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                    child: Column(
                      children: [
                        const Text(
                          "HARDWARE CONTROL",
                          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey, letterSpacing: 1.1),
                        ),
                        const Divider(height: 30),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text("Valve Action", style: TextStyle(fontSize: 12, color: Colors.grey)),
                                Text(
                                  _isValveOpen ? "OPEN " : "CLOSE ",
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: _isValveOpen ? Colors.green : Colors.redAccent
                                  ),
                                ),
                              ],
                            ),
                            Switch(
                              value: _isValveOpen,
                              activeColor: const Color(0xFF207398),
                              onChanged: (val) => setState(() => _isValveOpen = val),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF207398),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
                              ),
                              onPressed: isActuallyConnected
                                  ? () => context.read<BleProvider>().sendValveCommand(_isValveOpen)
                                  : null,
                              child: const Text("SEND"),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Logs are hidden, but the provider still handles the logic in the background
            ],
          ),
        ),
      ),
    );
  }
}