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

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _loginIdentifierController = TextEditingController(); // هاتف أو إيميل
  final TextEditingController _passwordController = TextEditingController();

  bool _isLoginMode = true;
  bool _isLoading = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _loginIdentifierController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  /// تحويل رقم الهاتف إلى بريد افتراضي في حال لم يُدخل العميل إيميل شخصي
  String _phoneToFallbackEmail(String phone) {
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');
    return '$cleanPhone@asmaaclient.com';
  }

  /// تنفيذ تسجيل الدخول أو إنشاء الحساب
  Future<void> _submitAuth() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final auth = FirebaseAuth.instance;
      final firestore = FirebaseFirestore.instance;

      if (_isLoginMode) {
        // --- وضع تسجيل الدخول (برقم الهاتف أو البريد الإلكتروني) ---
        final identifier = _loginIdentifierController.text.trim();
        final password = _passwordController.text.trim();
        String emailToUse = identifier;

        // إذا أدخل العميل رقم هاتف وليس بريداً إلكترونياً
        if (!identifier.contains('@')) {
          final cleanPhone = identifier.replaceAll(RegExp(r'[^0-9]'), '');
          // نبحث أولاً في قاعدة البيانات عن الحساب المرتبط برقم الهاتف
          final query = await firestore
              .collection('clients')
              .where('phone', isEqualTo: cleanPhone)
              .limit(1)
              .get();

          if (query.docs.isNotEmpty && query.docs.first.data()['email'] != null) {
            emailToUse = query.docs.first.data()['email'];
          } else {
            emailToUse = _phoneToFallbackEmail(cleanPhone);
          }
        }

        await auth.signInWithEmailAndPassword(
          email: emailToUse,
          password: password,
        );
      } else {
        // --- وضع إنشاء حساب جديد ---
        final name = _nameController.text.trim();
        final phone = _phoneController.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
        final rawEmail = _emailController.text.trim();
        final password = _passwordController.text.trim();

        final emailToRegister = rawEmail.isNotEmpty
            ? rawEmail
            : _phoneToFallbackEmail(phone);

        final cred = await auth.createUserWithEmailAndPassword(
          email: emailToRegister,
          password: password,
        );

        await cred.user?.updateDisplayName(name);

        final clientData = {
          'uid': cred.user!.uid,
          'name': name,
          'phone': phone,
          'email': emailToRegister,
          'realEmail': rawEmail,
          'role': 'client',
          'walletBalance': 0.0,
          'isActive': true,
          'createdAt': FieldValue.serverTimestamp(),
        };

        // الحفظ في مجموعتي clients و users لضمان التوافق التام مع تطبيق الإدارة والكابتن
        await firestore.collection('clients').doc(cred.user!.uid).set(clientData);
        await firestore.collection('users').doc(cred.user!.uid).set(clientData, SetOptions(merge: true));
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
      String msg = 'حدث خطأ أثناء المصادقة، تأكد من البيانات.';
      if (e.code == 'user-not-found' || e.code == 'invalid-credential') {
        msg = 'بيانات الدخول غير صحيحة، تأكد من الهاتف/البريد وكلمة السر.';
      } else if (e.code == 'wrong-password') {
        msg = 'كلمة السر غير صحيحة.';
      } else if (e.code == 'email-already-in-use') {
        msg = 'هذا البريد الإلكتروني أو رقم الهاتف مسجل بالفعل.';
      } else if (e.code == 'weak-password') {
        msg = 'كلمة السر ضعيفة، يجب أن تكون 6 أحرف على الأقل.';
      }
      _showSnack(msg, isError: true);
    } catch (e) {
      _showSnack('تعذر الاتصال بالخادم، حاول مرة أخرى.', isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// نافذة "هل نسيت كلمة السر؟" لإرسال رسالة استعادة للعميل
  void _showForgotPasswordDialog() {
    final TextEditingController resetController = TextEditingController(
      text: _loginIdentifierController.text.trim(),
    );
    bool isSending = false;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: const Color(0xFF1E1E1E),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                title: const Row(
                  children: [
                    Icon(Icons.lock_reset, color: Colors.amber),
                    SizedBox(width: 8),
                    Text('استعادة كلمة السر', style: TextStyle(color: Colors.white, fontSize: 17)),
                  ],
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'أدخل بريدك الإلكتروني (Gmail) أو رقم هاتفك المسجل وسنرسل لك رسالة لإعادة تعيين كلمة السر فوراً:',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: resetController,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: 'البريد الإلكتروني أو رقم الهاتف',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon: const Icon(Icons.email_outlined, color: Colors.amber),
                        filled: true,
                        fillColor: Colors.black26,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إلغاء', style: TextStyle(color: Colors.grey)),
                          )       
                    ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.amber),
                    onPressed: isSending
                        ? null
                        : () async {
                            final input = resetController.text.trim();
                            if (input.isEmpty) {
                              _showSnack('يرجى إدخال البريد الإلكتروني أو رقم الهاتف', isError: true);
                              return;
                            ),
                            setDialogState(() => isSending = true);
                            try {
                              String targetEmail = input;
                              if (!input.contains('@')) {
                                final cleanPhone = input.replaceAll(RegExp(r'[^0-9]'), '');
                                final snap = await FirebaseFirestore.instance
                                    .collection('clients')
                                    .where('phone', isEqualTo: cleanPhone)
                                    .limit(1)
                                    .get();
                                if (snap.docs.isNotEmpty) {
                                  final data = snap.docs.first.data();
                                  targetEmail = (data['realEmail'] != null &&
                                          data['realEmail'].toString().isNotEmpty)
                                      ? data['realEmail']
                                      : (data['email'] ?? '');
                                }
                              }
                              if (targetEmail.contains('@') &&
                                  !targetEmail.endsWith('@asmaaclient.com')) {
                                await FirebaseAuth.instance
                                    .sendPasswordResetEmail(email: targetEmail);
                                if (ctx.mounted) Navigator.pop(ctx);
                                _showSnack('تم إرسال رسالة استعادة كلمة السر إلى ($targetEmail)');
                              } else {
                                if (ctx.mounted) Navigator.pop(ctx);
                                _showSnack('جاري تحويلك للدعم الفني لاستعادة حسابك...', isError: true);
                                await ClientHelpers.openSupportWhatsApp(
                                  customMessage: 'السلام عليكم، نسيت كلمة السر لحسابي المسجل برقم: $input',
                                );
                              }
                            } catch (e) {
                              setDialogState(() => isSending = false);
                              _showSnack('تأكد من صحة البريد الإلكتروني وحاول مرة أخرى.', isError: true);
                            }
                          },
                                child: isSending
                        ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                        : const Text('إرسال الرسالة', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.redAccent : Colors.green,
        duration: const Duration(seconds: 4),
      ),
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
                    const Text(
                      'أسماء المصطفى للتوصيل',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _isLoginMode
                          ? 'سجّل الدخول برقم الهاتف أو البريد الإلكتروني للمتابعة'
                          : 'أنشئ حسابك الآن لطلب التوصيل ومتابعة الكابتن',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white60, fontSize: 13),
                    ),
                    const SizedBox(height: 24),
                    if (_isLoginMode) ...[
                      TextFormField(
                        controller: _loginIdentifierController,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'رقم الهاتف أو البريد الإلكتروني (Gmail)',
                          labelStyle: const TextStyle(color: Colors.white70),
                          prefixIcon: const Icon(Icons.person_outline, color: Colors.amber),
                          filled: true,
                          fillColor: const Color(0xFF1E1E1E),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        validator: (val) => (val == null || val.trim().isEmpty) ? 'يرجى إدخال الهاتف أو البريد الإلكتروني' : null,
                      ),
                    ] else ...[
                      TextFormField(
                        controller: _nameController,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'الاسم الكامل',
                          labelStyle: const TextStyle(color: Colors.white70),
                          prefixIcon: const Icon(Icons.badge_outlined, color: Colors.amber),
                          filled: true,
                          fillColor: const Color(0xFF1E1E1E),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        validator: (val) => (val == null || val.trim().length < 3) ? 'أدخل الاسم بالكامل' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'رقم الهاتف (مثال: 010xxxxxxxx)',
                          labelStyle: const TextStyle(color: Colors.white70),
                          prefixIcon: const Icon(Icons.phone_android, color: Colors.amber),
                          filled: true,
                          fillColor: const Color(0xFF1E1E1E),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        validator: (val) => (val == null || val.trim().length < 10) ? 'أدخل رقم هاتف صحيح' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'البريد الإلكتروني (Gmail - مهم لاستعادة كلمة السر)',
                          labelStyle: const TextStyle(color: Colors.white70),
                          prefixIcon: const Icon(Icons.email_outlined, color: Colors.amber),
                          filled: true,
                          fillColor: const Color(0xFF1E1E1E),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) return 'يرجى إدخال البريد الإلكتروني';
                          if (!val.contains('@')) return 'أدخل بريد إلكتروني صحيح';
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'كلمة السر',
                        labelStyle: const TextStyle(color: Colors.white70),
                        prefixIcon: const Icon(Icons.lock_outline, color: Colors.amber),
                        suffixIcon: IconButton(
                          icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility, color: Colors.grey),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                        filled: true,
                        fillColor: const Color(0xFF1E1E1E),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      validator: (val) => (val == null || val.length < 6) ? 'كلمة السر يجب ألا تقل عن 6 أحرف' : null,
                    ),
                    if (_isLoginMode)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: _showForgotPasswordDialog,
                          child: const Text('هل نسيت كلمة السر؟', style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold)),
                        ),
                      ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.amber,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _isLoading ? null : _submitAuth,
                      child: _isLoading
                          ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.black))
                          : Text(_isLoginMode ? 'تسجيل الدخول' : 'إنشاء حساب جديد', style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => setState(() => _isLoginMode = !_isLoginMode),
                      child: Text(
                        _isLoginMode ? 'ليس لديك حساب؟ أنشئ حساباً جديداً الآن' : 'لديك حساب بالفعل؟ سجّل الدخول',
                        style: const TextStyle(color: Colors.white70, fontSize: 14),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.green),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => ClientHelpers.openSupportWhatsApp(),
                      icon: const Icon(Icons.support_agent, color: Colors.greenAccent),
                      label: const Text('تواصل مع الدعم الفني واتساب (01275232580)', style: TextStyle(color: Colors.greenAccent, fontSize: 12)),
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
