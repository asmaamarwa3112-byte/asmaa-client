import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../utils/client_helpers.dart';
import 'client_b2b.dart';
import 'client_main_layout.dart';

class ClientAuthScreen extends StatefulWidget {
  const ClientAuthScreen({super.key});

  @override
  State<ClientAuthScreen> createState() => _ClientAuthScreenState();
}

class _ClientAuthScreenState extends State<ClientAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _isLogin = true;
  bool _isLoading = false;
  bool _obscurePass = true;

  static const Color kPrimary = Color(0xFF880E4F);

  String _phoneToEmail(String cleanPhone) => '$cleanPhone@asmaaclient.app';

  void _showMsg(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    await ClientHelpers.playClick();
    setState(() => _isLoading = true);

    final cleanPhone = _phoneCtrl.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final password = _passwordCtrl.text.trim();
    final authEmail = _phoneToEmail(cleanPhone);
    final db = FirebaseFirestore.instance;

    try {
      if (_isLogin) {
        final existing = await db
            .collection('clients')
            .where('phone', isEqualTo: cleanPhone)
            .limit(1)
            .get();
        if (existing.docs.isEmpty) {
          _showMsg('هذا الرقم غير مسجل، يرجى إنشاء حساب جديد أولاً', isError: true);
          setState(() => _isLoading = false);
          return;
        }
        final clientData = existing.docs.first.data();
        if (clientData['isActive'] == false) {
          _showMsg('تم إيقاف هذا الحساب من قبل الإدارة', isError: true);
          setState(() => _isLoading = false);
          return;
        }

        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: authEmail,
          password: password,
        );
      } else {
        // منع تعدد الحسابات لنفس رقم الموبايل
        final existing = await db
            .collection('clients')
            .where('phone', isEqualTo: cleanPhone)
            .limit(1)
            .get();
        if (existing.docs.isNotEmpty) {
          _showMsg('هذا الرقم مسجل بحساب بالفعل ولا يمكن إنشاء حساب آخر بنفس الرقم', isError: true);
          setState(() => _isLoading = false);
          return;
        }

        final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: authEmail,
          password: password,
        );
        final uid = cred.user!.uid;
        final name = _nameCtrl.text.trim();
        await cred.user?.updateDisplayName(name);

        final data = {
          'uid': uid,
          'name': name,
          'phone': cleanPhone,
          'email': authEmail,
          'role': 'client',
          'isActive': true,
          'banotaVerified': false,
          'savedAddresses': [],
          'createdAt': FieldValue.serverTimestamp(),
        };

        await db.collection('clients').doc(uid).set(data);
        await db.collection('users').doc(uid).set(data, SetOptions(merge: true));
      }

      await ClientHelpers.playAlert();
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const ClientMainLayout()),
          (_) => false,
        );
      }
    } on FirebaseAuthException catch (e) {
      String msg = 'تأكد من رقم الموبايل وكلمة السر';
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        msg = 'كلمة السر غير صحيحة';
      } else if (e.code == 'email-already-in-use') {
        msg = 'هذا الرقم مسجل بحساب بالفعل';
      } else if (e.code == 'weak-password') {
        msg = 'كلمة السر يجب ألا تقل عن 6 أحرف أو أرقام';
      }
      _showMsg(msg, isError: true);
    } catch (_) {
      _showMsg('حدث خطأ في الاتصال، حاول مرة أخرى', isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label, IconData icon, {Widget? suffix}) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: kPrimary),
      suffixIcon: suffix,
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: kPrimary, width: 1.8),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFFDF8FA),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset(
                        'assets/logo.png',
                        height: 92,
                        width: 92,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'عميل أسماء المصطفى',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: kPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'خدمات التوصيل والمشاوير السريعة في جميع أنحاء مصر',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    const SizedBox(height: 22),
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: kPrimary.withOpacity(0.08),
                            blurRadius: 15,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Text(
                            _isLogin ? 'تسجيل الدخول' : 'إنشاء حساب عميل جديد',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: kPrimary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (!_isLogin) ...[
                            TextFormField(
                              controller: _nameCtrl,
                              decoration: _dec('الاسم بالكامل', Icons.person),
                              validator: (v) =>
                                  (v == null || v.trim().length < 3) ? 'اكتب اسمك بالكامل' : null,
                            ),
                            const SizedBox(height: 12),
                          ],
                          TextFormField(
                            controller: _phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: _dec('رقم الموبايل (11 رقم)', Icons.phone_android),
                            validator: (v) {
                              final c = (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                              if (c.length != 11 || !c.startsWith('01')) {
                                return 'يرجى إدخال رقم موبايل مصري صحيح (11 رقم)';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _passwordCtrl,
                            obscureText: _obscurePass,
                            decoration: _dec(
                              'كلمة السر',
                              Icons.lock_outline,
                              suffix: IconButton(
                                icon: Icon(
                                  _obscurePass ? Icons.visibility_off : Icons.visibility,
                                  color: Colors.grey,
                                ),
                                onPressed: () => setState(() => _obscurePass = !_obscurePass),
                              ),
                            ),
                            validator: (v) =>
                                (v == null || v.trim().length < 6) ? 'كلمة السر 6 أحرف/أرقام على الأقل' : null,
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: kPrimary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: _isLoading ? null : _submit,
                              child: _isLoading
                                  ? const CircularProgressIndicator(color: Colors.white)
                                  : Text(
                                      _isLogin ? 'دخول التطبيق' : 'إنشاء الحساب والدخول',
                                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextButton(
                            onPressed: () => setState(() => _isLogin = !_isLogin),
                            child: Text(
                              _isLogin
                                  ? 'عميل جديد؟ أنشئ حسابك الآن'
                                  : 'لديك حساب بالفعل؟ سجل الدخول',
                              style: const TextStyle(
                                color: kPrimary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: kPrimary,
                          side: const BorderSide(color: kPrimary, width: 1.4),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () {
                          ClientHelpers.playClick();
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const ClientB2BScreen()),
                          );
                        },
                        icon: const Icon(Icons.storefront),
                        label: const Text(
                          'دخول الصيدليات والمتاجر المتعاقدة (B2B)',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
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
