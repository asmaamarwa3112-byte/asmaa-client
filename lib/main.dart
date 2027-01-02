import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'screens/client_auth_screen.dart';
import 'screens/home_order_screen.dart';
import 'screens/store_b2b_screen.dart';
import 'utils/client_helpers.dart';
import 'package:package_info_plus/package_info_plus.dart';

const int kCurrentClientBuild = 2;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: 'AIzaSyAd355QEf_krkJFE4I8LMCGGMAx46dJXDo',
      appId: '1:234683605477:android:eda18bfab6b2f599d5cf0c',
      messagingSenderId: '234683605477',
      projectId: 'asmaaelmostafa-83880',
      storageBucket: 'asmaaelmostafa-83880.firebasestorage.app',
    ),
  );
  try {
    await ClientHelpers.initNotifications();
  } catch (_) {}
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

class _ClientSplashGateState extends State<ClientSplashGate>
    with WidgetsBindingObserver {
  static const Color kPrimary = Color(0xFF880E4F);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _routeUser();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _routeUser();
    }
  }

  Future<bool> _checkForceUpdate() async {
    if (kIsWeb) return false;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('master')
          .get();
      if (!doc.exists) return false;
      final data = doc.data() ?? {};
      final int minBuild =
          ((data['minClientVersion'] ?? data['clientMinBuild'] ?? 1) as num)
              .toInt();
      final String updateUrl =
          (data['clientUpdateUrl'] ?? '').toString().trim();

      final info = await PackageInfo.fromPlatform();
      final int currentBuild = int.tryParse(info.buildNumber) ?? 1;
      if (currentBuild < minBuild && updateUrl.isNotEmpty) {
        if (!mounted) return true;
        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => PopScope(
            canPop: false,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18)),
                title: const Row(
                  children: [
                    Icon(Icons.system_update, color: kPrimary),
                    SizedBox(width: 8),
                    Text('تحديث إجباري متاح'),
                  ],
                ),
                content: const Text(
                  'يتوفر إصدار جديد من تطبيق عميل أسماء المصطفى بمزايا أسرع، يجب التحديث الآن فوق النسخة الحالية للمتابعة.',
                ),
                actions: [
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kPrimary,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.download),
                      label: const Text('تحديث التطبيق الآن'),
                      onPressed: () async {
                        final uri = Uri.tryParse(updateUrl);
                        if (uri != null) {
                          await launchUrl(uri,
                              mode: LaunchMode.externalApplication);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> _routeUser() async {
    final needsUpdate = await _checkForceUpdate();
    if (needsUpdate || !mounted) return;

    final prefs = await SharedPreferences.getInstance();
    final isB2B = prefs.getBool('is_b2b_store') == true;
    final storeId = prefs.getString('b2b_store_id') ?? '';
    final phone = prefs.getString('client_phone') ?? '';

    if (isB2B && storeId.isNotEmpty) {
      try {
        final sDoc = await FirebaseFirestore.instance
            .collection('stores')
            .doc(storeId)
            .get();
        if (!sDoc.exists || sDoc.data()?['isActive'] == false) {
          await prefs.clear();
          if (mounted) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => const ClientAuthScreen()),
            );
          }
          return;
        }
      } catch (_) {}
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => StoreB2BScreen(storeId: storeId),
          ),
        );
      }
      return;
    }

    if (phone.isNotEmpty) {
      try {
        final cDoc = await FirebaseFirestore.instance
            .collection('clients')
            .doc(phone)
            .get();
        if (cDoc.exists && cDoc.data()?['isBlocked'] == true) {
          await prefs.clear();
          if (mounted) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => const ClientAuthScreen()),
            );
          }
          return;
        }
      } catch (_) {}
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const HomeOrderScreen()),
        );
      }
      return;
    }

    if (mounted) {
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
        backgroundColor: const Color(0xFFFFF8FA),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Image.asset(
                  'assets/logo.png',
                  width: 130,
                  height: 130,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const CircleAvatar(
                    radius: 55,
                    backgroundColor: kPrimary,
                    child: Icon(
                      Icons.local_shipping,
                      size: 60,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'عميل أسماء المصطفى',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: kPrimary,
                ),
              ),
              const SizedBox(height: 14),
              const CircularProgressIndicator(color: kPrimary),
            ],
          ),
        ),
      ),
    );
  }
}
