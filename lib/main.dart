import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/client_auth_screen.dart';
import 'screens/home_order_screen.dart';
import 'screens/store_b2b_screen.dart';
import 'utils/client_helpers.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  await ClientHelpers.initNotifications();
  runApp(const AsmaaClientApp());
}

class AsmaaClientApp extends StatelessWidget {
  const AsmaaClientApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'عميل أسماء المصطفى',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primaryColor: const Color(0xFF880E4F),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF880E4F),
          primary: const Color(0xFF880E4F),
          secondary: const Color(0xFFD81B60),
        ),
        useMaterial3: true,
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
  static const Color kPrimary = Color(0xFF880E4F);

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    await ClientHelpers.requestPermissionsOnce();
    await Future.delayed(const Duration(milliseconds: 700));
    final prefs = await SharedPreferences.getInstance();
    final b2bStoreId = prefs.getString('b2b_store_id') ?? '';
    final clientId = prefs.getString('client_id') ?? '';

    if (!mounted) return;
    if (b2bStoreId.isNotEmpty) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => StoreB2BScreen(storeId: b2bStoreId),
        ),
      );
    } else if (clientId.isNotEmpty) {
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
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFFDF8FA),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Image.asset(
                  'assets/logo.png',
                  width: 120,
                  height: 120,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const CircleAvatar(
                    radius: 50,
                    backgroundColor: kPrimary,
                    child: Icon(
                      Icons.local_mall,
                      size: 55,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'عميل أسماء المصطفى',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: kPrimary,
                ),
              ),
              const SizedBox(height: 16),
              const CircularProgressIndicator(color: kPrimary),
            ],
          ),
        ),
      ),
    );
  }
}

