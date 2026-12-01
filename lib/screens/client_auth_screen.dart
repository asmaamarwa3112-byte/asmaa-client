import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../utils/client_helpers.dart';
import 'client_main_layout.dart';

class ClientAuthScreen extends StatefulWidget {
  const ClientAuthScreen({super.key});

  @override
  State<ClientAuthScreen> createState() => _ClientAuthScreenState();
}

class _ClientAuthScreenState extends State<ClientAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _loginIdController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isLoginMode = true;
  bool _isLoading = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _loginIdController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  String _phoneToEmail(String phone) {
    final clean = phone.replaceAll(RegExp(r'[^0-9]'), '');
    return '$clean@asmaaclient.com';
  }

  String _formatEgyptPhone(String phone) {
    final clean = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.startsWith('01')) return '+2$clean';
    if (clean.startsWith('201')) return '+$clean';
    return '+20$clean';
  }

  Future<void> _submitAuth() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    try {
      final auth = FirebaseAuth.instance;
      final db = FirebaseFirestore.instance;

      if (_isLoginMode) {
        final id = _loginIdController.text.trim();
        final pass = _passwordController.text.trim();
        String email = id;

        if (!id.contains('@')) {
          final clean = id.replaceAll(RegExp(r'[^0-9]'), '');
          final q = await db.collection('clients').where('phone', isEqualTo: clean).limit(1).get();
          email = (q.docs.isNotEmpty && q.docs.first.data()['email'] != null)
              ? q.docs.first.data()['email']
              : _phoneToEmail(clean);
        }
        await auth.signInWithEmailAndPassword(email: email, password: pass);
      } else {
        final name = _nameController.text.trim();
        final phone = _phoneController.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
        final rawEmail = _emailController.text.trim();
        final pass = _passwordController.text.trim();
        final regEmail = rawEmail.isNotEmpty ? rawEmail : _phoneToEmail(phone);

        final cred = await auth.createUserWithEmailAndPassword(email: regEmail, password: pass);
        await cred.user?.updateDisplayName(name);

        final data = {
          'uid': cred.user!.uid,
          'name': name,
          'phone': phone,
          'email': regEmail,
          'realEmail': rawEmail,
          'role': 'client',
          'walletBalance': 0.0,
          'isActive': true,
          'createdAt': FieldValue.serverTimestamp(),
        };
        await db.collection('clients').doc(cred.user!.uid).set(data);
        await db.collection('users').doc(cred.user!.uid).set(data, SetOptions(merge: true));
      }

      await ClientHelpers.playNotificationSound();
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const ClientMainLayout()),
          (route) => false,
        );
      }
    } on FirebaseAuthException catch (e) {
      String msg = 'بيانات الدخول غير صحيحة.';
      if (e.code == 'email-already-in-use') msg = 'هذا الحساب مسجل بالفعل.';
      if (e.code == 'weak-password') msg = 'كلمة السر ضعيفة (6 أحرف على الأقل).';
      _showSnack(msg, isError: true);
    } catch (_) {
      _showSnack('تعذر الاتصال بالخادم، حاول مرة أخرى.', isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// إرسال رسالة استعادة كلمة السر للعميل (على رقمه عبر SMS أو بريده الإلكتروني)
  void _showForgotPasswordDialog() {
    final resetCtrl = TextEditingController(text: _loginIdController.text.trim());
    bool sending = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1E1E1E),
            title: const Text('استعادة كلمة السر', style: TextStyle(color: Colors.amber)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'أدخل رقم هاتفك أو بريدك الإلكتروني وسنرسل لك رسالة استعادة فوراً:',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: resetCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    hintText: 'رقم الهاتف (01xxxxxxxxx) أو Gmail',
                    hintStyle: TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء', style: TextStyle(color: Colors.grey)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.amber),
                onPressed: sending
                    ? null
                    : () async {
                        final input = resetCtrl.text.trim();
                        if (input.isEmpty) return;
                        setDlgState(() => sending = true);

                        if (!input.contains('@')) {
                          // إرسال رسالة SMS بكود تحقق على رقم العميل
                          final egyptPhone = _formatEgyptPhone(input);
                          await FirebaseAuth.instance.verifyPhoneNumber(
                            phoneNumber: egyptPhone,
                            verificationCompleted: (PhoneAuthCredential credential) async {
                              await FirebaseAuth.instance.signInWithCredential(credential);
                              if (mounted) {
                                Navigator.pushAndRemoveUntil(
                                  context,
                                  MaterialPageRoute(builder: (_) => const ClientMainLayout()),
                                  (route) => false,
                                );
                              }
                            },
                            verificationFailed: (FirebaseAuthException e) {
                              setDlgState(() => sending = false);
                              _showSnack('تعذر إرسال الرسالة، تأكد من رقم الهاتف.', isError: true);
                            },
                            codeSent: (String verificationId, int? resendToken) {
                              if (ctx.mounted) Navigator.pop(ctx);
                              _showSmsCodeDialog(verificationId);
                            },
                            codeAutoRetrievalTimeout: (String verificationId) {},
                          );
                        } else {
                          try {
                            await FirebaseAuth.instance.sendPasswordResetEmail(email: input);
                            if (ctx.mounted) Navigator.pop(ctx);
                            _showSnack('تم إرسال رسالة استعادة كلمة السر إلى ($input)');
                          } catch (_) {
                            setDlgState(() => sending = false);
                            _showSnack('تأكد من البريد الإلكتروني وحاول مرة أخرى.', isError: true);
                          }
                        }
                      },
                child: Text(
                  sending ? 'جاري الإرسال...' : 'إرسال الرسالة',
                  style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// إدخال كود الرسالة (SMS) الذي وصل لهاتف العميل للدخول الفوري
  void _showSmsCodeDialog(String verificationId) {
    final codeCtrl = TextEditingController();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          title: const Text('أدخل كود الرسالة', style: TextStyle(color: Colors.amber)),
          content: TextField(
            controller: codeCtrl,
            keyboardType: TextInputType.number,
            style: const TextStyle(color: Colors.white, fontSize: 18, letterSpacing: 4),
            decoration: const InputDecoration(hintText: '6 أرقام'),
          ),
          actions: [
            .
                          ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.amber),
                onPressed: () async {
                  try {
                    final cred = PhoneAuthProvider.credential(
                      verificationId: verificationId,
                      smsCode: codeCtrl.text.trim(),
                    );
                    await FirebaseAuth.instance.signInWithCredential(cred);
                    if (mounted) {
                      Navigator.pushAndRemoveUntil(
                        context,
                        MaterialPageRoute(builder: (_) => const ClientMainLayout()),
                        (route) => false,
                      );
                    }
                  } catch (_) {
                    _showSnack('الكود غير صحيح، حاول مرة أخرى.', isError: true);
                  }
                },
                child: const Text('تأكيد الدخول', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: isError ? Colors.redAccent : Colors.green),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF121212),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.local_shipping_rounded, size: 70, color: Colors.amber),
                    const SizedBox(height: 10),
                    const Text('أسماء المصطفى للتوصيل', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 20),
                    if (_isLoginMode)
                      TextFormField(
                        controller: _loginIdController,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'رقم الهاتف أو البريد الإلكتروني (Gmail)',
                          prefixIcon: const Icon(Icons.person_outline, color: Colors.amber),
                          filled: true,
                          fillColor: const Color(0xFF1E1E1E),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'مطلوب' : null,
                      )
                    else ...[
                      TextFormField(
                        controller: _nameController,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'الاسم الكامل',
                          prefixIcon: const Icon(Icons.badge_outlined, color: Colors.amber),
                          filled: true,
                          fillColor: const Color(0xFF1E1E1E),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        validator: (v) => (v == null || v.trim().length < 3) ? 'أدخل الاسم' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'رقم الهاتف',
                          prefixIcon: const Icon(Icons.phone_android, color: Colors.amber),
                          filled: true,
                          fillColor: const Color(0xFF1E1E1E),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        validator: (v) => (v == null || v.trim().length < 10) ? 'أدخل رقم هاتف صحيح' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'البريد الإلكتروني (اختياري)',
                          prefixIcon: const Icon(Icons.email_outlined, color: Colors.amber),
                          filled: true,
                          fillColor: const Color(0xFF1E1E1E),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'كلمة السر',
                        prefixIcon: const Icon(Icons.lock_outline, color: Colors.amber),
                        suffixIcon: IconButton(
                          icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility, color: Colors.grey),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                        filled: true,
                        fillColor: const Color(0xFF1E1E1E),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      validator: (v) => (v == null || v.length < 6) ? '6 أحرف على الأقل' : null,
                    ),
                    if (_isLoginMode)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: _showForgotPasswordDialog,
                          child: const Text('هل نسيت كلمة السر؟', style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold)),
                        ),
                      ),
                    const SizedBox(height: 14),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.amber, padding: const EdgeInsets.symmetric(vertical: 14)),
                      onPressed: _isLoading ? null : _submitAuth,
                      child: Text(_isLoading ? 'جاري التحميل...' : (_isLoginMode ? 'تسجيل الدخول' : 'إنشاء حساب جديد'), style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _isLoginMode = !_isLoginMode),
                      child: Text(_isLoginMode ? 'ليس لديك حساب؟ أنشئ حساباً جديداً' : 'لديك حساب بالفعل؟ سجّل الدخول', style: const TextStyle(color: Colors.white70)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
