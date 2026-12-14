import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../main.dart';
import '../utils/client_helpers.dart';
import 'map_picker_screen.dart';

class ClientMainShell extends StatefulWidget {
  final String clientId;
  const ClientMainShell({super.key, required this.clientId});

  @override
  State<ClientMainShell> createState() => _ClientMainShellState();
}

class _ClientMainShellState extends State<ClientMainShell> {
  int _tab = 0;
  final List<Map<String, dynamic>> _cartItems = [];

  void _addToCart(Map<String, dynamic> item) {
    setState(() {
      _cartItems.add(item);
      _tab = 1;
    });
  }

  void _removeFromCart(int idx) {
    setState(() => _cartItems.removeAt(idx));
  }

  void _clearCart() {
    setState(() => _cartItems.clear());
  }

  Future<void> _logout() async {
    await ClientHelpers.playClick();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('client_id');
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const ClientAuthScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('clients').doc(widget.clientId).snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        if (!snap.data!.exists) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _logout());
          return const Scaffold(body: Center(child: Text('جاري الخروج...')));
        }
        final clientData = snap.data!.data() as Map<String, dynamic>;
        if (clientData['isBanned'] == true) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.block, size: 72, color: Colors.red),
                  const SizedBox(height: 12),
                  const Text('تم حظر حسابك من الإدارة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.red)),
                  const SizedBox(height: 16),
                  ElevatedButton(onPressed: _logout, child: const Text('تسجيل الخروج')),
                ],
              ),
            ),
          );
        }

        final pages = [
          _ClientHomeTab(
            clientId: widget.clientId,
            clientData: clientData,
            onAddToCart: _addToCart,
            onGoOrders: () => setState(() => _tab = 2),
          ),
          _ClientCartTab(
            clientId: widget.clientId,
            clientData: clientData,
            items: _cartItems,
            onRemove: _removeFromCart,
            onClear: _clearCart,
            onOrderSent: () => setState(() => _tab = 2),
          ),
          _ClientOrdersTab(clientId: widget.clientId, clientData: clientData),
          _ClientMoreTab(clientId: widget.clientId, clientData: clientData, onLogout: _logout),
        ];

        return Scaffold(
          body: SafeArea(child: pages[_tab]),
          bottomNavigationBar: SafeArea(
            child: BottomNavigationBar(
              currentIndex: _tab,
              type: BottomNavigationBarType.fixed,
              selectedItemColor: kClientPrimary,
              unselectedItemColor: Colors.grey.shade600,
              onTap: (i) {
                ClientHelpers.playClick();
                setState(() => _tab = i);
              },
              items: [
                const BottomNavigationBarItem(icon: Icon(Icons.home), label: 'الرئيسية'),
                BottomNavigationBarItem(
                  icon: Badge(
                    isLabelVisible: _cartItems.isNotEmpty,
                    label: Text('${_cartItems.length}'),
                    child: const Icon(Icons.shopping_cart),
                  ),
                  label: 'السلة',
                ),
                const BottomNavigationBarItem(icon: Icon(Icons.receipt_long), label: 'طلباتي'),
                const BottomNavigationBarItem(icon: Icon(Icons.menu), label: 'المزيد'),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ClientHomeTab extends StatefulWidget {
  final String clientId;
  final Map<String, dynamic> clientData;
  final void Function(Map<String, dynamic> item) onAddToCart;
  final VoidCallback onGoOrders;

  const _ClientHomeTab({
    required this.clientId,
    required this.clientData,
    required this.onAddToCart,
    required this.onGoOrders,
  });

  @override
  State<_ClientHomeTab> createState() => _ClientHomeTabState();
}

class _ClientHomeTabState extends State<_ClientHomeTab> {
  String _selectedCat = 'مطاعم';
  String _serviceType = 'normal';
  String _vehicleChoice = 'دراجة بخارية';
  String _selectedAddress = '';

  final _pickupCtrl = TextEditingController();
  final _stopCtrl = TextEditingController();
  final _dropCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();
  final _cashLimitCtrl = TextEditingController();
  final _promoCtrl = TextEditingController();
  final _scheduleCtrl = TextEditingController();

  double _pickupLat = 0;
  double _pickupLng = 0;
  double _dropLat = 0;
  double _dropLng = 0;
  double _mapDistanceKm = 3.0;
  double _mapDurationMin = 10.0;
  bool _mapPicked = false;

  bool _showStopField = false;
  double _promoDiscount = 0;
  String _appliedPromo = '';
  double _driverTip = 0;
  String _photoB64 = '';
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _selectedAddress = (widget.clientData['address'] ?? '').toString();
    _dropCtrl.text = _selectedAddress;
  }

  Future<void> _openInteractiveMap() async {
    await ClientHelpers.playClick();
    final bool isRide = _serviceType == 'ride' || _serviceType == 'banota';
    final res = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          isRideCategory: isRide,
          isRideService: isRide,
          initialPickup: _pickupLat != 0 ? LatLng(_pickupLat, _pickupLng) : null,
          initialDropoff: _dropLat != 0 ? LatLng(_dropLat, _dropLng) : null,
          initialVehicleType: _vehicleChoice == 'سيارة ملاكي' ? 'car' : 'bike',
        ),
      ),
    );
    if (res != null && mounted) {
      setState(() {
        _pickupLat = (res['pickupLat'] as num?)?.toDouble() ?? 0;
        _pickupLng = (res['pickupLng'] as num?)?.toDouble() ?? 0;
        _dropLat = (res['dropoffLat'] as num?)?.toDouble() ?? 0;
        _dropLng = (res['dropoffLng'] as num?)?.toDouble() ?? 0;
        final pAddr = (res['pickupAddress'] ?? '').toString();
        final dAddr = (res['dropoffAddress'] ?? '').toString();
        if (pAddr.isNotEmpty) _pickupCtrl.text = pAddr;
        if (dAddr.isNotEmpty) _dropCtrl.text = dAddr;
        _mapDistanceKm = (res['distanceKm'] as num?)?.toDouble() ?? 3.0;
        _mapDurationMin = (res['durationMinutes'] as num?)?.toDouble() ?? 10.0;
        _mapPicked = true;
      });
    }
  }

  Future<void> _pickPhoto(ImageSource src) async {
    await ClientHelpers.playClick();
    final xfile = await ImagePicker().pickImage(source: src, imageQuality: 45, maxWidth: 800);
    if (xfile == null) return;
    final bytes = await xfile.readAsBytes();
    setState(() => _photoB64 = base64Encode(bytes));
  }

  void _addNewAddressDialog() {
    ClientHelpers.playClick();
    final addrCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة عنوان توصيل جديد'),
        content: TextField(controller: addrCtrl, decoration: const InputDecoration(labelText: 'اكتب العنوان بالتفصيل', border: OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kClientPrimary, foregroundColor: Colors.white),
            onPressed: () async {
              final na = addrCtrl.text.trim();
              if (na.isEmpty) return;
              final list = List<String>.from(widget.clientData['savedAddresses'] ?? []);
              if (!list.contains(na)) list.add(na);
              await FirebaseFirestore.instance.collection('clients').doc(widget.clientId).update({
                'address': na,
                'savedAddresses': list,
              });
              setState(() {
                _selectedAddress = na;
                _dropCtrl.text = na;
              });
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('حفظ العنوان'),
          ),
        ],
      ),
    );
  }

  Future<void> _applyPromoCode() async {
    await ClientHelpers.playClick();
    final code = _promoCtrl.text.trim().toUpperCase();
    if (code.isEmpty) return;
    final doc = await FirebaseFirestore.instance.collection('promo_codes').doc(code).get();
    if (!doc.exists || doc.data()?['isActive'] != true) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('كود الخصم غير صحيح أو منتهي')));
      return;
    }
    final disc = (doc.data()?['discount'] ?? 0).toDouble();
    setState(() {
      _promoDiscount = disc;
      _appliedPromo = code;
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم تطبيق كود $code بخصم $disc ج!')));
  }

  double _calculatePrice(Map<String, dynamic> cfg) {
    double base = 15.0;
    double perKm = 3.5;
    if (_serviceType == 'normal') {
      base = (cfg['normalBase'] ?? 15).toDouble();
      perKm = (cfg['normalPerKm'] ?? 3.5).toDouble();
    } else if (_serviceType == 'banota') {
      base = (cfg['banotaBase'] ?? 18).toDouble();
      perKm = (cfg['banotaPerKm'] ?? 6.0).toDouble();
    } else if (_serviceType == 'ride') {
      if (_vehicleChoice == 'سيارة ملاكي') {
        base = (cfg['carBase'] ?? 12).toDouble();
        perKm = (cfg['carPerKm'] ?? 5.0).toDouble();
      } else {
        base = (cfg['motoBase'] ?? 8).toDouble();
        perKm = (cfg['motoPerKm'] ?? 3.0).toDouble();
      }
    } else if (_serviceType == 'shipping') {
      if (_vehicleChoice == 'ربع نقل') {
        base = (cfg['pickupBase'] ?? 60).toDouble();
        perKm = (cfg['pickupPerKm'] ?? 8.0).toDouble();
      } else {
        base = (cfg['tricycleBase'] ?? 30).toDouble();
        perKm = (cfg['tricyclePerKm'] ?? 5.5).toDouble();
      }
    }
    final bool surgeOn = cfg['surgeActive'] == true;
    final double surgeVal = surgeOn ? (cfg['surgeAmount'] ?? 5).toDouble() : 0.0;
    final double extraKm = _mapDistanceKm > 3 ? (_mapDistanceKm - 3) : 0;
    double total = base + (extraKm * perKm) + surgeVal - _promoDiscount;
    if (total < 10) total = 10;
    return total + _driverTip;
  }

  Widget _catTile(String title, String srvType, IconData icon) {
    final bool sel = _selectedCat == title;
    return InkWell(
      onTap: () {
        ClientHelpers.playClick();
        setState(() {
          _selectedCat = title;
          _serviceType = srvType;
          if (srvType == 'ride') _vehicleChoice = 'دراجة بخارية';
          if (srvType == 'shipping') _vehicleChoice = 'تروسيكل';
        });
      },
      child: Container(
        decoration: BoxDecoration(
          color: sel ? const Color(0xFFFCE4EC) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: sel ? kClientPrimary : Colors.grey.shade300, width: sel ? 2 : 1),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              backgroundColor: const Color(0xFFFCE4EC),
              child: Icon(icon, color: kClientPrimary),
            ),
            const SizedBox(height: 6),
            Text(title, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: sel ? kClientPrimary : Colors.black87)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final savedAddrs = List<String>.from(widget.clientData['savedAddresses'] ?? []);
    if (_selectedAddress.isNotEmpty && !savedAddrs.contains(_selectedAddress)) {
      savedAddrs.add(_selectedAddress);
    }

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('app_config').doc('master').snapshots(),
      builder: (context, cfgSnap) {
        final cfg = (cfgSnap.data?.data() as Map<String, dynamic>?) ?? {};
        final bool ordersPaused = cfg['ordersPaused'] == true;
        final String pauseMsg = (cfg['pauseMessage'] ?? 'الطلبات متوقفة مؤقتاً للضغط الشديد، سنعود خلال دقائق').toString();
        final String welcomeBanner = (cfg['clientWelcome'] ?? 'أهلاً بك في أسماء المصطفى للتوصيل السريع').toString();
        final double maxCash = (cfg['maxCashPurchase'] ?? 500).toDouble();
        final double totalEst = _calculatePrice(cfg);

        return Scaffold(
          appBar: AppBar(
            title: const Text('أسماء المصطفى'),
            centerTitle: true,
            backgroundColor: kClientPrimary,
            foregroundColor: Colors.white,
          ),
          body: RefreshIndicator(
            onRefresh: () async => ClientHelpers.playClick(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
              children: [
                if (ordersPaused)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.red)),
                    child: Text(pauseMsg, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                  ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFCE4EC), borderRadius: BorderRadius.circular(12)),
                  child: Text(welcomeBanner, style: const TextStyle(color: kClientPrimary, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                ),
                const SizedBox(height: 12),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('عنوان التوصيل والوصول:', style: TextStyle(fontWeight: FontWeight.bold, color: kClientPrimary)),
                            TextButton.icon(
                              icon: const Icon(Icons.add_location_alt, size: 18, color: kClientPrimary),
                              label: const Text('إضافة عنوان جديد', style: TextStyle(color: kClientPrimary)),
                              onPressed: _addNewAddressDialog,
                            ),
                          ],
                        ),
                        if (savedAddrs.isNotEmpty)
                          DropdownButtonFormField<String>(
                            value: savedAddrs.contains(_selectedAddress) ? _selectedAddress : savedAddrs.first,
                            isExpanded: true,
                            decoration: const InputDecoration(border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                            items: savedAddrs.map((a) => DropdownMenuItem(value: a, child: Text(a, overflow: TextOverflow.ellipsis))).toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() {
                                _selectedAddress = v;
                                _dropCtrl.text = v;
                              });
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance.collection('categories').where('isActive', isEqualTo: true).snapshots(),
                  builder: (context, catSnap) {
                    final dynamicCats = catSnap.data?.docs ?? [];
                    final List<Widget> tiles = [
                      _catTile('مطاعم', 'normal', Icons.restaurant),
                      _catTile('سوبرماركت', 'normal', Icons.shopping_cart),
                      _catTile('صيدليات', 'normal', Icons.local_pharmacy),
                      _catTile('اشحن أي حاجة', 'shipping', Icons.local_shipping),
                      _catTile('وصلني مشوار', 'ride', Icons.directions_car),
                      _catTile('مشوار بنوتة', 'banota', Icons.woman),
                    ];
                    for (var c in dynamicCats) {
                      final cm = c.data() as Map<String, dynamic>;
                      final cname = (cm['name'] ?? '').toString();
                      if (cname.isNotEmpty) {
                        tiles.add(_catTile(cname, 'normal', Icons.local_offer));
                      }
                    }
                    return GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 1.05,
                      children: tiles,
                    );
                  },
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal.shade700,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.map),
                    label: Text(
                      _mapPicked
                          ? 'تعديل المسار على الخريطة (${_mapDistanceKm.toStringAsFixed(1)} كم)'
                          : 'تحديد الانطلاق والوصول بالدبوس على الخريطة',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: _openInteractiveMap,
                  ),
                ),
                const SizedBox(height: 10),
                if (_serviceType == 'ride')
                  DropdownButtonFormField<String>(
                    value: _vehicleChoice,
                    decoration: const InputDecoration(labelText: 'اختر وسيلة التوصيل', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'دراجة بخارية', child: Text('سكوتر / موتوسيكل (أوفر وأسرع)')),
                      DropdownMenuItem(value: 'سيارة ملاكي', child: Text('سيارة ملاكي مكيفة')),
                    ],
                    onChanged: (v) => setState(() => _vehicleChoice = v ?? 'دراجة بخارية'),
                  ),
                if (_serviceType == 'shipping')
                  DropdownButtonFormField<String>(
                    value: _vehicleChoice,
                    decoration: const InputDecoration(labelText: 'اختر مركبة الشحن', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'تروسيكل', child: Text('تروسيكل (بضائع وأجهزة متوسطة)')),
                      DropdownMenuItem(value: 'ربع نقل', child: Text('سيارة ربع نقل (نقل ثقيل)')),
                    ],
                    onChanged: (v) => setState(() => _vehicleChoice = v ?? 'تروسيكل'),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: _pickupCtrl,
                  decoration: InputDecoration(
                    labelText: _serviceType == 'normal' ? 'اسم المطعم / الصيدلية / المتجر' : 'عنوان الانطلاق / الاستلام',
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (_serviceType != 'normal') ...[
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      icon: Icon(_showStopField ? Icons.remove_circle_outline : Icons.add_circle_outline, color: Colors.deepOrange),
                      label: Text(
                        _showStopField ? 'إلغاء نقطة التوقف الإضافية' : '+ إضافة نقطة توقف في الطريق (اختياري)',
                        style: const TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.bold),
                      ),
                      onPressed: () => setState(() {
                        _showStopField = !_showStopField;
                        if (!_showStopField) _stopCtrl.clear();
                      }),
                    ),
                  ),
                  if (_showStopField)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TextField(
                        controller: _stopCtrl,
                        decoration: const InputDecoration(
                          labelText: 'عنوان نقطة التوقف في الطريق',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _dropCtrl,
                  decoration: const InputDecoration(labelText: 'عنوان الوصول / التسليم النهائي', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _detailsCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: _serviceType == 'normal' ? 'اكتب طلباتك بالتفصيل...' : 'ملاحظات للكابتن (اختياري)',
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (_serviceType == 'normal') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _cashLimitCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'سقف المشتريات الكاش (الحد الأقصى ${maxCash.toStringAsFixed(0)} ج)',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.camera_alt, color: kClientPrimary),
                        label: const Text('تصوير بالكاميرا'),
                        onPressed: () => _pickPhoto(ImageSource.camera),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.photo_library, color: kClientPrimary),
                        label: const Text('من المعرض'),
                        onPressed: () => _pickPhoto(ImageSource.gallery),
                      ),
                    ),
                  ],
                ),
                if (_photoB64.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('تم إرفاق الصورة بنجاح', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _promoCtrl,
                        decoration: const InputDecoration(labelText: 'كود خصم (اختياري)', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: kClientPrimary, foregroundColor: Colors.white),
                      onPressed: _applyPromoCode,
                      child: const Text('تطبيق'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _scheduleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'جدولة لموعد محدد (اختياري - مثال: غداً 8 صباحاً)',
                    prefixIcon: Icon(Icons.schedule, color: kClientPrimary),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text('إكرامية للكابتن: ', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(width: 6),
                    ...[0.0, 5.0, 10.0, 20.0].map((t) => Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: ChoiceChip(
                            label: Text(t == 0 ? 'بدون' : '+${t.toInt()} ج'),
                            selected: _driverTip == t,
                            onSelected: (_) => setState(() => _driverTip = t),
                          ),
                        )),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: const BorderSide(color: kClientPrimary, width: 1.5),
                        ),
                        icon: const Icon(Icons.add_shopping_cart, color: kClientPrimary),
                        label: const Text('أضف للسلة', style: TextStyle(color: kClientPrimary, fontWeight: FontWeight.bold)),
                        onPressed: () {
                          if (_dropCtrl.text.trim().isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى إدخال عنوان الوصول')));
                            return;
                          }
                          ClientHelpers.playClick();
                          final pin = (_serviceType == 'normal' || _serviceType == 'shipping') ? ClientHelpers.generatePin4() : '';
                          final double commPct = (cfg['adminCommissionPct'] ?? 15).toDouble();
                          final double basePriceNoTip = totalEst - _driverTip;
                          widget.onAddToCart({
                            'title': '$_selectedCat (${_pickupCtrl.text.trim().isEmpty ? 'توصيل' : _pickupCtrl.text.trim()})',
                            'serviceType': _serviceType,
                            'vehicleChoice': _vehicleChoice,
                            'storeName': _serviceType == 'normal' ? _pickupCtrl.text.trim() : '',
                            'pickupAddress': _pickupCtrl.text.trim().isEmpty ? 'موقع العميل' : _pickupCtrl.text.trim(),
                            'pickupLat': _pickupLat,
                            'pickupLng': _pickupLng,
                            'stopAddress': _stopCtrl.text.trim(),
                            'dropAddress': _dropCtrl.text.trim(),
                            'dropLat': _dropLat,
                            'dropLng': _dropLng,
                            'details': _detailsCtrl.text.trim(),
                            'scheduledTime': _scheduleCtrl.text.trim(),
                            'clientImage': _photoB64,
                            'zone': widget.clientData['zone'] ?? _dropCtrl.text.trim(),
                            'price': totalEst,
                            'driverTip': _driverTip,
                            'promoCode': _appliedPromo,
                            'promoDiscount': _promoDiscount,
                            'adminCommission': basePriceNoTip * (commPct / 100.0),
                            'deliveryPin': pin,
                            'isB2B': false,
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          backgroundColor: ordersPaused ? Colors.grey : kClientPrimary,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.check_circle),
                        label: Text(
                          _sending ? 'جاري الإرسال...' : 'إرسال الآن (${totalEst.toStringAsFixed(0)} ج)',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        onPressed: (ordersPaused || _sending)
                            ? null
                            : () async {
                                if (_dropCtrl.text.trim().isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى إدخال عنوان الوصول')));
                                  return;
                                }
                                final double cashVal = double.tryParse(_cashLimitCtrl.text.trim()) ?? 0;
                                if (_serviceType == 'normal' && cashVal > maxCash) {
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('الحد الأقصى للمشتريات الكاش هو ${maxCash.toStringAsFixed(0)} ج')));
                                  return;
                                }
                                setState(() => _sending = true);
                                await ClientHelpers.playClick();
                                final pin = (_serviceType == 'normal' || _serviceType == 'shipping') ? ClientHelpers.generatePin4() : '';
                                final double commPct = (cfg['adminCommissionPct'] ?? 15).toDouble();
                                final double basePriceNoTip = totalEst - _driverTip;
                                await FirebaseFirestore.instance.collection('orders').add({
                                  'title': '$_selectedCat (${_pickupCtrl.text.trim().isEmpty ? 'توصيل' : _pickupCtrl.text.trim()})',
                                  'serviceType': _serviceType,
                                  'vehicleChoice': _vehicleChoice,
                                  'storeName': _serviceType == 'normal' ? _pickupCtrl.text.trim() : '',
                                  'pickupAddress': _pickupCtrl.text.trim().isEmpty ? 'موقع العميل' : _pickupCtrl.text.trim(),
                                  'pickupLat': _pickupLat,
                                  'pickupLng': _pickupLng,
                                  'stopAddress': _stopCtrl.text.trim(),
                                  'dropAddress': _dropCtrl.text.trim(),
                                  'dropLat': _dropLat,
                                  'dropLng': _dropLng,
                                  'details': _detailsCtrl.text.trim(),
                                  'scheduledTime': _scheduleCtrl.text.trim(),
                                  'clientImage': _photoB64,
                                  'clientId': widget.clientId,
                                  'clientName': widget.clientData['name'] ?? '',
                                  'clientPhone': widget.clientData['phone'] ?? '',
                                  'zone': widget.clientData['zone'] ?? _dropCtrl.text.trim(),
                                  'price': totalEst,
                                  'driverTip': _driverTip,
                                  'promoCode': _appliedPromo,
                                  'promoDiscount': _promoDiscount,
                                  'adminCommission': basePriceNoTip * (commPct / 100.0),
                                  'deliveryPin': pin,
                                  'isB2B': false,
                                  'status': 'pending',
                                  'createdAt': FieldValue.serverTimestamp(),
                                });
                                await FirebaseFirestore.instance.collection('clients').doc(widget.clientId).update({
                                  'loyaltyPoints': FieldValue.increment(10),
                                });
                                _detailsCtrl.clear();
                                _stopCtrl.clear();
                                _scheduleCtrl.clear();
                                setState(() {
                                  _photoB64 = '';
                                  _promoDiscount = 0;
                                  _appliedPromo = '';
                                  _driverTip = 0;
                                  _sending = false;
                                });
                                widget.onGoOrders();
                              },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ClientCartTab extends StatefulWidget {
  final String clientId;
  final Map<String, dynamic> clientData;
  final List<Map<String, dynamic>> items;
  final void Function(int idx) onRemove;
  final VoidCallback onClear;
  final VoidCallback onOrderSent;

  const _ClientCartTab({
    required this.clientId,
    required this.clientData,
    required this.items,
    required this.onRemove,
    required this.onClear,
    required this.onOrderSent,
  });

  @override
  State<_ClientCartTab> createState() => _ClientCartTabState();
}

class _ClientCartTabState extends State<_ClientCartTab> {
  bool _submitting = false;

  @override
  Widget build(BuildContext context) {
    final double total = widget.items.fold(0.0, (sum, item) => sum + ((item['price'] ?? 0) as num).toDouble());
    return Scaffold(
      appBar: AppBar(
        title: const Text('سلة الطلبات'),
        backgroundColor: kClientPrimary,
        foregroundColor: Colors.white,
        actions: [
          if (widget.items.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep),
              tooltip: 'إفراغ السلة',
              onPressed: () {
                ClientHelpers.playClick();
                widget.onClear();
              },
            ),
        ],
      ),
      body: widget.items.isEmpty
          ? const Center(child: Text('السلة فارغة حالياً — أضف طلباتك من الصفحة الرئيسية', style: TextStyle(fontSize: 15, color: Colors.grey)))
          : ListView(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
              children: [
                ...List.generate(widget.items.length, (i) {
                  final item = widget.items[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      title: Text(item['title'] ?? 'طلب', style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('إلى: ${item['dropAddress'] ?? ''}\n${item['details'] ?? ''}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${(item['price'] ?? 0).toStringAsFixed(0)} ج', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
                          IconButton(icon: const Icon(Icons.close, color: Colors.red), onPressed: () => widget.onRemove(i)),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 12),
                SizedBox(
                  height: 52,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: kClientPrimary, foregroundColor: Colors.white),
                    icon: const Icon(Icons.send),
                    label: Text(
                      _submitting ? 'جاري إرسال السلة...' : 'تأكيد وإرسال جميع الطلبات (${total.toStringAsFixed(0)} ج كاش)',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    onPressed: _submitting
                        ? null
                        : () async {
                            setState(() => _submitting = true);
                            await ClientHelpers.playClick();
                            final db = FirebaseFirestore.instance;
                            for (var item in widget.items) {
                              await db.collection('orders').add({
                                ...item,
                                'clientId': widget.clientId,
                                'clientName': widget.clientData['name'] ?? '',
                                'clientPhone': widget.clientData['phone'] ?? '',
                                'status': 'pending',
                                'createdAt': FieldValue.serverTimestamp(),
                              });
                            }
                            await db.collection('clients').doc(widget.clientId).update({
                              'loyaltyPoints': FieldValue.increment(10 * widget.items.length),
                            });
                            widget.onClear();
                            setState(() => _submitting = false);
                            widget.onOrderSent();
                          },
                  ),
                ),
              ],
            ),
    );
  }
}

class _ClientOrdersTab extends StatelessWidget {
  final String clientId;
  final Map<String, dynamic> clientData;
  const _ClientOrdersTab({required this.clientId, required this.clientData});

  String _statusArabic(String st) {
    switch (st) {
      case 'pending':
        return 'جاري البحث عن كابتن...';
      case 'accepted':
        return 'تم إسناد الطلب للكابتن';
      case 'arrived_store':
        return 'الكابتن وصل لموقع الاستلام';
      case 'picked_up':
      case 'in_progress':
        return 'الكابتن في الطريق إليك الآن';
      case 'completed':
        return 'تم التسليم بنجاح';
      case 'cancelled':
        return 'ملغي';
      default:
        return st;
    }
  }

  Future<void> _sendSosAlert(BuildContext context, Map<String, dynamic> order) async {
    await ClientHelpers.playAlert();
    await FirebaseFirestore.instance.collection('sos_alerts').add({
      'senderRole': 'client',
      'senderId': clientId,
      'senderName': clientData['name'] ?? '',
      'senderPhone': clientData['phone'] ?? '',
      'details': 'استغاثة من العميل في رحلة (${order['title'] ?? ''}) مع الكابتن ${order['driverName'] ?? ''} (${order['driverPhone'] ?? ''})',
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم إرسال نداء استغاثة عاجل للإدارة فوراً!'), backgroundColor: Colors.red),
    );
  }

  void _openDualRatingDialog(BuildContext context, String orderId, Map<String, dynamic> order) {
    ClientHelpers.playClick();
    int captainStars = 5;
    int storeStars = 5;
    final String sName = (order['storeName'] ?? '').toString().trim();
    final bool hasStore = sName.isNotEmpty || (order['serviceType'] ?? '') == 'normal';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('تقييم الخدمة والكابتن'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('1. تقييم الكابتن (${order['driverName'] ?? ''}):', style: const TextStyle(fontWeight: FontWeight.bold)),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (i) {
                  return IconButton(
                    icon: Icon(i < captainStars ? Icons.star : Icons.star_border, color: Colors.amber, size: 30),
                    onPressed: () => setSt(() => captainStars = i + 1),
                  );
                }),
              ),
              if (hasStore) ...[
                const Divider(),
                Text('2. تقييم ${sName.isEmpty ? 'المطعم / المتجر' : sName}:', style: const TextStyle(fontWeight: FontWeight.bold)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(5, (i) {
                    return IconButton(
                      icon: Icon(i < storeStars ? Icons.star : Icons.star_border, color: Colors.amber, size: 30),
                      onPressed: () => setSt(() => storeStars = i + 1),
                    );
                  }),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: kClientPrimary, foregroundColor: Colors.white),
              onPressed: () async {
                final db = FirebaseFirestore.instance;
                await db.collection('ratings').add({
                  'orderId': orderId,
                  'ratedBy': 'client',
                  'driverId': order['driverId'] ?? '',
                  'clientId': clientId,
                  'stars': captainStars,
                  'createdAt': FieldValue.serverTimestamp(),
                });
                if (hasStore) {
                  await db.collection('ratings').add({
                    'orderId': orderId,
                    'ratedBy': 'client_store',
                    'storeName': sName.isEmpty ? 'متجر عام' : sName,
                    'clientId': clientId,
                    'stars': storeStars,
                    'createdAt': FieldValue.serverTimestamp(),
                  });
                }
                await db.collection('orders').doc(orderId).update({'clientRated': true});
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('شكراً لتقييمك!')));
                }
              },
              child: const Text('إرسال التقييم'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('طلباتي ومتابعة الكابتن'), backgroundColor: kClientPrimary, foregroundColor: Colors.white),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('orders').where('clientId', isEqualTo: clientId).snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snap.data!.docs.toList()
            ..sort((a, b) {
              final ta = (a.data() as Map)['createdAt'] as Timestamp?;
              final tb = (b.data() as Map)['createdAt'] as Timestamp?;
              return (tb?.millisecondsSinceEpoch ?? 0).compareTo(ta?.millisecondsSinceEpoch ?? 0);
            });

          return RefreshIndicator(
            onRefresh: () async => ClientHelpers.playClick(),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
              itemCount: docs.length,
              itemBuilder: (context, i) {
                final d = docs[i];
                final m = d.data() as Map<String, dynamic>;
                final st = (m['status'] ?? 'pending').toString();
                final pin = (m['deliveryPin'] ?? '').toString();
                final sType = (m['serviceType'] ?? 'normal').toString();
                final dPhone = (m['driverPhone'] ?? '').toString();
                final bool isActive = st == 'accepted' || st == 'arrived_store' || st == 'picked_up' || st == 'in_progress';

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: Text(m['title'] ?? 'طلب', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: kClientPrimary))),
                            Text('${m['price'] ?? 0} ج', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.green)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text('الحالة: ${_statusArabic(st)}', style: TextStyle(fontWeight: FontWeight.bold, color: st == 'completed' ? Colors.green : Colors.orange.shade800)),
                        Text('إلى: ${m['dropAddress'] ?? ''}'),
                        if ((m['driverName'] ?? '').toString().isNotEmpty)
                          Text('الكابتن: ${m['driverName']} ($dPhone)', style: const TextStyle(fontWeight: FontWeight.bold)),
                        if (pin.isNotEmpty && st != 'completed' && st != 'cancelled')
                          Container(
                            margin: const EdgeInsets.only(top: 8),
                            padding: const EdgeInsets.all(10),
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: kClientPrimary, foregroundColor: Colors.white),
                    icon: const Icon(Icons.send),
                    label: Text(
                      _submitting ? 'جاري إرسال السلة...' : 'تأكيد وإرسال جميع الطلبات (${total.toStringAsFixed(0)} ج كاش)',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    onPressed: _submitting
                        ? null
                        : () async {
                            setState(() => _submitting = true);
                            await ClientHelpers.playClick();
                            final db = FirebaseFirestore.instance;
                            for (var item in widget.items) {
                              await db.collection('orders').add({
                                ...item,
                                'clientId': widget.clientId,
                                'clientName': widget.clientData['name'] ?? '',
                                'clientPhone': widget.clientData['phone'] ?? '',
                                'status': 'pending',
                                'createdAt': FieldValue.serverTimestamp(),
                              });
                            }
                            await db.collection('clients').doc(widget.clientId).update({
                              'loyaltyPoints': FieldValue.increment(10 * widget.items.length),
                            });
                            widget.onClear();
                            setState(() => _submitting = false);
                            widget.onOrderSent();
                          },
                  ),
                ),
              ],
            ),
    );
  }
}

class _ClientOrdersTab extends StatelessWidget {
  final String clientId;
  final Map<String, dynamic> clientData;
  const _ClientOrdersTab({required this.clientId, required this.clientData});

  String _statusArabic(String st) {
    switch (st) {
      case 'pending':
        return 'جاري البحث عن كابتن...';
      case 'accepted':
        return 'تم إسناد الطلب للكابتن';
      case 'arrived_store':
        return 'الكابتن وصل لموقع الاستلام';
      case 'picked_up':
      case 'in_progress':
        return 'الكابتن في الطريق إليك الآن';
      case 'completed':
        return 'تم التسليم بنجاح';
      case 'cancelled':
        return 'ملغي';
      default:
        return st;
    }
  }

  Future<void> _sendSosAlert(BuildContext context, Map<String, dynamic> order) async {
    await ClientHelpers.playAlert();
    await FirebaseFirestore.instance.collection('sos_alerts').add({
      'senderRole': 'client',
      'senderId': clientId,
      'senderName': clientData['name'] ?? '',
      'senderPhone': clientData['phone'] ?? '',
      'details': 'استغاثة من العميل في رحلة (${order['title'] ?? ''}) مع الكابتن ${order['driverName'] ?? ''} (${order['driverPhone'] ?? ''})',
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم إرسال نداء استغاثة عاجل للإدارة فوراً!'), backgroundColor: Colors.red),
    );
  }

  void _openDualRatingDialog(BuildContext context, String orderId, Map<String, dynamic> order) {
    ClientHelpers.playClick();
    int captainStars = 5;
    int storeStars = 5;
    final String sName = (order['storeName'] ?? '').toString().trim();
    final bool hasStore = sName.isNotEmpty || (order['serviceType'] ?? '') == 'normal';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('تقييم الخدمة والكابتن'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('1. تقييم الكابتن (${order['driverName'] ?? ''}):', style: const TextStyle(fontWeight: FontWeight.bold)),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (i) {
                  return IconButton(
                    icon: Icon(i < captainStars ? Icons.star : Icons.star_border, color: Colors.amber, size: 30),
                    onPressed: () => setSt(() => captainStars = i + 1),
                  );
                }),
              ),
              if (hasStore) ...[
                const Divider(),
                Text('2. تقييم ${sName.isEmpty ? 'المطعم / المتجر' : sName}:', style: const TextStyle(fontWeight: FontWeight.bold)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(5, (i) {
                    return IconButton(
                      icon: Icon(i < storeStars ? Icons.star : Icons.star_border, color: Colors.amber, size: 30),
                      onPressed: () => setSt(() => storeStars = i + 1),
                    );
                  }),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: kClientPrimary, foregroundColor: Colors.white),
              onPressed: () async {
                final db = FirebaseFirestore.instance;
                await db.collection('ratings').add({
                  'orderId': orderId,
                  'ratedBy': 'client',
                  'driverId': order['driverId'] ?? '',
                  'clientId': clientId,
                  'stars': captainStars,
                  'createdAt': FieldValue.serverTimestamp(),
                });
                if (hasStore) {
                  await db.collection('ratings').add({
                    'orderId': orderId,
                    'ratedBy': 'client_store',
                    'storeName': sName.isEmpty ? 'متجر عام' : sName,
                    'clientId': clientId,
                    'stars': storeStars,
                    'createdAt': FieldValue.serverTimestamp(),
                  });
                }
                await db.collection('orders').doc(orderId).update({'clientRated': true});
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('شكراً لتقييمك!')));
                }
              },
              child: const Text('إرسال التقييم'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('طلباتي ومتابعة الكابتن'), backgroundColor: kClientPrimary, foregroundColor: Colors.white),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('orders').where('clientId', isEqualTo: clientId).snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snap.data!.docs.toList()
            ..sort((a, b) {
              final ta = (a.data() as Map)['createdAt'] as Timestamp?;
              final tb = (b.data() as Map)['createdAt'] as Timestamp?;
              return (tb?.millisecondsSinceEpoch ?? 0).compareTo(ta?.millisecondsSinceEpoch ?? 0);
            });

          return RefreshIndicator(
            onRefresh: () async => ClientHelpers.playClick(),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
              itemCount: docs.length,
              itemBuilder: (context, i) {
                final d = docs[i];
                final m = d.data() as Map<String, dynamic>;
                final st = (m['status'] ?? 'pending').toString();
                final pin = (m['deliveryPin'] ?? '').toString();
                final sType = (m['serviceType'] ?? 'normal').toString();
                final dPhone = (m['driverPhone'] ?? '').toString();
                final bool isActive = st == 'accepted' || st == 'arrived_store' || st == 'picked_up' || st == 'in_progress';

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: Text(m['title'] ?? 'طلب', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: kClientPrimary))),
                            Text('${m['price'] ?? 0} ج', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.green)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text('الحالة: ${_statusArabic(st)}', style: TextStyle(fontWeight: FontWeight.bold, color: st == 'completed' ? Colors.green : Colors.orange.shade800)),
                        Text('إلى: ${m['dropAddress'] ?? ''}'),
                        if ((m['driverName'] ?? '').toString().isNotEmpty)
                          Text('الكابتن: ${m['driverName']} ($dPhone)', style: const TextStyle(fontWeight: FontWeight.bold)),
                        if (pin.isNotEmpty && st != 'completed' && st != 'cancelled')
                          Container(
                            margin: const EdgeInsets.only(top: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: const Color(0xFFFCE4EC), borderRadius: BorderRadius.circular(10), border: Border.all(color: kClientPrimary)),
                            child: Text('كود تأكيد التسليم للكابتن: $pin', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: kClientPrimary)),
                          ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (isActive)
                              OutlinedButton.icon(
                                icon: const Icon(Icons.forum, color: kClientPrimary, size: 18),
                                label: const Text('محادثة الكابتن'),
                                onPressed: () {
                                  ClientHelpers.playClick();
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => _ClientOrderChatScreen(orderId: d.id, senderName: (clientData['name'] ?? 'العميل').toString()),
                                    ),
                                  );
                                },
                              ),
                            if (isActive && dPhone.isNotEmpty)
                              OutlinedButton.icon(
                                icon: const Icon(Icons.chat, color: Colors.green, size: 18),
                                label: const Text('واتساب الكابتن'),
                                onPressed: () => ClientHelpers.openWhatsApp(dPhone, message: 'أهلاً كابتن، بخصوص طلبي في أسماء المصطفى'),
                              ),
                            if (isActive && (sType == 'ride' || sType == 'banota'))
                              OutlinedButton.icon(
                                icon: const Icon(Icons.sos, color: Colors.red, size: 18),
                                label: const Text('استغاثة SOS', style: TextStyle(color: Colors.red)),
                                onPressed: () => _sendSosAlert(context, m),
                              ),
                            if (st == 'pending')
                              TextButton(
                                onPressed: () => d.reference.update({'status': 'cancelled', 'cancelledBy': 'العميل'}),
                                child: const Text('إلغاء الطلب', style: TextStyle(color: Colors.red)),
                              ),
                            if (st == 'completed' && m['clientRated'] != true)
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(backgroundColor: Colors.amber.shade700, foregroundColor: Colors.white),
                                icon: const Icon(Icons.star, size: 18),
                                label: const Text('تقييم الكابتن والمطعم'),
                                onPressed: () => _openDualRatingDialog(context, d.id, m),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _ClientMoreTab extends StatelessWidget {
  final String clientId;
  final Map<String, dynamic> clientData;
  final VoidCallback onLogout;
  const _ClientMoreTab({required this.clientId, required this.clientData, required this.onLogout});

  @override
  Widget build(BuildContext context) {
    final name = (clientData['name'] ?? '').toString();
    final phone = (clientData['phone'] ?? '').toString();
    final int points = (clientData['loyaltyPoints'] ?? 0) as int;

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('app_config').doc('master').snapshots(),
      builder: (context, cfgSnap) {
        final cfg = (cfgSnap.data?.data() as Map<String, dynamic>?) ?? {};
        final supportPhone = (cfg['supportPhone'] ?? '01108575627').toString();
        final aboutText = (cfg['aboutText'] ?? 'منظومة أسماء المصطفى للتوصيل السريع والمشاوير والشحن').toString();
        final clientUrl = (cfg['clientAppUrl'] ?? 'https://google.com').toString();

        return Scaffold(
          appBar: AppBar(title: const Text('حسابي والمزيد'), backgroundColor: kClientPrimary, foregroundColor: Colors.white),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
            children: [
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('أهلاً بك، $name', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: kClientPrimary)),
                      Text('رقم الموبايل: $phone'),
                      const Divider(),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('نقط الولاء: $points نقطة', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo)),
                          if (points >= 100)
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
                              onPressed: () async {
                                await ClientHelpers.playClick();
                                await FirebaseFirestore.instance.collection('clients').doc(clientId).update({
                                  'loyaltyPoints': FieldValue.increment(-100),
                                });
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('تم استبدال 100 نقطة! تواصل مع الدعم للحصول على كود خصم 15 ج فوري')),
                                );
                              },
                              child: const Text('استبدال 100 نقطة'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.support_agent, color: kClientPrimary),
                      title: const Text('محادثة الإدارة والدعم الفني المباشرة'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        ClientHelpers.playClick();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => _ClientSupportChatScreen(clientId: clientId, clientName: name),
                          ),
                        );
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.chat, color: Colors.green),
                      title: const Text('تواصل معنا على واتساب أعمال'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => ClientHelpers.openWhatsApp(supportPhone, message: 'أهلاً إدارة أسماء المصطفى، أنا العميل $name'),
                    ),
                    ListTile(
                      leading: const Icon(Icons.info_outline, color: Colors.blueGrey),
                      title: const Text('عن تطبيق أسماء المصطفى'),
                      subtitle: Text(aboutText),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      const Text('شارك التطبيق مع أصدقائك (QR)', style: TextStyle(fontWeight: FontWeight.bold, color: kClientPrimary)),
                      const SizedBox(height: 8),
                      SizedBox(width: 150, height: 150, child: QrImageView(data: clientUrl, version: QrVersions.auto)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                icon: const Icon(Icons.logout, color: Colors.red),
                label: const Text('تسجيل الخروج', style: TextStyle(color: Colors.red)),
                onPressed: onLogout,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ClientOrderChatScreen extends StatefulWidget {
  final String orderId;
  final String senderName;
  const _ClientOrderChatScreen({required this.orderId, required this.senderName});

  @override
  State<_ClientOrderChatScreen> createState() => _ClientOrderChatScreenState();
}

class _ClientOrderChatScreenState extends State<_ClientOrderChatScreen> {
  final _ctrl = TextEditingController();

  Future<void> _send() async {
    final txt = _ctrl.text.trim();
    if (txt.isEmpty) return;
    _ctrl.clear();
    await ClientHelpers.playClick();
    await FirebaseFirestore.instance.collection('orders/${widget.orderId}/chat').add({
      'text': txt,
      'senderName': widget.senderName,
      'senderRole': 'client',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('محادثة الكابتن المباشرة'), backgroundColor: kClientPrimary, foregroundColor: Colors.white),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance.collection('orders/${widget.orderId}/chat').orderBy('createdAt', descending: true).snapshots(),
                builder: (context, snap) {
                  if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                  final msgs = snap.data!.docs;
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: msgs.length,
                    itemBuilder: (context, i) {
                      final m = msgs[i].data() as Map<String, dynamic>;
                      final isMe = m['senderRole'] == 'client';
                      return Align(
                        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isMe ? kClientPrimary : Colors.grey.shade200,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(m['text'] ?? '', style: TextStyle(color: isMe ? Colors.white : Colors.black87, fontSize: 15)),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(child: TextField(controller: _ctrl, decoration: const InputDecoration(hintText: 'اكتب رسالتك للكابتن...', border: OutlineInputBorder()))),
                  const SizedBox(width: 8),
                  IconButton(icon: const Icon(Icons.send, color: kClientPrimary, size: 30), onPressed: _send),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClientSupportChatScreen extends StatefulWidget {
  final String clientId;
  final String clientName;
  const _ClientSupportChatScreen({required this.clientId, required this.clientName});

  @override
  State<_ClientSupportChatScreen> createState() => _ClientSupportChatScreenState();
}

class _ClientSupportChatScreenState extends State<_ClientSupportChatScreen> {
  final _ctrl = TextEditingController();

  Future<void> _send() async {
    final txt = _ctrl.text.trim();
    if (txt.isEmpty) return;
    _ctrl.clear();
    await ClientHelpers.playClick();
    final db = FirebaseFirestore.instance;
    final docId = 'client_${widget.clientId}';
    await db.collection('support_chats/$docId/messages').add({
      'text': txt,
      'senderRole': 'client',
      'senderName': widget.clientName,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await db.collection('support_chats').doc(docId).set({
      'lastSender': widget.clientName,
      'lastMessage': txt,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Widget build(BuildContext context) {
    final docId = 'client_${widget.clientId}';
    return Scaffold(
      appBar: AppBar(title: const Text('الدعم الفني - الإدارة'), backgroundColor: kClientPrimary, foregroundColor: Colors.white),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('support_chats/$docId/messages')
                    .orderBy('createdAt', descending: true)
                    .limit(50)
                    .snapshots(),
                builder: (context, snap) {
                  if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                  final msgs = snap.data!.docs;
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: msgs.length,
                    itemBuilder: (context, i) {
                      final m = msgs[i].data() as Map<String, dynamic>;
                      final isMe = m['senderRole'] == 'client';
                      return Align(
                        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isMe ? kClientPrimary : Colors.grey.shade200,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            m['text'] ?? '',
                            style: TextStyle(color: isMe ? Colors.white : Colors.black87, fontSize: 15),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      decoration: const InputDecoration(hintText: 'اكتب رسالتك للإدارة...', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(icon: const Icon(Icons.send, color: kClientPrimary, size: 30), onPressed: _send),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
