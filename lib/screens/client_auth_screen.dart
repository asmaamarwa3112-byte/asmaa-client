import 'dart:math';
import 'package:url_launcher/url_launcher.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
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

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, textDirection: TextDirection.rtl),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      ),
    );
  }

  Future<void> _signInWithGoogle() async {
    setState(() => _isLoading = true);
    try {
      final GoogleSignInAccount? googleUser = await GoogleSignIn().signIn();
      if (googleUser == null) {
        setState(() => _isLoading = false);
        return;
      }
      final googleAuth = await googleUser.authentication;
      final cred = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      final userCred = await FirebaseAuth.instance.signInWithCredential(cred);
      final user = userCred.user!;
      final db = FirebaseFirestore.instance;
      final docRef = db.collection('clients').doc(user.uid);
      final existing = await docRef.get();

      String savedPhone = existing.data()?['phone']?.toString() ?? '';
      if (!existing.exists) {
        final data = {
          'uid': user.uid,
          'name': user.displayName ?? googleUser.displayName ?? 'عميل جوجل',
          'phone': '',
          'email': user.email ?? googleUser.email,
          'realEmail': user.email ?? googleUser.email,
          'role': 'client',
          'walletBalance': 0.0,
          'isActive': true,
          'createdAt': FieldValue.serverTimestamp(),
        };
        await docRef.set(data);
        await db.collection('users').doc(user.uid).set(data, SetOptions(merge: true));
      }
      if (savedPhone.isEmpty && mounted) {
        await _askPhoneAfterGoogle(user.uid);
      }
      await ClientHelpers.playNotificationSound();
      if (mounted) {
        Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const ClientMainLayout()), (_) => false);
      }
    } catch (_) {
      _showSnack('تعذر الدخول بحساب Google، تأكد من تفعيل SHA-1 في Firebase.', isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
    Future<void> _askPhoneAfterGoogle(String uid) async {
    final phoneCtrl = TextEditingController();
    bool sending = false;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1E1E1E),
            title: const Text('تأكيد رقم هاتف العميل برسالة SMS', style: TextStyle(color: Colors.amber, fontSize: 15)),
            content: TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(hintText: '01xxxxxxxxx', hintStyle: TextStyle(color: Colors.grey)),
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.amber),
                onPressed: sending
                    ? null
                    : () async {
                        final clean = phoneCtrl.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
                        if (clean.length < 11) {
                          _showSnack('يرجى إدخال رقم موبايل مصري صحيح (11 رقم)', isError: true);
                          return;
                        }
                        setDlgState(() => sending = true);
                        final existingPhone = await FirebaseFirestore.instance.collection('clients').where('phone', isEqualTo: clean).limit(1).get();
                        if (existingPhone.docs.isNotEmpty && existingPhone.docs.first.id != uid) {
                          setDlgState(() => sending = false);
                          _showSnack('رقم الهاتف مسجل بحساب آخر بالفعل', isError: true);
                          return;
                        }
                        await FirebaseAuth.instance.verifyPhoneNumber(
                          phoneNumber: _formatEgyptPhone(clean),
                          verificationCompleted: (cred) async {
                            try {
                              await FirebaseAuth.instance.currentUser?.linkWithCredential(cred);
                            } catch (_) {}
                            await FirebaseFirestore.instance.collection('clients').doc(uid).set({'phone': clean, 'phoneVerified': true}, SetOptions(merge: true));
                            await FirebaseFirestore.instance.collection('users').doc(uid).set({'phone': clean, 'phoneVerified': true}, SetOptions(merge: true));
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                          verificationFailed: (e) {
                            setDlgState(() => sending = false);
                            _showSnack('تعذر إرسال كود SMS: ${e.message ?? "تأكد من الرقم"}', isError: true);
                          },
                          codeSent: (verId, _) async {
                            if (ctx.mounted) Navigator.pop(ctx);
                            await _verifyLinkSmsCode(verId, uid, clean);
                          },
                          codeAutoRetrievalTimeout: (_) {},
                        );
                      },
                child: Text(sending ? 'جاري الإرسال...' : 'إرسال كود التفعيل', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _verifyLinkSmsCode(String verificationId, String uid, String cleanPhone) async {
    final codeCtrl = TextEditingController();
    bool verifying = false;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1E1E1E),
            title: const Text('أدخل كود التفعيل SMS (6 أرقام)', style: TextStyle(color: Colors.amber, fontSize: 15)),
            content: TextField(
              controller: codeCtrl,
              keyboardType: TextInputType.number,
              maxLength: 6,
              style: const TextStyle(color: Colors.white, letterSpacing: 4, fontSize: 18),
              textAlign: TextAlign.center,
              decoration: const InputDecoration(hintText: '000000', hintStyle: TextStyle(color: Colors.grey)),
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.amber),
                onPressed: verifying
                    ? null
                    : () async {
                        final code = codeCtrl.text.trim();
                        if (code.length < 6) return;
                        setDlgState(() => verifying = true);
                        try {
                          final cred = PhoneAuthProvider.credential(verificationId: verificationId, smsCode: code);
                          try {
                            await FirebaseAuth.instance.currentUser?.linkWithCredential(cred);
                          } catch (_) {}
                          await FirebaseFirestore.instance.collection('clients').doc(uid).set({'phone': cleanPhone, 'phoneVerified': true}, SetOptions(merge: true));
                          await FirebaseFirestore.instance.collection('users').doc(uid).set({'phone': cleanPhone, 'phoneVerified': true}, SetOptions(merge: true));
                          if (ctx.mounted) Navigator.pop(ctx);
                          _showSnack('تم توثيق رقم الهاتف بنجاح ✔');
                        } catch (_) {
                          setDlgState(() => verifying = false);
                          _showSnack('كود التفعيل غير صحيح، حاول مرة أخرى', isError: true);
                        }
                      },
                child: Text(verifying ? 'جاري التحقق...' : 'تأكيد الرقم', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submitAuth() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      final auth = FirebaseAuth.instance;
      final db = FirebaseFirestore.instance;
      if (_isLoginMode) {
        final inp = _loginIdController.text.trim();
        final pass = _passwordController.text.trim();
        String email = inp;
        if (!inp.contains('@')) {
          final clean = inp.replaceAll(RegExp(r'[^0-9]'), '');
          final q = await db.collection('clients').where('phone', isEqualTo: clean).limit(1).get();
          email = (q.docs.isNotEmpty && q.docs.first.data()['email'] != null)
              ? q.docs.first.data()['email']
              : _phoneToEmail(clean);
        }
        await auth.signInWithEmailAndPassword(email: email, password: pass);
      } else {
        final name = _nameController.text.trim();
        final phone = _phoneController.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
        if (phone.length < 11) {
          _showSnack('يرجى إدخال رقم موبايل مصري صحيح (11 رقم)', isError: true);
          if (mounted) setState(() => _isLoading = false);
          return;
        }
        final existingPhone = await db.collection('clients').where('phone', isEqualTo: phone).limit(1).get();
        if (existingPhone.docs.isNotEmpty) {
          _showSnack('رقم الهاتف مسجل بحساب آخر بالفعل، يرجى تسجيل الدخول', isError: true);
          if (mounted) setState(() => _isLoading = false);
          return;
        }
        final rawEmail = _emailController.text.trim();
        final pass = _passwordController.text.trim();
        final regEmail = rawEmail.isNotEmpty ? rawEmail : _phoneToEmail(phone);
        final cred = await auth.createUserWithEmailAndPassword(email: regEmail, password: pass);
        await cred.user?.updateDisplayName(name);
        final data = {
          'uid': cred.user!.uid,
          'name': name,
          'phone': phone,
          'phoneVerified': false,
          'email': regEmail,
          'realEmail': rawEmail,
          'role': 'client',
          'walletBalance': 0.0,
          'isActive': true,
          'createdAt': FieldValue.serverTimestamp(),
        };
        await db.collection('clients').doc(cred.user!.uid).set(data);
        await db.collection('users').doc(cred.user!.uid).set(data, SetOptions(merge: true));
          Future<bool> _verifyViaWhatsAppOrSms(String uid, String rawPhone) async {
    final cleanPhone = rawPhone.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final otpCode = (100000 + Random().nextInt(900000)).toString();
    await FirebaseFirestore.instance.collection('clients').doc(uid).set({
      'pendingOtp': otpCode,
    }, SetOptions(merge: true));

    final codeCtrl = TextEditingController();
    bool isVerified = false;

    if (!mounted) return false;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('تأكيد رقم الهاتف عبر واتساب', style: TextStyle(color: Color(0xFF8E1C58), fontWeight: FontWeight.bold, fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('اضغط على زر واتساب لاستلام كود التفعيل على رقم ($cleanPhone) ثم أدخل الكود بالأسفل:', style: const TextStyle(color: Colors.black87, fontSize: 13)),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 12)),
                  icon: const Icon(Icons.chat),
                  label: const Text('استلام كود التفعيل على واتساب', style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () async {
                    final intlPhone = cleanPhone.startsWith('0') ? '2$cleanPhone' : cleanPhone;
                    final msg = Uri.encodeComponent('كود التفعيل الخاص بك في تطبيق أسماء المصطفى للتوصيل هو: $otpCode');
                    final waUri = Uri.parse('https://wa.me');
                    await launchUrl(waUri, mode: LaunchMode.externalApplication);
                  },
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: codeCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.black, letterSpacing: 6, fontSize: 20, fontWeight: FontWeight.bold),
                decoration: const InputDecoration(hintText: 'أدخل الكود (6 أرقام)', border: OutlineInputBorder()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF8E1C58), foregroundColor: Colors.white),
              onPressed: () async {
                if (codeCtrl.text.trim() == otpCode) {
                  await FirebaseFirestore.instance.collection('clients').doc(uid).set({
                    'phoneVerified': true,
                    'pendingOtp': FieldValue.delete(),
                  }, SetOptions(merge: true));
                  await FirebaseFirestore.instance.collection('users').doc(uid).set({'phoneVerified': true}, SetOptions(merge: true));
                  isVerified = true;
                  if (ctx.mounted) Navigator.pop(ctx);
                  _showSnack('تم تأكيد رقم الهاتف بنجاح ✔');
                } else {
                  _showSnack('كود التفعيل غير صحيح، تأكد من الكود في واتساب', isError: true);
                }
              },
              child: const Text('تأكيد ودخول', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    return isVerified;
  }

      await ClientHelpers.playNotificationSound();
      if (mounted) {
        Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const ClientMainLayout()), (_) => false);
      }
    } on FirebaseAuthException catch (e) {
      String msg = 'بيانات الدخول غير صحيحة';
      if (e.code == 'email-already-in-use') msg = 'هذا الحساب مسجل بالفعل، اضغط تسجيل الدخول';
      if (e.code == 'weak-password') msg = 'كلمة المرور ضعيفة (6 أحرف على الأقل)';
      _showSnack(msg, isError: true);
    } catch (_) {
      _showSnack('تعذر الاتصال، حاول مرة أخرى', isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
  void _showSmsCodeDialog(String verificationId) {
 final codeCtrl = TextEditingController();
    bool verifying = false;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1E1E1E),
            title: const Text('تأكيد رمز SMS', style: TextStyle(color: Colors.amber)),
            content: TextField(
              controller: codeCtrl,
              keyboardType: TextInputType.number,
              maxLength: 6,
              style: const TextStyle(color: Colors.white, letterSpacing: 4, fontSize: 18),
              textAlign: TextAlign.center,
              decoration: const InputDecoration(hintText: 'أدخل رمز التحقق (6 أرقام)', hintStyle: TextStyle(color: Colors.grey, fontSize: 13)),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.amber),
                onPressed: verifying ? null : () async {
                  final code = codeCtrl.text.trim();
                  if (code.length < 6) return;
                  setDlgState(() => verifying = true);
                  try {
                    final cred = PhoneAuthProvider.credential(verificationId: verificationId, smsCode: code);
                    await FirebaseAuth.instance.signInWithCredential(cred);
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const ClientMainLayout()), (_) => false);
                  } catch (_) {
                    setDlgState(() => verifying = false);
                    _showSnack('رمز التحقق غير صحيح.', isError: true);
                  }
                },
                child: Text(verifying ? 'جاري التحقق...' : 'تأكيد', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }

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
            content: TextField(
              controller: resetCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(hintText: 'رقم الهاتف (01xxxxxxxxx) أو Gmail', hintStyle: TextStyle(color: Colors.grey, fontSize: 13)),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.amber),
                onPressed: sending ? null : () async {
                  final input = resetCtrl.text.trim();
                  if (input.isEmpty) return;
                  setDlgState(() => sending = true);
                  if (!input.contains('@')) {
                    await FirebaseAuth.instance.verifyPhoneNumber(
                      phoneNumber: _formatEgyptPhone(input),
                      verificationCompleted: (cred) async {
                        await FirebaseAuth.instance.signInWithCredential(cred);
                        if (mounted) Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const ClientMainLayout()), (_) => false);
                      },
                      verificationFailed: (_) {
                        setDlgState(() => sending = false);
                        _showSnack('تعذر إرسال الرسالة، تأكد من رقم الهاتف.', isError: true);
                      },
                      codeSent: (verId, _) {
                        if (ctx.mounted) Navigator.pop(ctx);
                        _showSmsCodeDialog(verId);
                      },
                      codeAutoRetrievalTimeout: (_) {},
                    );
                  } else {
                    try {
                      await FirebaseAuth.instance.sendPasswordResetEmail(email: input);
                      if (ctx.mounted) Navigator.pop(ctx);
                      _showSnack('تم إرسال رسالة الاستعادة إلى ($input)');
                    } catch (_) {
                      setDlgState(() => sending = false);
                      _showSnack('تأكد من البريد الإلكتروني وحاول مرة أخرى.', isError: true);
                    }
                  }
                },
                child: Text(sending ? 'جاري الإرسال...' : 'إرسال', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const brandColor = Color(0xFF8E1C58);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F7F9),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, 4))],
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: const BoxDecoration(color: Color(0xFFFCE4EC), shape: BoxShape.circle),
                        child: const Icon(Icons.delivery_dining, size: 54, color: brandColor),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'أسماء المصطفى للتوصيل',
                        style: TextStyle(color: brandColor, fontSize: 21, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: brandColor),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _isLoading ? null : _signInWithGoogle,
                          icon: const Icon(Icons.g_mobiledata, color: brandColor, size: 30),
                          label: const Text('الدخول السريع عبر Google', style: TextStyle(color: brandColor, fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 14),
                        child: Text('أو باستخدام الهاتف / البريد', style: TextStyle(color: Colors.black54, fontSize: 13)),
                      ),
                      if (!_isLoginMode) ...[
                        TextFormField(controller: _nameController, style: const TextStyle(color: Colors.black87), decoration: _dec('الاسم بالكامل', Icons.person)),
                        const SizedBox(height: 12),
                        TextFormField(controller: _phoneController, keyboardType: TextInputType.phone, style: const TextStyle(color: Colors.black87), decoration: _dec('رقم الهاتف (01xxxxxxxxx)', Icons.phone)),
                        const SizedBox(height: 12),
                        TextFormField(controller: _emailController, keyboardType: TextInputType.emailAddress, style: const TextStyle(color: Colors.black87), decoration: _dec('البريد الإلكتروني (اختياري)', Icons.email)),
                        const SizedBox(height: 12),
                      ] else ...[
                        TextFormField(controller: _loginIdController, style: const TextStyle(color: Colors.black87), decoration: _dec('رقم الهاتف أو البريد الإلكتروني', Icons.person)),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        style: const TextStyle(color: Colors.black87),
                        decoration: _dec('كلمة السر', Icons.lock).copyWith(
                          suffixIcon: IconButton(
                            icon: Icon(_obscurePassword ? Icons.visibility : Icons.visibility_off, color: Colors.black54),
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                          ),
                        ),
                        validator: (v) => (v == null || v.length < 6) ? '6 أحرف على الأقل' : null,
                      ),
                      if (_isLoginMode)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: _showForgotPasswordDialog,
                            child: const Text('نسيت كلمة السر؟', style: TextStyle(color: brandColor)),
                          ),
                        ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: brandColor,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _isLoading ? null : _submitAuth,
                          child: _isLoading
                              ? const CircularProgressIndicator(color: Colors.white)
                              : Text(
                                  _isLoginMode ? 'دخول' : 'إنشاء حساب',
                                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                                ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () {
                          ClientHelpers.playSound();
                          setState(() => _isLoginMode = !_isLoginMode);
                        },
                        child: Text(
                          _isLoginMode ? 'ليس لديك حساب؟ إنشاء حساب جديد' : 'لديك حساب بالفعل؟ تسجيل الدخول',
                          style: const TextStyle(color: brandColor, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _dec(String label, IconData icon) {
    const brandColor = Color(0xFF8E1C58);
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.black54, fontSize: 13),
      prefixIcon: Icon(icon, color: brandColor),
      filled: true,
      fillColor: const Color(0xFFF6F7F9),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: brandColor, width: 1.5),
      ),
    );
  }
}
