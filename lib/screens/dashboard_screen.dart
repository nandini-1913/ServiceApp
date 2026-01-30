import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter/services.dart';
import 'package:service_ble_app/screens/scan_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/ble_provider.dart';

class DashboardScreen extends StatefulWidget {
  final dynamic device;
  const DashboardScreen({super.key, required this.device});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final TextEditingController _pcbController = TextEditingController();
  final TextEditingController _scmController = TextEditingController();
  final TextEditingController _rtcController = TextEditingController();
  final TextEditingController _uplinkController = TextEditingController();
  final TextEditingController _bleNameController = TextEditingController();
  final ScrollController _logScrollController = ScrollController();
  bool _isValveOpen = false;
  late Timer _rtcTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<BleProvider>().addListener(_scrollToBottom);
    });
    _updateRtcDisplay();
    _rtcTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _updateRtcDisplay();
    });
    _loadSavedSettings();
  }

  Future<void> _loadSavedSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUplink = prefs.getString('last_uplink_time');

      if (savedUplink != null && mounted) {
        setState(() {
          _uplinkController.text = savedUplink;
        });
      }
    } catch (e) {
      debugPrint("SharedPreferences not ready yet: $e");
    }
  }

  void _scrollToBottom() {
    if (mounted && _logScrollController.hasClients) {
      _logScrollController.animateTo(
        _logScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  void _updateRtcDisplay() {
    if (mounted) {
      final now = DateTime.now();
      String formatted = "${now.day.toString().padLeft(2, '0')}-"
          "${now.month.toString().padLeft(2, '0')}-"
          "${now.year} "
          "${now.hour.toString().padLeft(2, '0')}:"
          "${now.minute.toString().padLeft(2, '0')}:"
          "${now.second.toString().padLeft(2, '0')}";
      setState(() {
        _rtcController.text = formatted;
      });
    }
  }

  @override
  void dispose() {
    context.read<BleProvider>().removeListener(_scrollToBottom);
    _rtcTimer.cancel();
    _logScrollController.dispose();
    super.dispose();
  }


  // Update these inside _DashboardScreenState
  void _copyLogs() async {
    final logs = context.read<BleProvider>().operationLogs;
    if (logs.isEmpty) return;

    final String allLogs = logs.join("\n");
    await Clipboard.setData(ClipboardData(text: allLogs));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Logs copied to clipboard")),
      );
    }
  }

  void _clearLogs() {
    context.read<BleProvider>().clearLogs(); // Clear logs in provider
  }

// Replace your local _addLog with this to keep them in sync
  void _addLog(String message) {
    context.read<BleProvider>().addLog(message);
  }

  Future<void> _confirmAndSetScm() async {
    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Permission Required"),
        content: const Text("Do you want to set the SCM value?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text("No")),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text("Yes")),
        ],
      ),
    );
    if (confirm == true) {
      final scmText = _scmController.text.trim();
      if (scmText.isNotEmpty) {
        context.read<BleProvider>().setScmValue(scmText);
      } else {
        _addLog("Error: SCM Value is empty");
      }
    }
  }

  Future<void> _confirmAndSetBleName() async {
    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Permission Required"),
        content: const Text("Do you want to set the BLE Device name?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text("No")),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text("Yes")),
        ],
      ),
    );

    if (confirm == true) {
      context.read<BleProvider>().setBleNameConfig();
    }
  }


  @override
  Widget build(BuildContext context) {
    final bleProvider = context.watch<BleProvider>();
    final String deviceName = widget.device?.platformName ?? "Unknown Device";
    bool isActuallyConnected = bleProvider.bleStatus == BleStatus.connected;

    return PopScope(
      canPop: false, // Prevents the app from exiting immediately
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        // Handles the physical back button or swipe gesture
        context.read<BleProvider>().disconnectDevice();
        Navigator.of(context).pushReplacementNamed('/scan');
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF1F4F9),
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 1,
          centerTitle: false,
          // Added explicit back button to return to Scan Screen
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
                "Device Name: $deviceName",
                style: const TextStyle(
                    color: Colors.black87,
                    fontSize: 16,
                    fontWeight: FontWeight.bold
                ),
              ),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                      "Connection Status: ",
                      style: TextStyle(color: Colors.black87, fontSize: 14, fontWeight: FontWeight.bold)
                  ),
                  Icon(
                    Icons.circle,
                    color: isActuallyConnected ? Colors.green : Colors.red,
                    size: 16,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    isActuallyConnected ? "Connected" : "Disconnected",
                    style: TextStyle(
                      color: isActuallyConnected ? Colors.green : Colors.red,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF0F2F5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade400, width: 1.5),
              ),
              child: Column(
                children: [
                  // --- 2. Log Section ---
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Row(
                      children: [
                        const Text("Operation Logs", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.copy, size: 18, color: Colors.blueGrey),
                          onPressed: _copyLogs,
                          constraints: const BoxConstraints(),
                          tooltip: 'Copy Logs',
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                          onPressed: _clearLogs,
                          constraints: const BoxConstraints(),
                          tooltip: 'Clear Logs',
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8F9FA),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: bleProvider.operationLogs.isEmpty
                          ? const Center(
                          child: Text("No logs available",
                              style: TextStyle(fontSize: 12, color: Colors.grey)))
                          : ListView.separated(
                        controller: _logScrollController,
                        itemCount: bleProvider.operationLogs.length,
                        separatorBuilder: (context, index) => Divider(height: 1, color: Colors.grey.shade300),
                        itemBuilder: (context, index) {
                          final log = bleProvider.operationLogs[index];
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            child: Text(
                              log,
                              style: TextStyle(
                                fontSize: 12,
                                color: log.contains("Error") ? Colors.red :
                                log.contains("Received") || log.contains("successfully") ? Colors.green : Colors.black87,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const Divider(height: 20),
                  // --- 3. Aligned Controls ---
                  Expanded(
                    flex: 3,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Column(
                        children: [
                          _buildAlignedInputRow("PCB Serial Number:", "Enter Serial Number", _pcbController,
                            onSet: () {
                              final sn = _pcbController.text.trim();
                              if (sn.length == 10) {
                                context.read<BleProvider>().setSerialNumber(sn);
                              } else {
                                _addLog("Error: Serial must be 10 digits");
                              }
                            },
                          ),
                          _buildAlignedInputRow("SCM Value:", "Enter SCM Value", _scmController,
                            onSet: () => _confirmAndSetScm(),
                          ),
                          _buildAlignedInputRow("RTC Time:", " ", _rtcController,
                            isRTC: true,
                            onSet: () => context.read<BleProvider>().setRTC(),
                          ),
                          _buildAlignedInputRow("Uplink Time:", "Enter like 11-16", _uplinkController,
                            onSet: () {
                              final input = _uplinkController.text.trim();
                              if (input.isNotEmpty) {
                                context.read<BleProvider>().setUplinkTime(input);
                              } else {
                                _addLog("Error: Uplink Time is empty");
                              }
                            },
                          ),
                          _buildValveControlRow(),
                          const SizedBox(height: 20),
                          // --- NEW BUTTONS SECTION ---
                          _buildWideActionButton("Read Configuration", () {
                            context.read<BleProvider>().readConfiguration();
                            _addLog("Reading configuration from device...");
                          }),
                          const SizedBox(height: 10),
                          _buildWideActionButton("Set BLE Name", () {
                            _confirmAndSetBleName();
                            _addLog("BLE name set ...");
                          }),
                          const SizedBox(height: 20),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAlignedInputRow(String label, String hint, TextEditingController ctrl, {bool isRTC = false, VoidCallback? onSet}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5.0),
      child: Row(
        children: [
          SizedBox(width: 120, child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
          Expanded(
            child: Container(
              height: 35,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                // Keep the grey background for RTC to show it's auto-generated
                color: isRTC ? Colors.grey[100] : Colors.white,
                border: Border.all(color: Colors.grey.shade400),
                borderRadius: BorderRadius.circular(4),
              ),
              child: TextField(
                controller: ctrl,
                readOnly: isRTC, // Users can't type, but the Timer can update it
                enableInteractiveSelection: !isRTC, // Disables copy/paste for the clock
                style: const TextStyle(fontSize: 12),
                decoration: InputDecoration(
                  hintText: hint,
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10), // Centers text vertically
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _buildActionBtn(isRTC ? "Set RTC" : "Set", onTap: onSet),
        ],
      ),
    );
  }


  Widget _buildValveControlRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5.0),
      child: Row(
        children: [
          const SizedBox(
              width: 120,
              child: Text("Valve Operation:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center, // Align items centrally in the space
              children: [
                // Display state text
                Text(_isValveOpen ? "Open" : "Close", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                const SizedBox(width: 10),
                // Toggle switch
                Transform.scale(
                  scale: 0.8,
                  child: Switch(
                    value: _isValveOpen,
                    activeColor: const Color(0xFF207398),
                    onChanged: (val) => setState(() => _isValveOpen = val),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _buildActionBtn("Set", onTap: () {
            context.read<BleProvider>().sendValveCommand(_isValveOpen);
          }),
        ],
      ),
    );
  }

  Widget _buildActionBtn(String label, {VoidCallback? onTap}) {
    return GestureDetector(
      onTap: () {
        if (onTap != null) {
          onTap();
        } else {
          _addLog("No action defined for $label");
        }
      },
      child: Container(
        width: 75,
        height: 32,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          gradient: const LinearGradient(
            colors: [Color(0xFF4A89DC), Color(0xFF357ABD)],
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
          ),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.15), offset: const Offset(0, 1))],
          border: Border.all(color: Colors.black26),
        ),
        child: Center(
            child: Text(
                label,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11)
            )
        ),
      ),
    );
  }

  Widget _buildWideActionButton(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: 40,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          gradient: const LinearGradient(
            colors: [Color(0xFF4A89DC), Color(0xFF357ABD)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.2),
              offset: const Offset(0, 2),
              blurRadius: 4,
            )
          ],
          border: Border.all(color: Colors.black26),
        ),
        child: Center(
          child: Text(
            label.toUpperCase(),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 12,
              letterSpacing: 0.9,
            ),
          ),
        ),
      ),
    );
  }

}
