import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import '../utils/client_helpers.dart';
import '../utils/egypt_zones.dart';
import 'cart_screen.dart';
import 'map_picker_screen.dart';

class HomeOrderScreen extends StatefulWidget {
  const HomeOrderScreen({super.key});

  @override
  State<HomeOrderScreen> createState() => _HomeOrderScreenState();
}

class _HomeOrderScreenState extends State<HomeOrderScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();

  String _selectedCategory = 'مطاعم';
  String _selectedVehicleType = 'bike';
  String _detectedZone = '';
  String? _selectedStoreId;
  String? _selectedStoreName;

  List<Map<String, dynamic>> _savedAddresses = [];
  int _selectedAddressIndex = 0;

  LatLng _pickupLoc = const LatLng(30.0444, 31.2357);
  LatLng _dropoffLoc = const LatLng(30.0444, 31.2357);
  String _pickupAddress = 'نقطة الاستلام / الركوب';
  String _dropoffAddress = 'وجهة التسليم';

  double _distanceKm = 0.0;
  double _durationMinutes = 0.0;
  double _approvedPrice = 0.0;
  bool _isMapPicked = false;
  File? _attachedImage;

  static const Color _brandColor = Color(0xFF8E1C58);
  InputDecoration _dec(String label, IconData icon) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 12, color: Colors.black54),
        prefixIcon: Icon(icon, color: _brandColor, size: 19),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
      );

  final List<Map<String, dynamic>> _categories = [
    {'title': 'مطاعم', 'sub': 'اطلب طعامك', 'badge': 'متاح', 'icon': Icons.restaurant},
    {'title': 'سوبرماركت', 'sub': 'مقاضي البيت', 'badge': '', 'icon': Icons.shopping_cart},
    {'title': 'صيدليات', 'sub': 'أدوية وروشتات', 'badge': '', 'icon': Icons.local_pharmacy},
    {'title': 'اشحن أي حاجة', 'sub': 'طرد أو شحنة', 'badge': 'سريع', 'icon': Icons.local_shipping},
    {'title': 'وصلني مشوار', 'sub': 'موتوسيكل أو سيارة', 'badge': 'جديد', 'icon': Icons.directions_car},
  ];

  bool get _isRide => _selectedCategory == 'وصلني مشوار';

  @override
  void initState() {
    super.initState();
    _initSavedProfileAndAddresses();
    _autoDetectClientZoneSilently();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }

  void _resetRouteState() {
    _isMapPicked = false;
    _distanceKm = 0.0;
    _durationMinutes = 0.0;
    _approvedPrice = 0.0;
    _pickupAddress = _isRide ? 'نقطة الانطلاق' : 'نقطة الاستلام / المتجر';
    _dropoffAddress = _isRide ? 'نقطة الوصول' : 'وجهة التسليم';
  }

  Future<void> _initSavedProfileAndAddresses() async {
    final data = await ClientHelpers.loadClientProfile();
    if (!mounted) return;
    final rawList = data['addresses'] as List<dynamic>?;
    final parsedAddresses = <Map<String, dynamic>>[];

    if (rawList != null) {
      for (final item in rawList) {
        if (item is Map<String, dynamic>) {
          parsedAddresses.add(item);
        } else if (item is Map) {
          parsedAddresses.add(Map<String, dynamic>.from(item));
        }
      }
    }

    if (parsedAddresses.isEmpty && (data['address'] ?? '').toString().isNotEmpty) {
      parsedAddresses.add({
        'title': 'العنوان الأساسي',
        'street': (data['street'] ?? data['address'] ?? '').toString(),
        'building': (data['building'] ?? '').toString(),
        'floor': (data['floor'] ?? '').toString(),
        'apt': (data['apt'] ?? '').toString(),
        'landmark': (data['landmark'] ?? '').toString(),
        'fullAddress': (data['address'] ?? '').toString(),
      });
    }

    setState(() {
      _nameCtrl.text = (data['name'] ?? '').toString();
      _phoneCtrl.text = (data['phone'] ?? '').toString();
      _savedAddresses = parsedAddresses;
      if (_detectedZone.isEmpty && (data['zone'] ?? '').toString().isNotEmpty) {
        _detectedZone = data['zone'].toString();
      }
    });
  }

  Future<void> _autoDetectClientZoneSilently() async {
    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.whileInUse || perm == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.medium);
        final uri = Uri.https('api.bigdatacloud.net', '/data/reverse-geocode-client', {
          'latitude': '${pos.latitude}',
          'longitude': '${pos.longitude}',
          'localityLanguage': 'ar',
        });
        final res = await http.get(uri).timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final data = json.decode(res.body);
          final rawText = '${data['locality'] ?? ''} ${data['city'] ?? ''} ${data['principalSubdivision'] ?? ''}';
          final snap = await FirebaseFirestore.instance.collection('zones').get();
          final adminZones = snap.docs.map((d) => (d.data()['name'] ?? '').toString()).where((s) => s.isNotEmpty).toList();
          final allZones = EgyptZones.mergeWithAdminZones(adminZones);

          String matched = allZones.isNotEmpty ? allZones.first : 'القاهرة - مدينة نصر';
          for (final z in allZones) {
            final cleanZ = z.replaceAll('القاهرة - ', '').replaceAll('الجيزة - ', '').trim();
            if (rawText.contains(cleanZ) || cleanZ.split(' ').any((w) => w.length >= 3 && rawText.contains(w))) {
              matched = z;
              break;
            }
          }

          if (mounted) {
            setState(() {
              _pickupLoc = LatLng(pos.latitude, pos.longitude);
              _dropoffLoc = LatLng(pos.latitude, pos.longitude);
              _detectedZone = matched;
            });
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _showAddAddressDialog() async {
    final titleCtrl = TextEditingController(text: _savedAddresses.isEmpty ? 'المنزل' : '');
    final streetCtrl = TextEditingController();
    final buildingCtrl = TextEditingController();
    final floorCtrl = TextEditingController();
    final aptCtrl = TextEditingController();
    final landmarkCtrl = TextEditingController();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('إضافة عنوان جديد بالتفصيل', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: _brandColor)),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: titleCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('اسم العنوان (المنزل، العمل...)', Icons.label)),
                const SizedBox(height: 8),
                TextField(controller: streetCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('اسم الشارع الرئيسي / المنطقة', Icons.add_road)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: buildingCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('رقم العمارة', Icons.apartment))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: floorCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('الدور', Icons.stairs))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: aptCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('الشقة', Icons.door_front_door))),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(controller: landmarkCtrl, style: const TextStyle(color: Colors.black87), decoration: _dec('علامة مميزة بجوارك (مسجد، صيدلية...)', Icons.pin_drop)),
                const SizedBox(height: 16),
                                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _brandColor,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                     ),
                                child: const Text('حفظ العنوان', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),  
                  onPressed: () async {
                    if (streetCtrl.text.trim().isEmpty || buildingCtrl.text.trim().isEmpty) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(content: Text('يرجى إدخال اسم الشارع ورقم العمارة'), backgroundColor: Colors.red),
                      );
                      return;
                    }
                    final parts = <String>[
                      'شارع ${streetCtrl.text.trim()}',
                      'عمارة ${buildingCtrl.text.trim()}',
                      if (floorCtrl.text.trim().isNotEmpty) 'دور ${floorCtrl.text.trim()}',
                      if (aptCtrl.text.trim().isNotEmpty) 'شقة ${aptCtrl.text.trim()}',
                      if (landmarkCtrl.text.trim().isNotEmpty) 'بجوار ${landmarkCtrl.text.trim()}',
                    ];
                    final newAddr = {
                      'title': titleCtrl.text.trim().isEmpty ? 'عنوان' : titleCtrl.text.trim(),
                      'street': streetCtrl.text.trim(),
                      'building': buildingCtrl.text.trim(),
                      'floor': floorCtrl.text.trim(),
                      'apt': aptCtrl.text.trim(),
                      'landmark': landmarkCtrl.text.trim(),
                      'fullAddress': parts.join(' - '),
                    };
                    final updated = [..._savedAddresses, newAddr];
                    setState(() {
                      _savedAddresses = updated;
                      _selectedAddressIndex = updated.length - 1;
                    });
                    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
                    if (uid.isNotEmpty) {
                      await FirebaseFirestore.instance.collection('clients').doc(uid).set({
                        'addresses': updated,
                        'address': newAddr['fullAddress'],
                      }, SetOptions(merge: true));
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
  }

  Future<void> _openMap() async {
    await ClientHelpers.playSound();
    if (!mounted) return;
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          isRideCategory: _isRide,
          initialPickup: (_isMapPicked || _selectedStoreId != null) ? _pickupLoc : null,
          initialDropoff: _isMapPicked ? _dropoffLoc : null,
          initialVehicleType: _selectedVehicleType,
        ),
      ),
    );

    if (result != null && mounted) {
      setState(() {
        _pickupLoc = LatLng(result['pickupLat'], result['pickupLng']);
        _dropoffLoc = LatLng(result['dropLat'], result['dropLng']);
        _pickupAddress = result['pickupAddress'] ?? _pickupAddress;
        _dropoffAddress = result['dropAddress'] ?? _dropoffAddress;
        _distanceKm = ((result['distanceKm'] ?? 0.0) as num).toDouble();
        _durationMinutes = ((result['durationMinutes'] ?? 0.0) as num).toDouble();
        _approvedPrice = ((result['estimatedPrice'] ?? 0.0) as num).toDouble();
        if (_approvedPrice <= 0) {
          _approvedPrice = ClientHelpers.calculateDeliveryFee(
            distanceKm: _distanceKm,
            isRide: _isRide,
            vehicleType: _selectedVehicleType,
            durationMinutes: _durationMinutes,
          );
        }
        if (result['vehicleType'] != null) {
          _selectedVehicleType = result['vehicleType'].toString();
        }
        _isMapPicked = true;
      });
    }
  }

  void _goToCartScreen() {
    ClientHelpers.playSound();
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim().replaceAll(RegExp(r'[^0-9]'), '');

    if (name.isEmpty || phone.length < 10) {
      _showMsg('يرجى إدخال اسم العميل ورقم الموبايل في الأعلى أولاً', Colors.red);
      return;
    }
    if (_savedAddresses.isEmpty) {
      _showMsg('يرجى إضافة عنوان التوصيل بالتفصيل في الأعلى أولاً', Colors.red);
      return;
    }
    if (!_isMapPicked || _approvedPrice <= 0) {
      _showMsg('يرجى تحديد المسار واعتماد التسعيرة على الخريطة أولاً', Colors.red);
      return;
    }
    if (!_isRide && _distanceKm > 10.0) {
      _showMsg('عذراً، المسافة الإجمالية لطلبات داخل الزون لا تتعدى 10 كم', Colors.red);
      return;
    }
    if (!_isRide && _detailsCtrl.text.trim().isEmpty) {
      _showMsg('يرجى كتابة الأصناف أو تفاصيل الطلب أولاً', Colors.red);
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CartScreen(
          clientName: name,
          clientPhone: phone,
          selectedAddress: _savedAddresses[_selectedAddressIndex],
          detectedZone: _detectedZone,
          category: _selectedCategory,
          storeId: _selectedStoreId ?? '',
          storeName: _selectedStoreName ?? '',
          isRide: _isRide,
          vehicleType: _selectedVehicleType,
          pickupLoc: _pickupLoc,
          dropoffLoc: _dropoffLoc,
          pickupAddress: _pickupAddress,
          dropoffAddress: _dropoffAddress,
          distanceKm: _distanceKm,
          durationMinutes: _durationMinutes,
          approvedPrice: _approvedPrice,
          details: _detailsCtrl.text.trim(),
          attachedImage: _attachedImage,
        ),
      ),
    ).then((cleared) {
      if (cleared == true && mounted) {
        setState(() {
          _selectedStoreId = null;
          _selectedStoreName = null;
          _detailsCtrl.clear();
          _attachedImage = null;
          _resetRouteState();
        });
      }
    });
  }

  void _showMsg(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), backgroundColor: color));
  }

  bool _matchesCategory(String storeCat, String title) {
    final c = storeCat.trim().toLowerCase();
    if (title == 'مطاعم') return c.contains('مطعم') || c.contains('مطاعم') || c.contains('restaurant');
    if (title == 'سوبرماركت') return c.contains('سوبر') || c.contains('ماركت') || c.contains('supermarket');
    if (title == 'صيدليات') return c.contains('صيدل') || c.contains('pharmacy');
    return c == title.toLowerCase();
  }

  void _openCategoryStoresSheet(String categoryTitle) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('قائمة $categoryTitle المتاحة', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: _brandColor)),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance.collection('stores').snapshots(),
                    builder: (context, snapshot) {
                      final docs = (snapshot.data?.docs ?? []).where((doc) {
                        final d = doc.data() as Map<String, dynamic>;
                        final cat = (d['category'] ?? d['type'] ?? 'مطاعم').toString();
                        final zone = (d['zone'] ?? '').toString();
                        if (d['isActive'] == false) return false;
                        if (!_matchesCategory(cat, categoryTitle)) return false;
                        if (_detectedZone.isNotEmpty && zone.isNotEmpty && zone != _detectedZone) return false;
                        return true;
                      }).toList();

                      return ListView(
                        controller: scrollCtrl,
                        children: [
                          ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFFFF7F9),
                              child: Icon(Icons.add_location_alt, color: _brandColor),
                            ),
                            title: const Text('تحديد مكان آخر يدوياً على الخريطة', style: TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: const Text('اختر أي نقطة على الخريطة مباشرة'),
                            onTap: () {
                              Navigator.pop(ctx);
                              setState(() {
                                _selectedStoreId = null;
                                _selectedStoreName = null;
                                _resetRouteState();
                              });
                              _openMap();
                            },
                          ),
                          const Divider(),
                          if (docs.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Text('لا توجد متاجر مضافة من الإدارة في منطقتك حالياً. يمكنك التحديد من الخريطة أعلاه.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
                            )
                          else
                            ...docs.map((doc) {
                              final d = doc.data() as Map<String, dynamic>;
                              final name = (d['name'] ?? 'متجر').toString();
                              final address = (d['address'] ?? _detectedZone).toString();
                              final offerText = (d['offer'] ?? d['discountText'] ?? '').toString();
                              final lat = (d['lat'] ?? d['latitude']) as num?;
                              final lng = (d['lng'] ?? d['longitude']) as num?;
                              return Card(
                                elevation: 0.5,
                                margin: const EdgeInsets.only(bottom: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                child: ListTile(
                                  leading: const CircleAvatar(
                                    backgroundColor: Color(0xFFFFCEEC),
                                    child: Icon(Icons.storefront, color: _brandColor),
                                  ),
                                  title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                  subtitle: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(address),
                                      if (offerText.isNotEmpty)
                                        Text('🔥 $offerText', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12)),
                                    ],
                                  ),
                                  trailing: const Icon(Icons.arrow_forward_ios, size: 15, color: _brandColor),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    setState(() {
                                      _resetRouteState();
                                      _selectedStoreId = doc.id;
                                      _selectedStoreName = name;
                                      if (lat != null && lng != null) {
                                        _pickupLoc = LatLng(lat.toDouble(), lng.toDouble());
                                        _pickupAddress = name;
                                      }
                                    });
                                    _openMap();
                                  },
                                ),
                              );
                            }),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        title: const Text('أسماء المصطفى', style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 19)),
        actions: [
          IconButton(
            icon: Icon(ClientHelpers.isSoundEnabled ? Icons.volume_up : Icons.volume_off, color: _brandColor),
            onPressed: () async {
              await ClientHelpers.toggleSound();
              setState(() {});
            },
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance.collection('offers').where('isActive', isEqualTo: true).snapshots(),
                builder: (context, snap) {
                  final offers = snap.data?.docs ?? [];
                  if (offers.isEmpty) return const SizedBox.shrink();
                  return SizedBox(
                    height: 68,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: offers.length,
                      itemBuilder: (ctx, i) {
                        final o = offers[i].data() as Map<String, dynamic>;
                        final title = (o['title'] ?? 'عرض خاص').toString();
                        final desc = (o['description'] ?? o['code'] ?? '').toString();
                        return Container(
                          width: 250,
                          margin: const EdgeInsets.only(left: 8, bottom: 10),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [_brandColor, Color(0xFFC2185B)]),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.local_offer, color: Colors.white, size: 22),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                                    if (desc.isNotEmpty)
                                      Text(desc, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 11)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 5, offset: Offset(0, 2))],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('بيانات العميل وعناوين التوصيل', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _brandColor)),
                        TextButton.icon(
                          onPressed: _showAddAddressDialog,
                          icon: const Icon(Icons.add_location_alt, size: 18, color: _brandColor),
                          label: const Text('إضافة عنوان جديد', style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 12)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: _nameCtrl, style: const TextStyle(color: Colors.black87, fontSize: 13), decoration: _dec('اسم العميل', Icons.person))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, style: const TextStyle(color: Colors.black87, fontSize: 13), decoration: _dec('رقم الموبايل', Icons.phone))),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_savedAddresses.isEmpty)
                      InkWell(
                        onTap: _showAddAddressDialog,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFCEEC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: _brandColor),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_circle_outline, color: _brandColor, size: 20),
                              SizedBox(width: 8),
                              Text('اضغط هنا لتسجيل عنوانك بالتفصيل', style: TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 13)),
                            ],
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                        decoration: BoxDecoration(color: const Color(0xFFFFF7F9), borderRadius: BorderRadius.circular(12)),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            isExpanded: true,
                            value: _selectedAddressIndex < _savedAddresses.length ? _selectedAddressIndex : 0,
                            items: List.generate(_savedAddresses.length, (idx) {
                              final a = _savedAddresses[idx];
                              return DropdownMenuItem<int>(
                                value: idx,
                                child: Text(
                                  '${a['title']}: ${a['fullAddress']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.black87, fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                              );
                            }),
                            onChanged: (v) {
                              if (v != null) setState(() => _selectedAddressIndex = v);
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text('اختر القسم أو الخدمة', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.black87)),
              const SizedBox(height: 10),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _categories.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  childAspectRatio: 2.15,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemBuilder: (ctx, i) {
                  final cat = _categories[i];
                  final title = cat['title'].toString();
                  final badge = cat['badge'].toString();
                  final selected = _selectedCategory == title;
                  return GestureDetector(
                    onTap: () {
                      ClientHelpers.playSound();
                      setState(() {
                        _selectedCategory = title;
                        _selectedStoreId = null;
                        _selectedStoreName = null;
                        _resetRouteState();
                      });
                      if (title == 'مطاعم' || title == 'سوبرماركت' || title == 'صيدليات') {
                        _openCategoryStoresSheet(title);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: selected ? _brandColor : Colors.transparent, width: 1.8),
                        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 5, offset: Offset(0, 2))],
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (badge.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                    margin: const EdgeInsets.only(bottom: 3),
                                    decoration: BoxDecoration(color: _brandColor, borderRadius: BorderRadius.circular(6)),
                                    child: Text(badge, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
                                  ),
                                Text(title, style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 13)),
                                Text(cat['sub'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black54, fontSize: 10)),
                              ],
                            ),
                          ),
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(color: const Color(0xFFFFCEEC), borderRadius: BorderRadius.circular(12)),
                            child: Icon(cat['icon'], color: _brandColor, size: 24),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              if (_selectedStoreName != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xFFFFCEEC), borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      const Icon(Icons.storefront, color: _brandColor, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text('المتجر المختار: $_selectedStoreName', style: const TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 13))),
                      TextButton(onPressed: () => _openCategoryStoresSheet(_selectedCategory), child: const Text('تغيير', style: TextStyle(color: _brandColor))),
                    ],
                  ),
                ),
              ],
              if (_isRide) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _selectedVehicleType == 'bike' ? _brandColor : Colors.white,
                          foregroundColor: _selectedVehicleType == 'bike' ? Colors.white : Colors.black87,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => setState(() => _selectedVehicleType = 'bike'),
                        icon: const Icon(Icons.motorcycle),
                        label: const Text('موتوسيكل (من 35 ج)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _selectedVehicleType == 'car' ? _brandColor : Colors.white,
                          foregroundColor: _selectedVehicleType == 'car' ? Colors.white : Colors.black87,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => setState(() => _selectedVehicleType = 'car'),
                        icon: const Icon(Icons.directions_car),
                        label: const Text('سيارة (من 70 ج)'),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              InkWell(
                onTap: _openMap,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _isMapPicked ? Colors.green.shade50 : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _isMapPicked ? Colors.green : _brandColor, width: 1.8),
                  ),
                  child: Row(
                    children: [
                      Icon(_isMapPicked ? Icons.check_circle : Icons.map_outlined, color: _isMapPicked ? Colors.green : _brandColor, size: 30),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isMapPicked ? 'تم اعتماد المسار والتسعيرة (${_distanceKm.toStringAsFixed(1)} كم)' : 'تحديد نقطتي الانطلاق والوصول على الخريطة',
                              style: TextStyle(color: _isMapPicked ? Colors.green.shade900 : Colors.black87, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            if (_isMapPicked) ...[
                              const SizedBox(height: 4),
                              Text('من: $_pickupAddress', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black54, fontSize: 11)),
                              Text('إلى: $_dropoffAddress', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black54, fontSize: 11)),
                              const SizedBox(height: 4),
                              Text('التسعيرة المعتمدة: ${_approvedPrice.toStringAsFixed(0)} ج.م', style: const TextStyle(color: _brandColor, fontWeight: FontWeight.bold, fontSize: 15)),
                            ],
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward_ios, color: Colors.black45, size: 16),
                    ],
                  ),
               }, 
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _detailsCtrl,
                maxLines: 3,
                style: const TextStyle(color: Colors.black87),
                decoration: _dec(
                  _isRide
                      ? 'ملاحظات إضافية للكابتن...'
                      : (_selectedCategory == 'اشحن أي حاجة' ? 'اكتب وصف الشحنة / الطرد المطلوب توصيله...' : 'اكتب تفاصيل الطلب أو الأصناف المطلوبة...'),
                  Icons.edit_note,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: _brandColor, side: const BorderSide(color: _brandColor), padding: const EdgeInsets.symmetric(vertical: 12)),
                      onPressed: () => _pickImage(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt),
                      label: const Text('تصوير بالكاميرا'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: Colors.black87, side: BorderSide(color: Colors.grey.shade400), padding: const EdgeInsets.symmetric(vertical: 12)),
                      onPressed: () => _pickImage(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library),
                      label: const Text('من المعرض'),
                    ),
                  ),
                ],
              ),
              if (_attachedImage != null)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('✔ تم إرفاق صورة بنجاح', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12)),
                ),
              const SizedBox(height: 16),
              SizedBox(
                height: 54,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _brandColor,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _goToCartScreen,
                  icon: const Icon(Icons.shopping_cart_checkout, color: Colors.white),
                  label: Text(
                    _isMapPicked ? 'مراجعة السلة وإتمام الطلب (${_approvedPrice.toStringAsFixed(0)} ج.م)' : 'مراجعة السلة وإتمام الطلب',
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

