import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/client_helpers.dart';
import 'home_order_screen.dart';
import 'store_b2b_screen.dart';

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
    final db = FirebaseFirestore.instance;
    final prefs = await SharedPreferences.getInstance();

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

        final doc = existing.docs.first;
        final clientData = doc.data();
        if (clientData['isActive'] == false) {
          _showMsg('تم إيقاف هذا الحساب من قبل الإدارة', isError: true);
          setState(() => _isLoading = false);
          return;
        }

        final savedPass = (clientData['password'] ?? '').toString();
        if (savedPass.isNotEmpty && savedPass != password) {
          _showMsg('كلمة السر غير صحيحة', isError: true);
          setState(() => _isLoading = false);
          return;
        }

        if (savedPass.isEmpty) {
          await doc.reference.update({'password': password});
        }

        await prefs.setString('client_id', doc.id);
        await prefs.setString('client_phone', cleanPhone);
        await prefs.setString('client_name', (clientData['name'] ?? '').toString());
      } else {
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

        final name = _nameCtrl.text.trim();
        final newDoc = db.collection('clients').doc(cleanPhone);
        final data = {
          'uid': cleanPhone,
          'name': name,
          'phone': cleanPhone,
          'password': password,
          'role': 'client',
          'isActive': true,
          'banotaVerified': false,
          'savedAddresses': [],
        'referralCode':
            'Asmaa_Elmostafa_3112${cleanPhone.substring(cleanPhone.length - 4)}',
        'createdAt': FieldValue.serverTimestamp(),
        };

        await newDoc.set(data);
        await db.collection('users').doc(cleanPhone).set(data, SetOptions(merge: true));

        await prefs.setString('client_id', cleanPhone);
        await prefs.setString('client_phone', cleanPhone);
        await prefs.setString('client_name', name);
      }

      await ClientHelpers.playAlert();
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const HomeOrderScreen()),
        );
      }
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
       body: AsmaaClientAuthWatermark(
        child: SafeArea(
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
                            validator: (v) => (v == null || v.trim().length < 6)
                                ? 'كلمة السر 6 أحرف/أرقام على الأقل'
                                : null,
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
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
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
                            MaterialPageRoute(builder: (_) => const B2BLoginScreen()),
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
      ),
    );
  }
}

class B2BLoginScreen extends StatefulWidget {
  const B2BLoginScreen({super.key});

  @override
  State<B2BLoginScreen> createState() => _B2BLoginScreenState();
}

class _B2BLoginScreenState extends State<B2BLoginScreen> {
  final _storeNameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  String _selectedCategory = 'مطاعم';
  double? _lat;
  double? _lng;
  bool _isRegister = false;
  bool _busy = false;
  bool _locating = false;

  static const Color kPrimary = Color(0xFF880E4F);

  Future<void> _detectStoreLocation() async {
    setState(() => _locating = true);
    try {
      final pos = await ClientHelpers.getCurrentPositionSafe();
      if (pos != null && mounted) {
        final addr = await ClientHelpers.getAddressFromLatLng(pos.latitude, pos.longitude);
        setState(() {
          _lat = pos.latitude;
          _lng = pos.longitude;
          if (_addressCtrl.text.trim().isEmpty) {
            _addressCtrl.text = addr;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم تحديد موقع المتجر على الخريطة بنجاح ✓'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _submitStore() async {
    final ph = _phoneCtrl.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final pw = _passCtrl.text.trim();
    if (ph.length < 11 || pw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى إدخال رقم موبايل صحيح (11 رقم) وكلمة المرور')),
      );
      return;
    }

    setState(() => _busy = true);
    final db = FirebaseFirestore.instance;

    try {
      if (!_isRegister) {
        final q = await db
            .collection('stores')
            .where('phone', isEqualTo: ph)
            .where('password', isEqualTo: pw)
            .limit(1)
            .get();
        if (q.docs.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('بيانات المتجر غير صحيحة')),
            );
          }
        } else {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('b2b_store_id', q.docs.first.id);
          if (mounted) {
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (_) => StoreB2BScreen(storeId: q.docs.first.id)),
              (_) => false,
            );
          }
        }
      } else {
        final storeName = _storeNameCtrl.text.trim();
        final addr = _addressCtrl.text.trim();
        if (storeName.length < 2 || addr.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('يرجى إدخال اسم المتجر والعنوان بالكامل')),
          );
          setState(() => _busy = false);
          return;
        }

        final existing = await db.collection('stores').where('phone', isEqualTo: ph).limit(1).get();
        if (existing.docs.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('هذا الرقم مسجل كمتجر بالفعل، اختر تسجيل الدخول')),
          );
          setState(() => _busy = false);
          return;
        }

        final storeRef = db.collection('stores').doc(ph);
        final refCode = 'Asmaa_Elmostafa_3112${ph.substring(ph.length - 4)}';
        await storeRef.set({
          'storeId': ph,
          'name': storeName,
          'storeName': storeName,
          'category': _selectedCategory,
          'categoryName': _selectedCategory,
          'phone': ph,
          'password': pw,
          'address': addr,
          'lat': _lat ?? 30.0444,
          'lng': _lng ?? 31.2357,
          'isB2B': true,
          'isActive': true,
          'isOpen': true,
          'isOpenRepublic': true,
          'commissionType': 'percent',
          'commissionValue': 10,
          'debtAmount': 0.0,
          'assignedDrivers': [],
          'referralCode': refCode,
          'rating': 5.0,
          'createdAt': FieldValue.serverTimestamp(),
        });

        await db.collection('admin_live_alerts').add({
          'type': 'new_b2b_store',
          'title': 'تسجيل متجر B2B جديد: $storeName',
          'body': 'القسم: $_selectedCategory | الهاتف: $ph | العنوان: $addr',
          'userId': ph,
          'createdAt': FieldValue.serverTimestamp(),
        });

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('b2b_store_id', ph);
        if (mounted) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (_) => StoreB2BScreen(storeId: ph)),
            (_) => false,
          );
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  @override
  void dispose() {
    _storeNameCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: kPrimary,
          foregroundColor: Colors.white,
          title: Text(_isRegister ? 'تسجيل متجر أو مطعم جديد (B2B)' : 'دخول المتاجر والصيدليات B2B'),
        ),
        body: AsmaaClientAuthWatermark(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isRegister) ...[
                  TextField(
                    controller: _storeNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم المطعم / المتجر / الصيدلية',
                      prefixIcon: Icon(Icons.store, color: kPrimary),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _selectedCategory,
                    decoration: const InputDecoration(
                      labelText: 'تصنيف المتجر',
                      prefixIcon: Icon(Icons.category, color: kPrimary),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'مطاعم', child: Text('مطاعم')),
                      DropdownMenuItem(value: 'سوبرماركت', child: Text('سوبرماركت')),
                      DropdownMenuItem(value: 'حلويات', child: Text('حلويات (يظهر في قسم حلويات)')),
                      DropdownMenuItem(value: 'صيدليات', child: Text('صيدليات')),
                      DropdownMenuItem(value: 'حلويات', child: Text('حلويات وكافيهات')),
                      DropdownMenuItem(value: 'أدوات منزلية', child: Text('أدوات منزلية ومتاجر')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedCategory = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _addressCtrl,
                    decoration: const InputDecoration(
                      labelText: 'عنوان المتجر بالتفصيل',
                      prefixIcon: Icon(Icons.location_on, color: kPrimary),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kPrimary,
                      side: const BorderSide(color: kPrimary),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                    icon: _locating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(_lat != null ? Icons.check_circle : Icons.my_location, color: _lat != null ? Colors.green : kPrimary),
                    label: Text(
                      _lat != null ? 'تم التقاط موقع المتجر (GPS) ✓' : 'تحديد موقع المتجر الحالي على الخريطة',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: _locating ? null : _detectStoreLocation,
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم هاتف المتجر (11 رقم)',
                    prefixIcon: Icon(Icons.phone, color: kPrimary),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور',
                    prefixIcon: Icon(Icons.lock, color: kPrimary),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kPrimary,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _busy ? null : _submitStore,
                    child: _busy
                        ? const CircularProgressIndicator(color: Colors.white)
                        : Text(
                            _isRegister ? 'تسجيل المتجر والدخول فوراً' : 'دخول بوابة المتجر',
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => setState(() => _isRegister = !_isRegister),
                  child: Text(
                    _isRegister ? 'لديك حساب متجر بالفعل؟ سجل الدخول' : 'متجر أو مطعم جديد؟ سجّل متجرك الآن',
                    style: const TextStyle(color: kPrimary, fontWeight: FontWeight.bold),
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

class AsmaaClientAuthWatermark extends StatefulWidget {
  final Widget child;
  const AsmaaClientAuthWatermark({super.key, required this.child});

  @override
  State<AsmaaClientAuthWatermark> createState() =>
      _AsmaaClientAuthWatermarkState();
}

class _AsmaaClientAuthWatermarkState extends State<AsmaaClientAuthWatermark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scaleAnim;
  late final Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();

    _scaleAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 1.16)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 12,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.16, end: 1.02)
            .chain(CurveTween(curve: Curves.easeIn)),
        weight: 10,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.02, end: 1.12)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 12,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.12, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 16,
      ),
      TweenSequenceItem(
        tween: ConstantTween<double>(1.0),
        weight: 50,
      ),
    ]).animate(_ctrl);

    _slideAnim = Tween<Offset>(
      begin: const Offset(-0.015, -0.01),
      end: const Offset(0.015, 0.01),
    ).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRect(
              child: SlideTransition(
                position: _slideAnim,
                child: ScaleTransition(
                  scale: _scaleAnim,
                  child: OverflowBox(
                    maxWidth: 900,
                    maxHeight: 1400,
                    child: Transform.rotate(
                      angle: -0.45,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(
                          7,
                          (_) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 28),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: List.generate(
                                3,
                                (_) => Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'أسماء💞مصطفى',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                        color: const Color(0xFF881337)
                                            .withOpacity(0.35),
                                      ),
                                    ),
                                    Text(
                                      'ASMAA💞MOSTAFA',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 2,
                                        color: const Color(0xFF881337)
                                            .withOpacity(0.35),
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
                  ),
                ),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}
