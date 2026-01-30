import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'providers/ble_provider.dart';
import 'screens/scan_screen.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => BleProvider()),
      ],
      child: const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: SplashOrHome(), // show splash first
      ),
    );
  }
}

/// SplashOrHome shows a splash while initializing BLE
class SplashOrHome extends StatefulWidget {
  const SplashOrHome({super.key});

  @override
  State<SplashOrHome> createState() => _SplashOrHomeState();
}

class _SplashOrHomeState extends State<SplashOrHome> {
  bool _initialized = false;

  @override
  void initState() {
    super.initState();

    // Wait a frame then initialize BLE asynchronously
    WidgetsBinding.instance.addPostFrameCallback((_) => _initializeApp());
  }

  Future<void> _initializeApp() async {
    // Optional small delay so splash shows immediately
    await Future.delayed(const Duration(milliseconds: 100));

    // Initialize BLE (lightweight, non-blocking)
    final bleProvider = Provider.of<BleProvider>(context, listen: false);
    await bleProvider.initBle();

    // After BLE init, show ScanScreen
    setState(() {
      _initialized = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_initialized) {
      return const ScanScreen();
    } else {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }
  }
}
