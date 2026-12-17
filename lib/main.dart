import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'screens/client_auth_screen.dart';
import 'screens/home_order_screen.dart';
import 'screens/store_b2b_screen.dart';
import 'utils/client_helpers.dart';

const String kCurrentClientVersion = '1.0.0';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: 'AIzaSyA4355QEY_krkJFE410LNC6MAv46dUXDo',
      appId: '1:234683605477:android:13af30ba90e86397d5cf0c',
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

class _ClientSplashGateState extends State<ClientSplashGate> {
  static const Color kPrimary = Color(0xFF880E4F);

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<bool> _checkForceUpdate() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('settings')
          .doc('app_versions')
          .get();
      if (!doc.exists) return false;
      final data = doc.data() ?? {};
      final latestVersion =
          (data['clientVersion'] ?? data['latestClientVersion'] ?? '')
              .toString()
              .trim();
      final updateUrl =
          (data['clientUpdateUrl'] ?? data['clientApkUrl'] ?? '')
              .toString()
              .trim();
      final notes = (data['clientUpdateNotes'] ??
              'يتوفر إصدار جديد من تطبيق أسماء المصطفى بمزايا وعروض جديدة.')
          .toString();

      if (latestVersion.isNotEmpty &&
          latestVersion != kCurrentClientVersion &&
          updateUrl.isNotEmpty) {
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
                    Text('تحديث جديد متاح'),
                  ],
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('الإصدار الجديد: $latestVersion',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(notes),
                  ],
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

  Future<void> _go() async {
    await ClientHelpers.requestPermissionsOnce();
    await Future.delayed(const Duration(milliseconds: 500));

    final needsUpdate = await _checkForceUpdate();
    if (needsUpdate || !mounted) return;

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
        backgroundColor: const Color(0xFFFFF8FA),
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
