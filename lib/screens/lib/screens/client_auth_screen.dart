import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'client_main_layout.dart';

class ClientAuthScreen extends StatefulWidget {
  const ClientAuthScreen({super.key});

  @override
  State<ClientAuthScreen> createState() => _ClientAuthScreenState();
}

class _ClientAuthScreenState extends State<ClientAuthScreen> {
  final _phoneController = TextEditingController();
  final _passController = TextEditingController();
  final _nameController = TextEditingController();
  bool _isLogin = true;
  bool _loading = false;

  String _phoneToEmail(String phone) {
    String clean = phone.trim().replaceAll(RegExp(r'[^0-9]'), '');
    return '$clean@asmaaclient.app';
  }

  Future<void> _submit() async {
    String phone = _phoneController.text.trim();
    String pass = _passController.text.trim();
    String name = _nameController.text.trim();

    if (phone.length < 10) {
      _showMsg('يرجى إدخال رقم هاتف صحيح (11 رقم)');
      return;
    }
    if (pass.length < 6) {
      _showMsg('كلمة السر يجب ألا تقل عن 6 أرقام أو حروف');
      return;
    }
    if (!_isLogin && name.isEmpty) {
      _showMsg('يرجى إدخال اسمك بالكامل');
      return;
    }

    setState(() => _loading = true);
    try {
      String email = _phoneToEmail(phone);
      if (_isLogin) {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: pass,
        );
      } else {
        UserCredential cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email,
          password: pass,
        );
        await FirebaseFirestore.instance.collection('users').doc(cred.user!.uid).set({
          'name': name,
          'phone': phone,
          'role': 'client',
          'completedOrders': 0,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const ClientMainLayout()),
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found' || e.code == 'invalid-credential') {
        _showMsg('رقم الهاتف أو كلمة السر غير صحيحة');
      } else if (e.code == 'email-already-in-use') {
        _showMsg('هذا الرقم مسجل بالفعل، اختر تسجيل الدخول');
      } else {
        _showMsg('خطأ: ${e.message}');
      }
    } catch (e) {
      _showMsg('حدث خطأ، تأكد من اتصال الإنترنت');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _forgotPasswordDialog() {
    final resetPhoneCtrl = TextEditingController(text: _phoneController.text);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('استعادة كلمة السر', style: TextStyle(color: Color(0xFFFF6F00))),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'أدخل رقم هاتفك المسجل لإرسال كود تحقق SMS أو تواصل مع الإدارة عبر واتساب لإعادة تعيين كلمة السر:',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: resetPhoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'رقم الهاتف',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              String p = resetPhoneCtrl.text.trim();
              if (p.length < 10) {
                _showMsg('اكتب رقم هاتفك أولاً');
                return;
              }
              Navigator.pop(ctx);
              String international = p.startsWith('0') ? '+2$p' : '+20$p';
              await FirebaseAuth.instance.verifyPhoneNumber(
                phoneNumber: international,
                verificationCompleted: (_) {},
                verificationFailed: (e) {
                  _showMsg('تعذر إرسال SMS حالياً، جرب خيار الواتساب');
                },
                codeSent: (verId, _) {
                  _showMsg('تم إرسال كود التحقق في رسالة SMS إلى $p');
                },
                codeAutoRetrievalTimeout: (_) {},
              );
            },
            child: const Text('إرسال رسالة SMS'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
            icon: const Icon(Icons.chat, color: Colors.white, size: 18),
            label: const Text('واتساب الإدارة', style: TextStyle(color: Colors.white)),
            onPressed: () async {
              String p = resetPhoneCtrl.text.trim();
              Navigator.pop(ctx);
              final msg = Uri.encodeComponent('مرحباً إدارة أسماء المصطفى، نسيت كلمة السر لحسابي رقم: $p');
              final url = Uri.parse('https://wa.me');
              await launchUrl(url, mode: LaunchMode.externalApplication);
            },
          ),
        ],
      ),
    );
  }

  void _showMsg(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.asset(
                    'assets/images/logo.png',
                    height: 130,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.delivery_dining,
                      size: 90,
                      color: Color(0xFFFF6F00),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'أسماء المصطفى لخدمات الدليفري',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFFF6F00),
                  ),
                ),
                const SizedBox(height: 24),
                if (!_isLogin) ...[
                  TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'الاسم بالكامل',
                      prefixIcon: Icon(Icons.person),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف',
                    prefixIcon: Icon(Icons.phone),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _passController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة السر',
                    prefixIcon: Icon(Icons.lock),
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_isLogin)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _forgotPasswordDialog,
                      child: const Text(
                        'هل نسيت كلمة السر؟',
                        style: TextStyle(color: Color(0xFFFF8F00)),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFF6F00),
                    ),
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : Text(
                            _isLogin ? 'تسجيل الدخول' : 'إنشاء حساب جديد',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => setState(() => _isLogin = !_isLogin),
                  child: Text(
                    _isLogin
                        ? 'ليس لديك حساب؟ أنشئ حساباً برقم هاتفك'
                        : 'لديك حساب بالفعل؟ سجل الدخول',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
