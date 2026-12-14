import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../utils/client_helpers.dart';
import '../utils/egypt_zones.dart';
import 'client_chat_screen.dart';
import 'map_picker_screen.dart';

class HomeOrderScreen extends StatefulWidget {
  final VoidCallback? onOrderSubmitted;
  const HomeOrderScreen({super.key, this.onOrderSubmitted});

  @override
  State<HomeOrderScreen> createState() => _HomeOrderScreenState();
}

class _HomeOrderScreenState extends State<HomeOrderScreen> {
  static const Color kPrimary = Color(0xFF880E4F);

  String _selectedType = 'normal';
  String _selectedCategoryName = 'مطاعم';
  String _selectedGov = EgyptZones.governorates.first;
  String? _selectedZone;

  final _detailsCtrl = TextEditingController();
  final _pickupAddrCtrl = TextEditingController();
  final _dropoffAddrCtrl = TextEditingController();
  final _stopAddrCtrl = TextEditingController();
  final _tipCtrl = TextEditingController(text: '0');

  LatLng? _pickupLatLng;
  LatLng? _dropoffLatLng;
  LatLng? _stopLatLng;

  double _distanceKm = 0.0;
  int _durationMin = 0;
  double _deliveryFee = 0.0;
  bool _isSubmitting = false;
  bool _isLocating = false;

  File? _orderPhoto;
  List<Map<String, dynamic>> _savedAddresses = [];
  bool _banotaVerified = false;
  String _clientName = '';
  String _clientPhone = '';

  @override
  void initState() {
    super.initState();
    _initClientDataAndLocation();
    _checkForceUpdate();
  }

  Future<void> _initClientDataAndLocation() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      final doc = await FirebaseFirestore.instance.collection('clients').doc(uid).get();
      if (doc.exists && mounted) {
        final d = doc.data()!;
        setState(() {
          _clientName = (d['name'] ?? '').toString();
          _clientPhone = (d['phone'] ?? '').toString();
          _banotaVerified = d['banotaVerified'] == true;
          _savedAddresses = List<Map<String, dynamic>>.from(d['savedAddresses'] ?? []);
        });
      }
    }
    await _detectMyCurrentLocation();
  }

  Future<void> _detectMyCurrentLocation() async {
    setState(() => _isLocating = true);
    final pos = await ClientHelpers.getCurrentPositionSafe();
    if (pos != null) {
      final ll = LatLng(pos.latitude, pos.longitude);
      final addr = await ClientHelpers.getAddressFromLatLng(pos.latitude, pos.longitude);
      if (mounted) {
        setState(() {
          if (_selectedType == 'ride' || _selectedType == 'banota') {
            _pickupLatLng = ll;
            _pickupAddrCtrl.text = addr;
          } else {
            _dropoffLatLng = ll;
            _dropoffAddrCtrl.text = addr;
          }
        });
        await _recalculateTrip();
      }
    }
    if (mounted) setState(() => _isLocating = false);
  }

  Future<void> _checkForceUpdate() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final currentBuild = int.tryParse(info.buildNumber) ?? 1;
      final doc = await FirebaseFirestore.instance.collection('app_config').doc('master').get();
      final cfg = doc.data() ?? {};
      final minBuild = (cfg['clientMinBuild'] ?? 1) as int;
      final updateUrl = (cfg['clientUpdateUrl'] ?? '').toString();
      if (currentBuild < minBuild && updateUrl.isNotEmpty && mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: const Text('تحديث إجباري للتطبيق'),
              content: const Text('يتوفر إصدار جديد من تطبيق عميل أسماء المصطفى، يرجى التحديث للمتابعة.'),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: kPrimary, foregroundColor: Colors.white),
                  onPressed: () => ClientHelpers.openWhatsApp('', updateUrl),
                  child: const Text('تحديث الآن'),
                ),
              ],
            ),
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _recalculateTrip() async {
    if (_pickupLatLng == null || _dropoffLatLng == null) return;
    final res = await ClientHelpers.calculateFullTripRoute(
      start: _pickupLatLng!,
      end: _dropoffLatLng!,
      stop: _stopLatLng,
    );
    final double dist = (res['distanceKm'] ?? 0.0).toDouble();
    final int mins = (res['durationMinutes'] ?? 1) as int;

    final cfgDoc = await FirebaseFirestore.instance.collection('app_config').doc('master').get();
    final cfg = cfgDoc.data() ?? {};
    double fee = 0.0;

    if (_selectedType == 'ride' || _selectedType == 'banota') {
      final double base = ((cfg['rideBaseFare'] ?? cfg['baseFare'] ?? 15) as num).toDouble();
      final double perKm = ((cfg['ridePerKm'] ?? cfg['perKmRate'] ?? 5) as num).toDouble();
      final double perMin = ((cfg['ridePerMin'] ?? 1) as num).toDouble();
      final double minFare = ((cfg['rideMinFare'] ?? 25) as num).toDouble();
      final calc = base + (dist * perKm) + (mins * perMin);
      fee = (calc < minFare ? minFare : calc).ceilToDouble();
    } else if (_selectedType == 'shipping') {
      final double base = ((cfg['shippingBaseFare'] ?? cfg['baseFare'] ?? 25) as num).toDouble();
      final double perKm = ((cfg['shippingPerKm'] ?? cfg['perKmRate'] ?? 5) as num).toDouble();
      fee = (base + (dist * perKm)).ceilToDouble();
    } else {
      final double base = ((cfg['normalBaseFare'] ?? cfg['baseFare'] ?? 20) as num).toDouble();
      final double freeKm = ((cfg['normalFreeKm'] ?? 3) as num).toDouble();
      final double perKm = ((cfg['normalPerKm'] ?? cfg['perKmRate'] ?? 3) as num).toDouble();
      final extra = dist > freeKm ? (dist - freeKm) : 0.0;
      fee = (base + (extra * perKm)).ceilToDouble();
    }

    if (mounted) {
      setState(() {
        _distanceKm = dist;
        _durationMin = mins;
        _deliveryFee = fee;
      });
    }
  }

  Future<void> _openFullMapPicker() async {
    await ClientHelpers.playClick();
    final res = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          initialStart: _pickupLatLng,
          initialEnd: _dropoffLatLng,
          initialStop: _stopLatLng,
          serviceType: _selectedType,
        ),
      ),
    );
    if (res is Map && mounted) {
      setState(() {
        _pickupLatLng = LatLng(res['startLat'], res['startLng']);
        _pickupAddrCtrl.text = res['startAddress'] ?? '';
        _dropoffLatLng = LatLng(res['endLat'], res['endLng']);
        _dropoffAddrCtrl.text = res['endAddress'] ?? '';
        if (res['stopLat'] != null && res['stopLng'] != null) {
          _stopLatLng = LatLng(res['stopLat'], res['stopLng']);
          _stopAddrCtrl.text = res['stopAddress'] ?? '';
        }
        _distanceKm = (res['distanceKm'] ?? 0.0).toDouble();
        _durationMin = (res['durationMinutes'] ?? 1) as int;
        if ((res['estimatedPrice'] ?? 0) > 0) {
          _deliveryFee = (res['estimatedPrice'] as num).toDouble();
        }
      });
      await _recalculateTrip();
    }
  }

  Future<void> _pickStopOnMap() async {
    await ClientHelpers.playClick();
    final res = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          initialStart: _stopLatLng ?? _pickupLatLng,
          isSinglePointMode: true,
          singlePointTitle: 'تحديد نقطة التوقف على الخريطة',
          serviceType: _selectedType,
        ),
      ),
    );
    if (res is Map && mounted) {
      setState(() {
        _stopLatLng = LatLng(res['lat'], res['lng']);
        _stopAddrCtrl.text = res['address'] ?? '';
      });
      await _recalculateTrip();
    }
  }

  Future<void> _saveCurrentAddressDialog() async {
    final targetLat = (_selectedType == 'ride' || _selectedType == 'banota')
        ? _pickupLatLng
        : _dropoffLatLng;
    final targetAddr = (_selectedType == 'ride' || _selectedType == 'banota')
        ? _pickupAddrCtrl.text.trim()
        : _dropoffAddrCtrl.text.trim();

    if (targetLat == null || targetAddr.isEmpty) {
      _snack('حدد عنوانك أولاً لحفظه في دفتر العناوين', isError: true);
      return;
    }

    final labelCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حفظ العنوان'),
          content: TextField(
            controller: labelCtrl,
            decoration: const InputDecoration(hintText: 'اسم العنوان (مثل: البيت، الشغل)'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: kPrimary, foregroundColor: Colors.white),
              onPressed: () async {
                final title = labelCtrl.text.trim().isEmpty ? 'عنوان محفوظ' : labelCtrl.text.trim();
                final uid = FirebaseAuth.instance.currentUser?.uid;
                if (uid != null) {
                  final newItem = {
                    'title': title,
                    'address': targetAddr,
                    'lat': targetLat.latitude,
                    'lng': targetLat.longitude,
                  };
                  await FirebaseFirestore.instance.collection('clients').doc(uid).update({
                    'savedAddresses': FieldValue.arrayUnion([newItem]),
                  });
                  if (mounted) {
                    setState(() => _savedAddresses.add(newItem));
                  }
                }
                if (ctx.mounted) Navigator.pop(ctx);
                _snack('تم حفظ العنوان بنجاح');
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _ensureBanotaIdVerified() async {
    if (_banotaVerified) return true;
    bool uploaded = false;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('توثيق هوية عميلة بنوتة', style: TextStyle(color: kPrimary)),
          content: const Text(
            'حرصاً على أمانك وأمان الكابتن، يرجى رفع صورة البطاقة الشخصية لمرة واحدة فقط لتفعيل خدمة مشوار بنوتة.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: kPrimary, foregroundColor: Colors.white),
              icon: const Icon(Icons.camera_alt),
              label: const Text('تصوير / رفع البطاقة'),
              onPressed: () async {
                final picked = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 75);
                if (picked != null) {
                  final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
                  final ref = FirebaseStorage.instance.ref('banota_ids/$uid.jpg');
                  await ref.putFile(File(picked.path));
                  final url = await ref.getDownloadURL();
                  await FirebaseFirestore.instance.collection('clients').doc(uid).update({
                    'banotaIdUrl': url,
                    'banotaVerified': true,
                  });
                  uploaded = true;
                  if (mounted) setState(() => _banotaVerified = true);
                  if (ctx.mounted) Navigator.pop(ctx);
                }
              },
            ),
          ],
        ),
      ),
    );
    return uploaded;
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      ),
    );
  }

  Future<void> _submitOrder() async {
    if (_pickupLatLng == null || _dropoffLatLng == null) {
      _snack('يرجى تحديد نقطة الانطلاق ونقطة الوصول على الخريطة', isError: true);
      return;
    }

    // قاعدة نطاق الزون: 15 كم للطلبات العادية، ومفتوح لـ وصلني/شحن/بنوتة
    final bool isOpenZoneService =
        _selectedType == 'ride' || _selectedType == 'banota' || _selectedType == 'shipping';
    if (!isOpenZoneService && _distanceKm > 15.0) {
      _snack('عذراً، أقصى مسافة للطلبات العادية 15 كم. يمكنك استخدام خدمة (اشحن أي حاجة) للمسافات المفتوحة.', isError: true);
      return;
    }

    if (_selectedType == 'banota') {
      final ok = await _ensureBanotaIdVerified();
      if (!ok) return;
    }

    setState(() => _isSubmitting = true);
    await ClientHelpers.playClick();

    try {
      final uid = FirebaseAuth.instance.currentUser!.uid;
      String? photoUrl;
      if (_orderPhoto != null) {
        final ref = FirebaseStorage.instance
            .ref('order_photos/${uid}_${DateTime.now().millisecondsSinceEpoch}.jpg');
        await ref.putFile(_orderPhoto!);
        photoUrl = await ref.getDownloadURL();
      }

      final double tip = double.tryParse(_tipCtrl.text.trim()) ?? 0.0;
      final bool needsPin = !(_selectedType == 'ride' || _selectedType == 'banota');
      final String? deliveryPin = needsPin ? ClientHelpers.generatePin4() : null;

      await FirebaseFirestore.instance.collection('orders').add({
        'clientId': uid,
        'clientName': _clientName,
        'clientPhone': _clientPhone,
        'serviceType': _selectedType,
        'categoryName': _selectedCategoryName,
        'requiredGender': _selectedType == 'banota' ? 'female' : 'any',
        'governorate': _selectedGov,
        'zone': _selectedZone ?? '',
        'details': _detailsCtrl.text.trim(),
        'pickupAddress': _pickupAddrCtrl.text.trim(),
        'pickupLat': _pickupLatLng!.latitude,
        'pickupLng': _pickupLatLng!.longitude,
        'dropoffAddress': _dropoffAddrCtrl.text.trim(),
        'dropoffLat': _dropoffLatLng!.latitude,
        'dropoffLng': _dropoffLatLng!.longitude,
        'stopAddress': _stopAddrCtrl.text.trim(),
        'stopLat': _stopLatLng?.latitude,
        'stopLng': _stopLatLng?.longitude,
        'distanceKm': _distanceKm,
        'durationMinutes': _durationMin,
        'deliveryFee': _deliveryFee,
        'tip': tip,
        'totalPrice': _deliveryFee + tip,
        'deliveryPin': deliveryPin,
        'orderPhotoUrl': photoUrl,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      await ClientHelpers.playAlert();
      _detailsCtrl.clear();
      _stopAddrCtrl.clear();
      setState(() {
        _stopLatLng = null;
        _orderPhoto = null;
      });
      _snack('تم إرسال طلبك بنجاح! جاري البحث عن أقرب كابتن...');
      widget.onOrderSubmitted?.call();
    } catch (_) {
      _snack('تعذر إرسال الطلب، تأكد من اتصال الإنترنت', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }


  @override
  void dispose() {
    _detailsCtrl.dispose();
    _pickupAddrCtrl.dispose();
    _dropoffAddrCtrl.dispose();
    _stopAddrCtrl.dispose();
    _tipCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFFDF8FA),
        appBar: AppBar(
          backgroundColor: kPrimary,
          foregroundColor: Colors.white,
          title: const Text(
            'عميل أسماء المصطفى',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          actions: [
            IconButton(
              icon: _isLocating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location),
              tooltip: 'تحديث موقعي الحالي',
              onPressed: _isLocating ? null : _detectMyCurrentLocation,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            // 1. متابعة الطلب النشط لحظياً (مهلة 5 دقائق + SOS + PIN)
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('orders')
                  .where('clientId', isEqualTo: uid)
                  .where('status', whereIn: ['pending', 'accepted', 'arrived_store', 'in_progress'])
                  .limit(1)
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData || snap.data!.docs.isEmpty) {
                  return const SizedBox.shrink();
                }
                final doc = snap.data!.docs.first;
                final o = doc.data() as Map<String, dynamic>;
                final String st = (o['status'] ?? 'pending').toString();
                final String sType = (o['serviceType'] ?? 'normal').toString();
                final Timestamp? createdAt = o['createdAt'] as Timestamp?;
                final bool within5Min = createdAt == null ||
                    DateTime.now().difference(createdAt.toDate()).inMinutes < 5;
                final bool canCancel = within5Min && (st == 'pending' || st == 'accepted');
                final bool showSos = (sType == 'ride' || sType == 'banota') &&
                    (st == 'accepted' || st == 'in_progress');

                return Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: kPrimary, width: 1.5),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.delivery_dining, color: kPrimary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'طلبك النشط (${o['categoryName'] ?? 'توصيل'})',
                              style: const TextStyle(fontWeight: FontWeight.bold, color: kPrimary),
                            ),
                          ),
                          if (o['deliveryPin'] != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.amber.shade100,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'كود التسليم: ${o['deliveryPin']}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text('من: ${o['pickupAddress'] ?? ''}', style: const TextStyle(fontSize: 12)),
                      Text('إلى: ${o['dropoffAddress'] ?? ''}', style: const TextStyle(fontSize: 12)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (o['driverId'] != null)
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: kPrimary, foregroundColor: Colors.white),
                              icon: const Icon(Icons.chat, size: 16),
                              label: const Text('شات الكابتن'),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => ClientChatScreen(
                                      orderId: doc.id,
                                      title: 'محادثة الكابتن',
                                    ),
                                  ),
                                );
                              },
                            ),
                          if (canCancel)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                              icon: const Icon(Icons.cancel, size: 16),
                              label: const Text('إلغاء (متاح خلال 5 دقائق)'),
                              onPressed: () async {
                                await doc.reference.update({'status': 'cancelled', 'cancelledBy': 'client'});
                                _snack('تم إلغاء الطلب ضمن مهلة الـ 5 دقائق');
                              },
                            ),
                          if (showSos)
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade800, foregroundColor: Colors.white),
                              icon: const Icon(Icons.sos, size: 18),
                              label: const Text('استغاثة طارئة SOS'),
                              onPressed: () async {
                                final pos = await ClientHelpers.getCurrentPositionSafe();
                                await FirebaseFirestore.instance.collection('sos_alerts').add({
                                  'orderId': doc.id,
                                  'clientId': uid,
                                  'clientName': _clientName,
                                  'clientPhone': _clientPhone,
                                  'driverId': o['driverId'] ?? '',
                                  'driverName': o['driverName'] ?? '',
                                  'serviceType': sType,
                                  'lat': pos?.latitude ?? o['pickupLat'],
                                  'lng': pos?.longitude ?? o['pickupLng'],
                                  'createdAt': FieldValue.serverTimestamp(),
                                  'resolved': false,
                                });
                                _snack('تم إرسال بلاغ استغاثة عاجل للإدارة بموقعك الحالي!', isError: true);
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),

            // 2. الأقسام الديناميكية من المدير + الخدمات الأساسية
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('categories')
                  .where('isActive', isEqualTo: true)
                  .snapshots(),
              builder: (context, snap) {
                final adminCats = snap.data?.docs ?? [];
                final items = <Map<String, String>>[
                  {'type': 'normal', 'name': 'مطاعم'},
                  {'type': 'normal', 'name': 'سوبرماركت'},
                  {'type': 'normal', 'name': 'صيدليات'},
                  {'type': 'ride', 'name': 'وصلني مشوار'},
                  {'type': 'banota', 'name': 'مشوار بنوتة'},
                  {'type': 'shipping', 'name': 'اشحن أي حاجة'},
                  ...adminCats.map((d) => {
                        'type': 'normal',
                        'name': (d['name'] ?? '').toString(),
                      }),
                ];

                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: items.map((it) {
                    final selected = _selectedCategoryName == it['name'];
                    return ChoiceChip(
                      label: Text(it['name']!),
                      selected: selected,
                      selectedColor: kPrimary,
                      labelStyle: TextStyle(
                        color: selected ? Colors.white : Colors.black87,
                        fontWeight: FontWeight.bold,
                      ),
                      onSelected: (_) {
                        ClientHelpers.playClick();
                        setState(() {
                          _selectedType = it['type']!;
                          _selectedCategoryName = it['name']!;
                        });
                        _recalculateTrip();
                      },
                    );
                  }).toList(),
                );
              },
            ),

            const SizedBox(height: 14),

            // 3. اختيار المحافظة والزون الديناميكي من المدير
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedGov,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'المحافظة',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                    items: EgyptZones.governorates
                        .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedGov = v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance.collection('zones').snapshots(),
                    builder: (context, snap) {
                      final zones = (snap.data?.docs ?? [])
                          .map((d) => (d['name'] ?? '').toString())
                          .where((e) => e.isNotEmpty)
                          .toList();
                      return DropdownButtonFormField<String>(
                        value: zones.contains(_selectedZone) ? _selectedZone : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'المنطقة / الزون',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(),
                        ),
                        items: zones
                            .map((z) => DropdownMenuItem(value: z, child: Text(z)))
                            .toList(),
                        onChanged: (v) => setState(() => _selectedZone = v),
                      );
                    },
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // 4. دفتر العناوين المحفوظة
            if (_savedAddresses.isNotEmpty) ...[
              SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _savedAddresses.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final a = _savedAddresses[i];
                    return ActionChip(
                      avatar: const Icon(Icons.bookmark, size: 16, color: kPrimary),
                      label: Text(a['title'] ?? 'عنوان'),
                      onPressed: () {
                        final ll = LatLng(
                          (a['lat'] as num).toDouble(),
                          (a['lng'] as num).toDouble(),
                        );
                        setState(() {
                          if (_selectedType == 'ride' || _selectedType == 'banota') {
                            _pickupLatLng = ll;
                            _pickupAddrCtrl.text = a['address'] ?? '';
                          } else {
                            _dropoffLatLng = ll;
                            _dropoffAddrCtrl.text = a['address'] ?? '';
                          }
                        });
                        _recalculateTrip();
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
            ],

            // 5. حقول الانطلاق والتوقف والوصول + الخريطة
            TextField(
              controller: _pickupAddrCtrl,
              readOnly: true,
              onTap: _openFullMapPicker,
              decoration: InputDecoration(
                labelText: 'نقطة الانطلاق / الاستلام',
                prefixIcon: const Icon(Icons.my_location, color: Colors.green),
                suffixIcon: TextButton(
                  onPressed: _openFullMapPicker,
                  child: const Text('الخريطة'),
                ),
                filled: true,
                fillColor: Colors.white,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _stopAddrCtrl,
              readOnly: true,
              onTap: _pickStopOnMap,
              decoration: InputDecoration(
                labelText: 'نقطة توقف إضافية (اختياري)',
                prefixIcon: const Icon(Icons.pause_circle, color: Colors.orange),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_stopLatLng != null)
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.red),
                        onPressed: () {
                          setState(() {
                            _stopLatLng = null;
                            _stopAddrCtrl.clear();
                          });
                          _recalculateTrip();
                        },
                      ),
                    TextButton(
                      onPressed: _pickStopOnMap,
                      child: const Text('من الخريطة'),
                    ),
                  ],
                ),
                filled: true,
                fillColor: Colors.white,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _dropoffAddrCtrl,
              readOnly: true,
              onTap: _openFullMapPicker,
              decoration: InputDecoration(
                labelText: 'نقطة الوصول / التسليم',
                prefixIcon: const Icon(Icons.location_on, color: Colors.red),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.bookmark_add, color: kPrimary),
                      tooltip: 'حفظ العنوان',
                      onPressed: _saveCurrentAddressDialog,
                    ),
                    TextButton(
                      onPressed: _openFullMapPicker,
                      child: const Text('الخريطة'),
                    ),
                  ],
                ),
                filled: true,
                fillColor: Colors.white,
                border: const OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 12),

            // 6. تفاصيل الطلب + تصوير روشتة/أوردر + الإكرامية
            TextField(
              controller: _detailsCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'تفاصيل الطلب أو الملاحظات',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final img = await ImagePicker().pickImage(
                        source: ImageSource.camera,
                        imageQuality: 70,
                      );
                      if (img != null && mounted) {
                        setState(() => _orderPhoto = File(img.path));
                      }
                    },
                    icon: const Icon(Icons.camera_alt, color: kPrimary),
                    label: Text(
                      _orderPhoto == null ? 'تصوير روشتة / أوردر' : 'تم إرفاق الصورة ✓',
                      style: const TextStyle(color: kPrimary),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _tipCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'إكرامية (ج)',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            // 7. ملخص المسافة والتسعيرة الديناميكية من المدير
            if (_distanceKm > 0)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: kPrimary.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Text('المسافة: $_distanceKm كم', style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text('الوقت: $_durationMin د', style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(
                      'التوصيل: ${_deliveryFee.toInt()} ج',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: kPrimary,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 14),

            SizedBox(
              height: 52,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _isSubmitting ? null : _submitOrder,
                child: _isSubmitting
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text(
                        'تأكيد وإرسال الطلب الآن',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
