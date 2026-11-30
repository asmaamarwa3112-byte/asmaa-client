import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'client_screens.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(const AsmaaClientApp());
}

class AppHelper {
  static bool isSoundEnabled = true;

  static void playClick() {
    if (isSoundEnabled) {
      SystemSound.play(SystemSoundType.click);
      HapticFeedback.lightImpact();
    }
  }

  static Future<void> callPhone(String phone) async {
    playClick();
    final url = Uri.parse('tel:$phone');
    if (await canLaunchUrl(url)) await launchUrl(url);
  }
}

class AsmaaClientApp extends StatelessWidget {
  const AsmaaClientApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'عميل أسماء المصطفى',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        primaryColor: const Color(0xFFE65100),
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF6D00)),
        scaffoldBackgroundColor: const Color(0xFFFAFAFA),
        appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF1A1A1A), foregroundColor: Colors.white, centerTitle: true),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFE65100),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
          ),
        ),
      ),
      home: const ClientAuthScreen(),
    );
  }
}

class ClientAuthScreen extends StatefulWidget {
  const ClientAuthScreen({super.key});
  @override
  State<ClientAuthScreen> createState() => _ClientAuthScreenState();
}

class _ClientAuthScreenState extends State<ClientAuthScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _pass = TextEditingController();
  bool _isLogin = true;
  bool _loading = false;

  Future<void> _submit() async {
    AppHelper.playClick();
    setState(() => _loading = true);
    try {
      String email = "${_phone.text.trim()}@asmaa-client.com";
      if (_isLogin) {
        var cred = await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: _pass.text.trim());
        var doc = await FirebaseFirestore.instance.collection('users').doc(cred.user!.uid).get();
        if (doc.exists && (doc['isBanned'] ?? false) == true) {
          await FirebaseAuth.instance.signOut();
          _msg("تم حظر حسابك من الإدارة.");
        } else if (mounted) {
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ClientHomeScreen(uid: cred.user!.uid)));
        }
      } else {
        var cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(email: email, password: _pass.text.trim());
        await FirebaseFirestore.instance.collection('users').doc(cred.user!.uid).set({
          'name': _name.text.trim(),
          'phone': _phone.text.trim(),
          'isBanned': false,
          'ordersCount': 0,
        });
        if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ClientHomeScreen(uid: cred.user!.uid)));
      }
    } catch (e) {
      _msg("تأكد من البيانات المدخلة (كلمة المرور 6 أحرف على الأقل).");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t), backgroundColor: Colors.red));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A1A1A),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.asset('logo.png', height: 95)),
                  const SizedBox(height: 12),
                  const Text("أسماء المصطفى للدليفري", style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: Color(0xFFE65100))),
                  const SizedBox(height: 20),
                  if (!_isLogin) ...[
                    TextField(controller: _name, decoration: const InputDecoration(labelText: "الاسم بالكامل", prefixIcon: Icon(Icons.person))),
                    const SizedBox(height: 12),
                  ],
                  TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: "رقم الهاتف", prefixIcon: Icon(Icons.phone))),
                  const SizedBox(height: 12),
                  TextField(controller: _pass, obscureText: true, decoration: const InputDecoration(labelText: "الرقم السري", prefixIcon: Icon(Icons.lock))),
                  const SizedBox(height: 20),
                  _loading
                      ? const CircularProgressIndicator()
                      : SizedBox(width: double.infinity, child: ElevatedButton(onPressed: _submit, child: Text(_isLogin ? "تسجيل الدخول" : "إنشاء حساب جديد"))),
                  TextButton(
                    onPressed: () => setState(() => _isLogin = !_isLogin),
                    child: Text(_isLogin ? "مستخدم جديد؟ أنشئ حسابك الآن" : "لديك حساب بالفعل؟ سجل دخول"),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
