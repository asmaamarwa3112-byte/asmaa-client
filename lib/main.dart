import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'client_b2b.dart';
import 'screens/client_auth_screen.dart';
import 'screens/home_order_screen.dart';
import 'utils/client_helpers.dart';
import 'store_b2b_screen.dart';

const Color kClientPrimary = Color(0xFF880E4F);

void main() {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await Firebase.initializeApp();
    } catch (_) {}
    try {
      await ClientHelpers.initNotifications();
    } catch (_) {}
    runApp(const AsmaaClientApp());
  }, (error, stack) {});
}

class AsmaaClientApp extends StatelessWidget {
  const AsmaaClientApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'عميل أسماء المصطفى',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: kClientPrimary),
        scaffoldBackgroundColor: const Color(0xFFFDF8FA),
        useMaterial3: true,
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const ClientSplashGate(),
    );
  }
}

class ClientSplashGate extends StatefulWidget {
  const ClientSplashGate({super.key});

  @override
  State<ClientSplashGate> createState() => _ClientSplashGateState();
}

class _ClientSplashGateState extends State<ClientSplashGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  Future<void> _boot() async {
    await ClientHelpers.requestPermissionsOnce();
    await Future.delayed(const Duration(milliseconds: 800));
    final prefs = await SharedPreferences.getInstance();
    final clientId = prefs.getString('client_id');
    final b2bStoreId = prefs.getString('b2b_store_id') ?? '';
    if (b2bStoreId.isNotEmpty) {
    return StoreB2BScreen(storeId: b2bStoreId);
}
  
    final b2bStoreId = prefs.getString('b2b_store_id');
    if (!mounted) return;
    if (b2bStoreId != null && b2bStoreId.isNotEmpty) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => B2BStorePortalScreen(storeId: b2bStoreId)),
      );
    } else if (clientId != null && clientId.isNotEmpty) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const HomeOrderScreen()),
      );
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const ClientAuthScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kClientPrimary,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Image.asset('assets/logo.png', height: 110, width: 110, fit: BoxFit.cover),
            ),
            const SizedBox(height: 16),
            const Text(
              'عميل أسماء المصطفى',
              style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),
            const CircularProgressIndicator(color: Colors.white),
          ],
        ),
      ),
    );
  }
}
