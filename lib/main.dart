import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'screens/client_splash_screen.dart';
import 'utils/client_helpers.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'انسخ_هنا_قيمة_current_key_من_سطر_37',
        appId: 'انسخ_هنا_قيمة_mobilesdk_app_id_من_سطر_29',
        messagingSenderId: '234683605477',
        projectId: 'asmaaelmostafa-83880',
        storageBucket: 'asmaaelmostafa-83880.firebasestorage.app',
      ),
    );
    await ClientHelpers.initSoundSettings();
  } catch (_) {}
  runApp(const AsmaaClientApp());
    }
    
    await ClientHelpers.initSoundSettings();
  } catch (_) {}
  runApp(const AsmaaClientApp());
}

class AsmaaClientApp extends StatelessWidget {
  const AsmaaClientApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'أسماء المصطفى',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFF6F7F9),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF8E1C58),
          brightness: Brightness.light,
        ),
      ),
      home: const ClientSplashScreen(),
    );
  }
}
