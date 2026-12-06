import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'screens/client_splash_screen.dart';
import 'utils/client_helpers.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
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
