import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'client_main_layout.dart';

class ClientSplashScreen extends StatefulWidget {
  const ClientSplashScreen({super.key});

  @override
  State<ClientSplashScreen> createState() => _ClientSplashScreenState();
}

class _ClientSplashScreenState extends State<ClientSplashScreen> {
  String _status = 'جاري تجهيز الأذونات...';

  @override
  void initState() {
    super.initState();
    _requestAllPermissionsSequentially();
  }

  Future<void> _requestAllPermissionsSequentially() async {
    try {
      // 1. الأذونات القديمة (الأساسية) أولاً
      await [
        Permission.locationWhenInUse,
        Permission.camera,
        Permission.photos,
        Permission.phone,
        Permission.notification,
      ].request();

      // 2. الأذونات الجديدة (الخاصة) بالتسلسل الآمن
      if (await Permission.locationWhenInUse.isGranted) {
        await Permission.locationAlways.request();
      }
      if (!await Permission.scheduleExactAlarm.isGranted) {
        await Permission.scheduleExactAlarm.request();
      }
      if (!await Permission.ignoreBatteryOptimizations.isGranted) {
        await Permission.ignoreBatteryOptimizations.request();
      }
    } catch (e) {
      debugPrint('Permission flow handled safely: $e');
    }

    if (!mounted) return;
    setState(() => _status = 'مرحباً بك في أسماء المصطفى');
    await Future.delayed(const Duration(milliseconds: 500));

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const ClientMainLayout()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFFE65100).withOpacity(0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.delivery_dining,
                  size: 85, color: Color(0xFFE65100)),
            ),
            const SizedBox(height: 20),
            const Text(
              'أسماء المصطفى',
              style: TextStyle(
                  color: Color(0xFFFFB300),
                  fontSize: 28,
                  fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'للتوصيل السريع والمشاوير',
              style: TextStyle(color: Colors.white70, fontSize: 16),
            ),
            const SizedBox(height: 30),
            const CircularProgressIndicator(color: Color(0xFFE65100)),
            const SizedBox(height: 14),
            Text(_status, style: const TextStyle(color: Colors.white60)),
          ],
        ),
      ),
    );
  }
}
