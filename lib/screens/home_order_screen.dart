import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../main.dart';
import '../utils/client_helpers.dart';
import 'map_picker_screen.dart';

const String kClientAppVersion = '1.0.0';

class ClientMainShell extends StatefulWidget {
  final String clientId;
  const ClientMainShell({super.key, required this.clientId});

  @override
  State<ClientMainShell> createState() => _ClientMainShellState();
}

class _ClientMainShellState extends State<ClientMainShell> {
  int _tab = 0;
  final List<Map<String, dynamic>> _cart = [];
  bool _updateDialogShown = false;

  Future<void> _logout() async {
    await ClientHelpers.playClick();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('client_id');
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const ClientAuthScreen()), (_) => false);
  }

  void _checkUpdate(Map<String, dynamic> cfg) {
    if (_updateDialogShown) return;
    final latest = (cfg['clientLatestVersion'] ?? '').toString().trim();
    final url = (cfg['clientAppUrl'] ?? '').toString().trim();
    final force = cfg['clientForceUpdate'] == true;
    if (latest.isNotEmpty && latest != kClientAppVersion && url.isNotEmpty) {
      _updateDialogShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDialog(
          context: context,
          barrierDismissible: !force,
          builder: (ctx) => AlertDialog(
            title: const Text('يوجد تحديث جديد للتطبيق!', style: TextStyle(color: kClientPrimary, fontWeight: FontWeight.bold)),
            content: Text('تم إصدار النسخة ($latest) بمميزات وتحسينات جديدة. يرجى التحديث الآن للاستمرار بأفضل أداء.'),
            actions: [
              if (!force)
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('لاحقاً')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: kClientPrimary, foregroundColor: Colors.white),
                onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                child: const Text('تحديث الآن'),
              ),
            ],
          ),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('app_config').doc('master').snapshots(),
      builder: (context, cfgSnap) {
        if (cfgSnap.hasData && cfgSnap.data!.exists) {
          _checkUpdate((cfgSnap.data!.data() as Map<String, dynamic>?) ?? {});
        }
        return StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance.collection('clients').doc(widget.clientId).snapshots(),
          builder: (context, snap) {
            if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
            if (!snap.data!.exists) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _logout());
              return const Scaffold(body: Center(child: Text('جاري الخروج...')));
            }
            final cData = snap.data!.data() as Map<String, dynamic>;
            if (cData['isBanned'] == true) {
              return Scaffold(
                body: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.block, size: 70, color: Colors.red),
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
              _HomeOrderTab(
                clientId: widget.clientId,
                cData: cData,
                onAddCart: (item) => setState(() {
                  _cart.add(item);
                  _tab = 1;
                }),
                onGoOrders: () => setState(() => _tab = 2),
              ),
              _CartTab(
                clientId: widget.clientId,
                cData: cData,
                items: _cart,
                onRemove: (i) => setState(() => _cart.removeAt(i)),
                onClear: () => setState(() => _cart.clear()),
                onSent: () => setState(() => _tab = 2),
              ),
              _OrdersTab(clientId: widget.clientId, cData: cData),
              _MoreTab(clientId: widget.clientId, cData: cData, onLogout: _logout),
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
                      icon: Badge(isLabelVisible: _cart.isNotEmpty, label: Text('${_cart.length}'), child: const Icon(Icons.shopping_cart)),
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
      },
    );
  }
}

class _HomeOrderTab extends StatefulWidget {
  final String clientId;
  final Map<String, dynamic> cData;
  final void Function(Map<String, dynamic>) onAddCart;
  final VoidCallback onGoOrders;
  const _HomeOrderTab({required this.clientId, required this.cData, required this.onAddCart, required this.onGoOrders});

  @override
  State<_HomeOrderTab> createState() => _HomeOrderTabState();
}

class _HomeOrderTabState extends State<_HomeOrderTab> {
  String _cat = 'مطاعم';
  String _srv = 'normal';
  String _veh = 'دراجة بخارية';
  final _pickupCtrl = TextEditingController();
  final _stopCtrl = TextEditingController();
  final _dropCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();
  final _promoCtrl = TextEditingController();
  final _schedCtrl = TextEditingController();

  double _pLat = 0, _pLng = 0, _sLat = 0, _sLng = 0, _dLat = 0, _dLng = 0, _km = 3.0;
  bool _mapDone = false, _showStop = false, _busy = false;
  double _disc = 0, _tip = 0;
  String _promo = '', _photo = '';

  @override
  void initState() {
    super.initState();
    _dropCtrl.text = (widget.cData['address'] ?? '').toString();
  }

  Future<void> _openMap() async {
    await ClientHelpers.playClick();
    final isRide = _srv == 'ride' || _srv == 'banota';
    final res = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          isRideCategory: isRide,
          isRideService: isRide,
          initialPickup: _pLat != 0 ? LatLng(_pLat, _pLng) : null,
          initialDropoff: _dLat != 0 ? LatLng(_dLat, _dLng) : null,
          initialVehicleType: _veh == 'سيارة ملاكي' ? 'car' : 'bike',
        ),
      ),
    );
    if (res != null && mounted) {
      final pLat = (res['pickupLat'] as num?)?.toDouble() ?? 0;
      final pLng = (res['pickupLng'] as num?)?.toDouble() ?? 0;
      final dLat = (res['dropoffLat'] as num?)?.toDouble() ?? 0;
      final dLng = (res['dropoffLng'] as num?)?.toDouble() ?? 0;
      String pText = (res['pickupAddress'] ?? '').toString();
      String dText = (res['dropoffAddress'] ?? '').toString();
      if (pLat != 0 && (pText.isEmpty || pText.contains(','))) {
        pText = await ClientHelpers.getAddressFromLatLng(LatLng(pLat, pLng));
      }
      if (dLat != 0 && (dText.isEmpty || dText.contains(','))) {
        dText = await ClientHelpers.getAddressFromLatLng(LatLng(dLat, dLng));
      }
      if (!mounted) return;
      setState(() {
        _pLat = pLat;
        _pLng = pLng;
        _dLat = dLat;
        _dLng = dLng;
        if (pText.isNotEmpty) _pickupCtrl.text = pText;
        if (dText.isNotEmpty) _dropCtrl.text = dText;
        _km = (res['distanceKm'] as num?)?.toDouble() ?? 3.0;
        _mapDone = true;
      });
    }
  }

  Future<void> _pickStopOnMap() async {
    await ClientHelpers.playClick();
    final res = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          isRideCategory: true,
          isRideService: true,
          initialPickup: _sLat != 0 ? LatLng(_sLat, _sLng) : (_pLat != 0 ? LatLng(_pLat, _pLng) : null),
          initialDropoff: _dLat != 0 ? LatLng(_dLat, _dLng) : null,
        ),
      ),
    );
    if (res != null && mounted) {
      final lat = (res['pickupLat'] as num?)?.toDouble() ?? 0;
      final lng = (res['pickupLng'] as num?)?.toDouble() ?? 0;
      if (lat != 0) {
        final streetName = await ClientHelpers.getAddressFromLatLng(LatLng(lat, lng));
        if (!mounted) return;
        setState(() {
          _sLat = lat;
          _sLng = lng;
          _stopCtrl.text = streetName;
        });
        if (_pLat != 0 && _dLat != 0) {
          final route = await ClientHelpers.calculateFullTripRoute(
            pickupLocation: LatLng(_pLat, _pLng),
            firstDestination: LatLng(_sLat, _sLng),
            dropoffLocation: LatLng(_dLat, _dLng),
          );
          if (mounted) {
            setState(() => _km = (route['distanceKm'] as num?)?.toDouble() ?? _km);
          }
        }
      }
    }
  }

  double _calcPrice(Map<String, dynamic> cfg) {
    double base = (cfg['normalBase'] ?? 15).toDouble();
    double perKm = (cfg['normalPerKm'] ?? 3.5).toDouble();
    if (_srv == 'banota') {
      base = (cfg['banotaBase'] ?? 18).toDouble();
      perKm = (cfg['banotaPerKm'] ?? 6.0).toDouble();
    } else if (_srv == 'ride') {
      base = _veh == 'سيارة ملاكي' ? (cfg['carBase'] ?? 12).toDouble() : (cfg['motoBase'] ?? 8).toDouble();
      perKm = _veh == 'سيارة ملاكي' ? (cfg['carPerKm'] ?? 5.0).toDouble() : (cfg['motoPerKm'] ?? 3.0).toDouble();
    } else if (_srv == 'shipping') {
      base = _veh == 'ربع نقل' ? (cfg['pickupBase'] ?? 60).toDouble() : (cfg['tricycleBase'] ?? 30).toDouble();
      perKm = _veh == 'ربع نقل' ? (cfg['pickupPerKm'] ?? 8.0).toDouble() : (cfg['tricyclePerKm'] ?? 5.5).toDouble();
    }
    final surge = cfg['surgeActive'] == true ? (cfg['surgeAmount'] ?? 5).toDouble() : 0.0;
    final extra = _km > 3 ? (_km - 3) : 0.0;
    double tot = base + (extra * perKm) + surge - _disc;
    if (tot < 10) tot = 10;
    return tot + _tip;
  }

  Map<String, dynamic> _buildOrderPayload(Map<String, dynamic> cfg, double total) {
    final pin = (_srv == 'normal' || _srv == 'shipping') ? ClientHelpers.generatePin4() : '';
    final commPct = (cfg['adminCommissionPct'] ?? 15).toDouble();
    return {
      'title': '$_cat (${_pickupCtrl.text.trim().isEmpty ? 'توصيل' : _pickupCtrl.text.trim()})',
      'serviceType': _srv,
      'vehicleChoice': _veh,
      'storeName': _srv == 'normal' ? _pickupCtrl.text.trim() : '',
      'pickupAddress': _pickupCtrl.text.trim().isEmpty ? 'موقع العميل' : _pickupCtrl.text.trim(),
      'pickupLat': _pLat,
      'pickupLng': _pLng,
      'stopAddress': _stopCtrl.text.trim(),
      'stopLat': _sLat,
      'stopLng': _sLng,
      'dropAddress': _dropCtrl.text.trim(),
      'dropLat': _dLat,
      'dropLng': _dLng,
      'details': _detailsCtrl.text.trim(),
      'scheduledTime': _schedCtrl.text.trim(),
      'clientImage': _photo,
      'zone': widget.cData['zone'] ?? _dropCtrl.text.trim(),
      'price': total,
      'driverTip': _tip,
      'promoCode': _promo,
      'promoDiscount': _disc,
      'adminCommission': (total - _tip) * (commPct / 100.0),
      'deliveryPin': pin,
      'isB2B': false,
    };
  }

  Widget _catCard(String title, String srv, IconData icon) {
    final sel = _cat == title;
    return InkWell(
      onTap: () {
        ClientHelpers.playClick();
        setState(() {
          _cat = title;
          _srv = srv;
          if (srv == 'ride') _veh = 'دراجة بخارية';
          if (srv == 'shipping') _veh = 'تروسيكل';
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
            CircleAvatar(backgroundColor: const Color(0xFFFCE4EC), child: Icon(icon, color: kClientPrimary)),
            const SizedBox(height: 6),
            Text(title, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: sel ? kClientPrimary : Colors.black87)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('app_config').doc('master').snapshots(),
      builder: (context, cfgSnap) {
        final cfg = (cfgSnap.data?.data() as Map<String, dynamic>?) ?? {};
        final paused = cfg['ordersPaused'] == true;
        final total = _calcPrice(cfg);

        return Scaffold(
          appBar: AppBar(title: const Text('أسماء المصطفى'), centerTitle: true, backgroundColor: kClientPrimary, foregroundColor: Colors.white),
          body: RefreshIndicator(
            onRefresh: () async => ClientHelpers.playClick(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
              children: [
                if (paused)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.red)),
                    child: Text((cfg['pauseMessage'] ?? 'الطلبات متوقفة مؤقتاً').toString(), style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                  ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFCE4EC), borderRadius: BorderRadius.circular(12)),
                  child: Text((cfg['clientWelcome'] ?? 'أهلاً بك في أسماء المصطفى').toString(), style: const TextStyle(color: kClientPrimary, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                ),
                const SizedBox(height: 12),
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance.collection('categories').where('isActive', isEqualTo: true).snapshots(),
                  builder: (context, cSnap) {
                    final extra = cSnap.data?.docs ?? [];
                    final tiles = <Widget>[
                      _catCard('مطاعم', 'normal', Icons.restaurant),
                      _catCard('سوبرماركت', 'normal', Icons.shopping_cart),
                      _catCard('صيدليات', 'normal', Icons.local_pharmacy),
                      _catCard('اشحن أي حاجة', 'shipping', Icons.local_shipping),
                      _catCard('وصلني مشوار', 'ride', Icons.directions_car),
                      _catCard('مشوار بنوتة', 'banota', Icons.woman),
                    ];
                    for (var d in extra) {
                      final nm = ((d.data() as Map)['name'] ?? '').toString();
                      if (nm.isNotEmpty) tiles.add(_catCard(nm, 'normal', Icons.local_offer));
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
                const SizedBox(height: 12),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.teal.shade700, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    icon: const Icon(Icons.map),
                    label: Text(_mapDone ? 'تعديل المسار على الخريطة (${_km.toStringAsFixed(1)} كم)' : 'تحديد الانطلاق والوصول بالدبوس على الخريطة'),
                    onPressed: _openMap,
                  ),
                ),
                const SizedBox(height: 10),
                if (_srv == 'ride')
                  DropdownButtonFormField<String>(
                    value: _veh,
                    decoration: const InputDecoration(labelText: 'وسيلة التوصيل', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'دراجة بخارية', child: Text('سكوتر / موتوسيكل')),
                      DropdownMenuItem(value: 'سيارة ملاكي', child: Text('سيارة ملاكي')),
                    ],
                    onChanged: (v) => setState(() => _veh = v ?? 'دراجة بخارية'),
                  ),
                if (_srv == 'shipping')
                  DropdownButtonFormField<String>(
                    value: _veh,
                    decoration: const InputDecoration(labelText: 'مركبة الشحن', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'تروسيكل', child: Text('تروسيكل')),
                      DropdownMenuItem(value: 'ربع نقل', child: Text('ربع نقل')),
                    ],
                    onChanged: (v) => setState(() => _veh = v ?? 'تروسيكل'),
                  ),
                const SizedBox(height: 10),
                TextField(controller: _pickupCtrl, decoration: InputDecoration(labelText: _srv == 'normal' ? 'اسم المتجر / المطعم' : 'نقطة الانطلاق', border: const OutlineInputBorder())),
                if (_srv != 'normal') ...[
                  TextButton.icon(
                    icon: Icon(_showStop ? Icons.remove_circle : Icons.add_circle, color: Colors.deepOrange),
                    label: Text(_showStop ? 'إلغاء نقطة التوقف' : '+ إضافة نقطة توقف في الطريق', style: const TextStyle(color: Colors.deepOrange)),
                    onPressed: () => setState(() {
                      _showStop = !_showStop;
                      if (!_showStop) {
                        _stopCtrl.clear();
                        _sLat = 0;
                        _sLng = 0;
                      }
                    }),
                  ),
                  if (_showStop) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(controller: _stopCtrl, decoration: const InputDecoration(labelText: 'عنوان نقطة التوقف', border: OutlineInputBorder())),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.deepOrange, foregroundColor: Colors.white),
                          icon: const Icon(Icons.pin_drop, size: 18),
                          label: const Text('من الخريطة'),
                          onPressed: _pickStopOnMap,
                        ),
                      ],
                    ),
                  ],
                ],
                const SizedBox(height: 10),
                TextField(controller: _dropCtrl, decoration: const InputDecoration(labelText: 'عنوان الوصول / التسليم', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: _detailsCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'تفاصيل الطلب أو ملاحظات', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.camera_alt, color: kClientPrimary),
                        label: const Text('تصوير الطلب'),
                        onPressed: () async {
                          final xf = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 45, maxWidth: 800);
                          if (xf != null) {
                            final b = await xf.readAsBytes();
                            setState(() => _photo = base64Encode(b));
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(controller: _promoCtrl, decoration: const InputDecoration(labelText: 'كود خصم', border: OutlineInputBorder())),
                    ),
                    IconButton(
                      icon: const Icon(Icons.check_circle, color: kClientPrimary),
                      onPressed: () async {
                        final code = _promoCtrl.text.trim().toUpperCase();
                        if (code.isEmpty) return;
                        final d = await FirebaseFirestore.instance.collection('promo_codes').doc(code).get();
                        if (d.exists && d.data()?['isActive'] == true) {
                          setState(() {
                            _disc = (d.data()?['discount'] ?? 0).toDouble();
                            _promo = code;
                          });
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: _schedCtrl, decoration: const InputDecoration(labelText: 'جدولة لموعد محدد (اختياري)', border: OutlineInputBorder())),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [0.0, 5.0, 10.0, 20.0]
                      .map((t) => ChoiceChip(label: Text(t == 0 ? 'بدون إكرامية' : '+${t.toInt()} ج إكرامية'), selected: _tip == t, onSelected: (_) => setState(() => _tip = t)))
                      .toList(),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          if (_dropCtrl.text.trim().isEmpty) return;
                          widget.onAddCart(_buildOrderPayload(cfg, total));
                        },
                        child: const Text('أضف للسلة'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: paused ? Colors.grey : kClientPrimary, foregroundColor: Colors.white),
                        onPressed: (paused || _busy)
                            ? null
                            : () async {
                                if (_dropCtrl.text.trim().isEmpty) return;
                                setState(() => _busy = true);
                                await ClientHelpers.playClick();
                                final db = FirebaseFirestore.instance;
                                await db.collection('orders').add({
                                  ..._buildOrderPayload(cfg, total),
                                  'clientId': widget.clientId,
                                  'clientName': widget.cData['name'] ?? '',
                                  'clientPhone': widget.cData['phone'] ?? '',
                                  'status': 'pending',
                                  'createdAt': FieldValue.serverTimestamp(),
                                });
                                await db.collection('clients').doc(widget.clientId).update({'loyaltyPoints': FieldValue.increment(10)});
                                _detailsCtrl.clear();
                                setState(() {
                                  _photo = '';
                                  _disc = 0;
                                  _tip = 0;
                                  _busy = false;
                                });
                                widget.onGoOrders();
                              },
                        child: Text(_busy ? 'جاري الإرسال...' : 'إرسال الآن (${total.toStringAsFixed(0)} ج كاش)'),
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

class _CartTab extends StatelessWidget {
  final String clientId;
  final Map<String, dynamic> cData;
  final List<Map<String, dynamic>> items;
  final void Function(int) onRemove;
  final VoidCallback onClear;
  final VoidCallback onSent;

  const _CartTab({required this.clientId, required this.cData, required this.items, required this.onRemove, required this.onClear, required this.onSent});

  @override
  Widget build(BuildContext context) {
    final total = items.fold(0.0, (s, e) => s + ((e['price'] ?? 0) as num).toDouble());
    return Scaffold(
      appBar: AppBar(title: const Text('سلة الطلبات'), backgroundColor: kClientPrimary, foregroundColor: Colors.white),
      body: items.isEmpty
          ? const Center(child: Text('السلة فارغة حالياً'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
              children: [
                ...List.generate(items.length, (i) {
                  final it = items[i];
                  return Card(
                    child: ListTile(
                      title: Text(it['title'] ?? 'طلب'),
                      subtitle: Text('إلى: ${it['dropAddress'] ?? ''}'),
                      trailing: IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => onRemove(i)),
                    ),
                  );
                }),
                const SizedBox(height: 12),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: kClientPrimary, foregroundColor: Colors.white, minimumSize: const Size(double.infinity, 50)),
                  onPressed: () async {
                    final db = FirebaseFirestore.instance;
                    for (var it in items) {
                      await db.collection('orders').add({
                        ...it,
                        'clientId': clientId,
                        'clientName': cData['name'] ?? '',
                        'clientPhone': cData['phone'] ?? '',
                        'status': 'pending',
                        'createdAt': FieldValue.serverTimestamp(),
                      });
                    }
                    onClear();
                    onSent();
                  },
                  child: Text('تأكيد السلة (${total.toStringAsFixed(0)} ج كاش)'),
                ),
              ],
            ),
    );
  }
}
class _OrdersTab extends StatelessWidget {
  final String clientId;
  final Map<String, dynamic> cData;
  const _OrdersTab({required this.clientId, required this.cData});

  void _cancelWithReasonDialog(BuildContext context, DocumentReference orderRef) {
    final reasons = ['تأخر الكابتن', 'غيّرت رأيي', 'طلبت بالخطأ', 'أخرى'];
    String selected = reasons.first;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('سبب إلغاء الطلب'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: reasons
                .map((r) => RadioListTile<String>(
                      title: Text(r),
                      value: r,
                      groupValue: selected,
                      onChanged: (v) => setSt(() => selected = v!),
                    ))
                .toList(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('تراجع')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
              onPressed: () async {
                await orderRef.update({'status': 'cancelled', 'cancelledBy': 'العميل', 'cancelReason': selected});
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('تأكيد الإلغاء'),
            ),
          ],
        ),
      ),
    );
  }

  void _openLiveCaptainMap(BuildContext context, String driverId, String driverName, double dropLat, double dropLng) {
    ClientHelpers.playClick();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text('تتبع الكابتن $driverName حياً'), backgroundColor: kClientPrimary, foregroundColor: Colors.white),
          body: StreamBuilder<DocumentSnapshot>(
            stream: FirebaseFirestore.instance.collection('captains').doc(driverId).snapshots(),
            builder: (context, snap) {
              final dm = (snap.data?.data() as Map<String, dynamic>?) ?? {};
              final dLat = (dm['lat'] as num?)?.toDouble() ?? 30.0561;
              final dLng = (dm['lng'] as num?)?.toDouble() ?? 31.3301;
              final capPt = LatLng(dLat, dLng);
              final markers = <Marker>[
                Marker(
                  point: capPt,
                  width: 50,
                  height: 50,
                  child: const Icon(Icons.delivery_dining, color: kClientPrimary, size: 42),
                ),
              ];
              if (dropLat != 0 && dropLng != 0) {
                markers.add(
                  Marker(
                    point: LatLng(dropLat, dropLng),
                    width: 44,
                    height: 44,
                    child: const Icon(Icons.location_pin, color: Colors.green, size: 40),
                  ),
                );
              }
              return FlutterMap(
                options: MapOptions(initialCenter: capPt, initialZoom: 15.0),
                children: [
                  TileLayer(urlTemplate: 'https://openstreetmap.org{z}/{x}/{y}.png', userAgentPackageName: 'com.asmaa.client'),
                  MarkerLayer(markers: markers),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('طلباتي'), backgroundColor: kClientPrimary, foregroundColor: Colors.white),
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
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
              itemCount: docs.length,
              itemBuilder: (context, i) {
                final d = docs[i];
                final m = d.data() as Map<String, dynamic>;
                final st = (m['status'] ?? 'pending').toString();
                final pin = (m['deliveryPin'] ?? '').toString();
                final dPhone = (m['driverPhone'] ?? '').toString();
                final dId = (m['driverId'] ?? '').toString();
                final dropLat = (m['dropLat'] as num?)?.toDouble() ?? 0;
                final dropLng = (m['dropLng'] as num?)?.toDouble() ?? 0;
                final isAct = st == 'accepted' || st == 'arrived_store' || st == 'picked_up' || st == 'in_progress';
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${m['title'] ?? 'طلب'} — ${m['price'] ?? 0} ج', style: const TextStyle(fontWeight: FontWeight.bold, color: kClientPrimary)),
                        Text('الحالة: $st | الكابتن: ${m['driverName'] ?? 'جاري الإسناد'}'),
                        if ((m['stopAddress'] ?? '').toString().isNotEmpty)
                          Text('نقطة توقف: ${m['stopAddress']}', style: const TextStyle(color: Colors.deepOrange, fontSize: 12)),
                        if (pin.isNotEmpty && st != 'completed' && st != 'cancelled')
                          Text('كود التسليم: $pin', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (isAct && dId.isNotEmpty)
                              TextButton.icon(
                                icon: const Icon(Icons.my_location, color: Colors.teal),
                                label: const Text('تتبع الكابتن حياً'),
                                onPressed: () => _openLiveCaptainMap(context, dId, (m['driverName'] ?? '').toString(), dropLat, dropLng),
                              ),
                            if (isAct)
                              TextButton.icon(
                                icon: const Icon(Icons.forum),
                                label: const Text('محادثة الكابتن'),
                                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _ChatBox(path: 'orders/${d.id}/chat', role: 'client', name: (cData['name'] ?? '').toString()))),
                              ),
                            if (isAct && dPhone.isNotEmpty)
                              TextButton.icon(
                                icon: const Icon(Icons.chat, color: Colors.green),
                                label: const Text('واتساب'),
                                onPressed: () => ClientHelpers.openWhatsApp(dPhone),
                              ),
                            if (st == 'pending' || st == 'accepted')
                              TextButton(onPressed: () => _cancelWithReasonDialog(context, d.reference), child: const Text('إلغاء الطلب', style: TextStyle(color: Colors.red))),
                            if (st == 'completed' && m['clientRated'] != true)
                              TextButton(
                                onPressed: () async {
                                  await FirebaseFirestore.instance.collection('ratings').add({'orderId': d.id, 'ratedBy': 'client', 'driverId': dId, 'stars': 5, 'createdAt': FieldValue.serverTimestamp()});
                                  await d.reference.update({'clientRated': true});
                                },
                                child: const Text('تقييم 5 نجوم'),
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

class _MoreTab extends StatelessWidget {
  final String clientId;
  final Map<String, dynamic> cData;
  final VoidCallback onLogout;
  const _MoreTab({required this.clientId, required this.cData, required this.onLogout});

  @override
  Widget build(BuildContext context) {
    final name = (cData['name'] ?? '').toString();
    final pts = (cData['loyaltyPoints'] ?? 0) as int;
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('app_config').doc('master').snapshots(),
      builder: (context, s) {
        final cfg = (s.data?.data() as Map<String, dynamic>?) ?? {};
        final sup = (cfg['supportPhone'] ?? '01108575627').toString();
        final url = (cfg['clientAppUrl'] ?? 'https://google.com').toString();
        return Scaffold(
          appBar: AppBar(title: const Text('المزيد'), backgroundColor: kClientPrimary, foregroundColor: Colors.white),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
            children: [
              Card(
                child: ListTile(
                  title: Text('أهلاً $name'),
                  subtitle: Text('نقط الولاء: $pts نقطة'),
                ),
              ),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.support_agent, color: kClientPrimary),
                      title: const Text('محادثة الإدارة المباشرة'),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => _ChatBox(
                            path: 'support_chats/client_$clientId/messages',
                            role: 'client',
                            name: name,
                            metaDoc: 'support_chats/client_$clientId',
                          ),
                        ),
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.chat, color: Colors.green),
                      title: const Text('واتساب الإدارة'),
                      onTap: () => ClientHelpers.openWhatsApp(sup),
                    ),
                  ],
                ),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      const Text('شارك التطبيق (QR)', style: TextStyle(fontWeight: FontWeight.bold, color: kClientPrimary)),
                      const SizedBox(height: 8),
                      SizedBox(width: 140, height: 140, child: QrImageView(data: url, version: QrVersions.auto)),
                    ],
                  ),
                ),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.logout, color: Colors.red),
                label: const Text('خروج', style: TextStyle(color: Colors.red)),
                onPressed: onLogout,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ChatBox extends StatefulWidget {
  final String path;
  final String role;
  final String name;
  final String? metaDoc;
  const _ChatBox({required this.path, required this.role, required this.name, this.metaDoc});

  @override
  State<_ChatBox> createState() => _ChatBoxState();
}

class _ChatBoxState extends State<_ChatBox> {
  final _c = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المحادثة المباشرة'), backgroundColor: kClientPrimary, foregroundColor: Colors.white),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance.collection(widget.path).orderBy('createdAt', descending: true).snapshots(),
                builder: (context, s) {
                  if (!s.hasData) return const Center(child: CircularProgressIndicator());
                  final docs = s.data!.docs;
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: docs.length,
                    itemBuilder: (context, i) {
                      final m = docs[i].data() as Map<String, dynamic>;
                      final me = m['senderRole'] == widget.role;
                      return Align(
                        alignment: me ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(color: me ? kClientPrimary : Colors.grey.shade200, borderRadius: BorderRadius.circular(10)),
                          child: Text(m['text'] ?? '', style: TextStyle(color: me ? Colors.white : Colors.black87)),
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
                  Expanded(child: TextField(controller: _c, decoration: const InputDecoration(hintText: 'اكتب رسالتك...', border: OutlineInputBorder()))),
                  IconButton(
                    icon: const Icon(Icons.send, color: kClientPrimary),
                    onPressed: () async {
                      final t = _c.text.trim();
                      if (t.isEmpty) return;
                      _c.clear();
                      await FirebaseFirestore.instance.collection(widget.path).add({
                        'text': t,
                        'senderRole': widget.role,
                        'senderName': widget.name,
                        'createdAt': FieldValue.serverTimestamp(),
                      });
                      if (widget.metaDoc != null) {
                        await FirebaseFirestore.instance.doc(widget.metaDoc!).set({
                          'lastSender': widget.name,
                          'lastMessage': t,
                          'updatedAt': FieldValue.serverTimestamp(),
                        }, SetOptions(merge: true));
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
