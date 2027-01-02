import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/client_helpers.dart';
import 'client_auth_screen.dart';
import 'client_chat_screen.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

class HomeOrderScreen extends StatefulWidget {
  final VoidCallback? onOrderSubmitted;
  const HomeOrderScreen({super.key, this.onOrderSubmitted});

  @override
  State<HomeOrderScreen> createState() => _HomeOrderScreenState();
}
   
class _HomeOrderScreenState extends State<HomeOrderScreen> {
  static const Color kPrimary = Color(0xFF880E4F);
  static const Color kAccent = Color(0xFFD81B60);

  int _tabIndex = 0;
  String _selectedType = 'normal';
  String _selectedCategoryName = 'مطاعم';
  String _vehicleType = 'bike';
  String _paymentMethod = 'cash';
  String _itemsBudgetRange = 'أقل من 150 ج';
  String _selectedStoreId = '';
  String _selectedStoreName = '';

  final _detailsCtrl = TextEditingController();
  final _pickupAddrCtrl = TextEditingController();
  final _dropoffAddrCtrl = TextEditingController();
  final _stopAddrCtrl = TextEditingController();
  final _tipCtrl = TextEditingController(text: '0');
  final _promoCtrl = TextEditingController();
  final _homeScrollCtrl = ScrollController();

  LatLng? _pickupLatLng;
  LatLng? _dropoffLatLng;
  LatLng? _stopLatLng;

  double _distanceKm = 0.0;
  int _durationMin = 0;
  double _deliveryFee = 0.0;
  double _discountAmount = 0.0;
  String _appliedPromo = '';

  bool _isSubmitting = false;
  bool _isLocating = false;

  // إعدادات المدير اللحظية (الذروة/المطر، الأقسام المقفولة، الإرشادات، الواتساب)
  bool _isSurgeActive = false;
  String _surgeReason = 'وقت الذروة';
  double _surgePercent = 0.0;
  List<String> _disabledCategories = [];
  List<String> _disabledVehicles = [];
  String _adminBroadcast = '';
  String _instructionsText = '1. حدد موقعك بدقة أو شاركه من خرائط جوجل.\n2. احتفظ بكود التسليم (PIN) لتسليمه للكابتن عند الاستلام.\n3. يمكنك إلغاء الطلب مجاناً خلال أول 5 دقائق.';
  String _aboutText = 'منصة أسماء المصطفى للتوصيل السريع والمشاوير الآمنة والشحن في جميع أنحاء جمهورية مصر العربية.';
  List<Map<String, dynamic>> _whatsappNumbers = [
    {'label': 'خدمة العملاء الرئيسية', 'phone': '01275232580'}
  ];

  String? _orderPhotoBase64;
  List<Map<String, dynamic>> _savedAddresses = [];
  bool _banotaVerified = false;
  String _clientId = '';
  String _clientName = '';
  String _clientPhone = '';
  int _clientPoints = 0;
  String _referralCode = '';

  Timer? _countdownTimer;
  StreamSubscription<QuerySnapshot>? _orderStatusSub;
  StreamSubscription? _shareSub;
  String _lastNotifiedStatus = '';
  StreamSubscription? _supportChatSub;
  StreamSubscription? _orderChatSub;
  String? _lastSupportMsgId;
  String? _lastOrderMsgId;
  String? _listeningOrderId;
  
  @override
  void initState() {
    super.initState();
    _initMasterConfigListener();
    _initClientAndLocation();
    _initIncomingShareListener();
    _cleanupExpiredPendingOrders();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _tabIndex == 1) setState(() {});
    });
    if (_clientPhone.isNotEmpty) {
      FirebaseFirestore.instance
          .collection('clients')
          .doc(_clientPhone)
          .snapshots()
          .listen((doc) async {
        if (!mounted) return;
        if (!doc.exists || (doc.data()?['isBlocked'] == true)) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove('client_phone');
          if (mounted) {
            Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
          }
        }
      });
    }
  }
  
  void _initChatNotifications() {
    if (_clientId.isEmpty) return;
    _supportChatSub?.cancel();
    _supportChatSub = FirebaseFirestore.instance
        .collection('support_chats/$_clientId/messages')
        .orderBy('createdAt', descending: true)
        .limit(1)
        .snapshots()
        .listen((snap) {
      if (snap.docs.isEmpty) return;
      final doc = snap.docs.first;
      if (_lastSupportMsgId == null) {
        _lastSupportMsgId = doc.id;
        return;
      }
      if (doc.id == _lastSupportMsgId) return;
      _lastSupportMsgId = doc.id;

      final data = doc.data();
      final sender = (data['sender'] ?? data['senderRole'] ?? '').toString();
    if (sender != 'client') {
      final txt = (data['text'] ?? '').toString();
      final body = txt.isEmpty ? 'أرسلت الإدارة صورة أو رسالة صوتية' : txt;
      ClientHelpers.showInstantNotification('📩 رسالة جديدة من الإدارة', body);
      _snack('📩 رسالة جديدة من الإدارة: $body');
    }
    });
  }

  void _watchActiveOrderChat(String orderId) {
    if (_listeningOrderId == orderId) return;
    _listeningOrderId = orderId;
    _lastOrderMsgId = null;
    _orderChatSub?.cancel();
    _orderChatSub = FirebaseFirestore.instance
        .collection('orders/$orderId/messages')
        .orderBy('createdAt', descending: true)
        .limit(1)
        .snapshots()
        .listen((snap) {
      if (snap.docs.isEmpty) return;
      final doc = snap.docs.first;
      if (_lastOrderMsgId == null) {
        _lastOrderMsgId = doc.id;
        return;
      }
      if (doc.id == _lastOrderMsgId) return;
      _lastOrderMsgId = doc.id;

      final data = doc.data();
      final sender = (data['sender'] ?? data['senderRole'] ?? '').toString();
    if (sender != 'client') {
      final txt = (data['text'] ?? '').toString();
      final body = txt.isEmpty ? 'أرسل الكابتن صورة أو رسالة صوتية' : txt;
      ClientHelpers.showInstantNotification('💬 رسالة من الكابتن', body);
      _snack('💬 رسالة من الكابتن: $body');
    }
    });
  }
  
  void _initMasterConfigListener() {
    FirebaseFirestore.instance.collection('app_config').doc('master').snapshots().listen((doc) {
      if (!doc.exists || !mounted) return;
      final cfg = doc.data()!;
      const int currentBuild = 1;
      final int minBuild = ((cfg['minClientVersion'] ?? cfg['clientMinBuild'] ?? 1) as num).toInt();
      final String updateUrl = (cfg['clientUpdateUrl'] ?? '').toString().trim();

      final rawWaList = cfg['supportWhatsappList'];
      final List<Map<String, dynamic>> parsedWa = [];
      if (rawWaList is List && rawWaList.isNotEmpty) {
        for (final item in rawWaList) {
          if (item is Map) {
            parsedWa.add({
              'label': (item['label'] ?? 'دعم أسماء المصطفى').toString(),
              'phone': (item['phone'] ?? '01275232580').toString(),
            });
          }
        }
      }
      if (parsedWa.isEmpty) {
        final singleWa = (cfg['supportWhatsapp'] ?? cfg['whatsappPhone'] ?? '01275232580').toString();
        parsedWa.add({'label': 'خدمة عملاء أسماء المصطفى', 'phone': singleWa.isEmpty ? '01275232580' : singleWa});
      }

      setState(() {
        _isSurgeActive = cfg['isSurgeActive'] == true;
        _surgeReason = (cfg['surgeReason'] ?? 'ذروة / وقت مزدحم').toString();
        _surgePercent = ((cfg['surgePercent'] ?? 0) as num).toDouble();

        final rawDisabledRaw = cfg['disabledServices'] ?? cfg['disabledMap'];
        final List<String> rawDisabled = [];
        if (rawDisabledRaw is List) {
          rawDisabled.addAll(rawDisabledRaw.map((e) => e.toString()));
        } else if (rawDisabledRaw is Map) {
          rawDisabledRaw.forEach((k, v) {
            if (v == true) rawDisabled.add(k.toString());
          });
        }

        final mappedDisabled = List<String>.from(cfg['disabledCategories'] ?? []);
        if (rawDisabled.contains('normal')) {
          mappedDisabled.addAll(['مطاعم', 'سوبرماركت', 'صيدليات', 'طلب مخصص']);
        }
        if (rawDisabled.contains('ride')) mappedDisabled.add('وصلني مشوار');
        if (rawDisabled.contains('banota')) mappedDisabled.add('مشوار بنوتة');
        if (rawDisabled.contains('shipping')) mappedDisabled.add('اشحن أي حاجة');
        _disabledCategories = mappedDisabled;
        _adminBroadcast = (cfg['adminBroadcast'] ?? '').toString();
        if ((cfg['instructionsText'] ?? '').toString().isNotEmpty) {
          _instructionsText = cfg['instructionsText'].toString();
        }
        if ((cfg['aboutText'] ?? '').toString().isNotEmpty) {
          _aboutText = cfg['aboutText'].toString();
        }
        _whatsappNumbers = parsedWa;
      });
      _recalculateTrip();
    });
  }
  
  /// استقبال المشاركة المباشرة من خرائط جوجل بدون خروج التطبيق
  void _initIncomingShareListener() {
    _shareSub = ReceiveSharingIntent.instance.getMediaStream().listen((files) {
      if (files.isNotEmpty) {
        _handleSharedGoogleMapsText(files.first.path);
      }
    }, onError: (_) {});

    ReceiveSharingIntent.instance.getInitialMedia().then((files) {
      if (files.isNotEmpty) {
        _handleSharedGoogleMapsText(files.first.path);
        ReceiveSharingIntent.instance.reset();
      }
    });
  }

  Future<void> _handleSharedGoogleMapsText(String sharedText) async {
    if (sharedText.trim().isEmpty || !mounted) return;
    final firstLine = sharedText.split('\n').first.trim();
    final parsed = await ClientHelpers.parseGoogleMapsLink(sharedText, fallbackPlaceName: firstLine);
    if (parsed == null || !mounted) {
      _snack('لم نتمكن من قراءة الإحداثيات من الرابط المشارك، جرب كتابة اسم المكان', isError: true);
      return;
    }
    final addr = await ClientHelpers.getAddressFromLatLng(parsed.latitude, parsed.longitude);
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تم استلام الموقع من خرائط جوجل', style: TextStyle(color: kPrimary)),
          content: Text('المكان: $addr\n\nتريد تعيينه كـ:'),
          actions: [
            TextButton(
              onPressed: () {
                _applyPickedPoint('pickup', parsed, addr);
                Navigator.pop(ctx);
                _snack('تم تعيينه كنقطة انطلاق / استلام');
              },
              child: const Text('نقطة انطلاق / استلام'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: kPrimary, foregroundColor: Colors.white),
              onPressed: () {
                _applyPickedPoint('dropoff', parsed, addr);
                Navigator.pop(ctx);
                _snack('تم تعيينه كنقطة وصول / تسليم');
              },
              child: const Text('نقطة وصول / تسليم'),
            ),
          ],
        ),
      ),
    );
  }
  Future<void> _cleanupExpiredPendingOrders() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cid = prefs.getString('client_id') ?? prefs.getString('client_phone') ?? '';
      if (cid.isEmpty) return;
      final snap = await FirebaseFirestore.instance
          .collection('orders')
          .where('clientId', isEqualTo: cid)
          .where('status', isEqualTo: 'pending')
          .get();
      final now = DateTime.now();
      for (final doc in snap.docs) {
        final ts = doc.data()['createdAt'] as Timestamp?;
        if (ts == null || now.difference(ts.toDate()).inMinutes >= 60) {
          await doc.reference.update({
            'status': 'cancelled',
            'cancelledBy': 'system_timeout',
            'hiddenByClient': true,
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _initClientAndLocation() async {
    final prefs = await SharedPreferences.getInstance();
    _clientId = prefs.getString('client_id') ?? prefs.getString('client_phone') ?? '';
    _clientName = prefs.getString('client_name') ?? 'عميل أسماء المصطفى';
    _clientPhone = prefs.getString('client_phone') ?? '';

    if (_clientId.isNotEmpty) {
      _initChatNotifications();
      _referralCode = 'ASM${_clientPhone.length >= 4 ? _clientPhone.substring(_clientPhone.length - 4) : _clientId}';
      FirebaseFirestore.instance.collection('clients').doc(_clientId).snapshots().listen((doc) {
        if (doc.exists && mounted) {
          final d = doc.data()!;
             setState(() {
            _clientName = (d['name'] ?? _clientName).toString();
            _clientPhone = (d['phone'] ?? _clientPhone).toString();
            _banotaVerified = d['banotaVerified'] == true;
            _clientPoints = ((d['points'] ?? 0) as num).toInt();
            _savedAddresses = List<Map<String, dynamic>>.from(d['savedAddresses'] ?? []);
          });
          if (d['isBlocked'] == true) {
            SharedPreferences.getInstance().then((p) => p.clear());
            if (mounted) {
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => const ClientAuthScreen()),
                (_) => false,
              );
            }
            return;
          }
        }
      });

      _orderStatusSub = FirebaseFirestore.instance
          .collection('orders')
          .where('clientId', isEqualTo: _clientId)
          .where('status', whereIn: ['accepted', 'arrived_store', 'in_progress', 'arrived_client', 'completed'])
          .snapshots()
          .listen((snap) {
        if (snap.docs.isEmpty) return;
        final o = snap.docs.first.data();
        final st = (o['status'] ?? '').toString();
        final key = '${snap.docs.first.id}_$st';
        if (st.isNotEmpty && _lastNotifiedStatus != key) {
          _lastNotifiedStatus = key;
          String msg = '';
          if (st == 'accepted') msg = 'تم قبول طلبك! الكابتن ${o['driverName'] ?? ''} في الطريق إليك.';
          if (st == 'arrived_store') msg = 'وصل الكابتن إلى المتجر/المطعم لاستلام طلبك.';
          if (st == 'in_progress') msg = 'الكابتن تحرك بالطلب وفي طريقه إليك الآن!';
          if (st == 'arrived_client') msg = 'الكابتن وصل عند بابك الآن! يرجى الاستلام.';
          if (st == 'completed') {
            msg = 'تم إتمام طلبك بنجاح! شكراً لاختيارك أسماء المصطفى.';
            if (mounted) _showRatingDialog(snap.docs.first.id, o);
          }
          if (msg.isNotEmpty) {
            ClientHelpers.showInstantNotification('تحديث طلبك - أسماء المصطفى', msg);
          }
        }
      });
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

        // التحقق من وجود تسعيرة خاصة للمتجر المختار أو القسم المختار من المدير
    double? customFreeKm;
    double? customBaseFare;
    double? customPerKm;
    if (_selectedStoreId.isNotEmpty) {
      final stDoc = await FirebaseFirestore.instance
          .collection('stores')
          .doc(_selectedStoreId)
          .get();
      final sm = stDoc.data() ?? {};
      if (sm['customBaseFare'] != null) {
        customFreeKm = (sm['customFreeKm'] as num?)?.toDouble();
        customBaseFare = (sm['customBaseFare'] as num?)?.toDouble();
        customPerKm = (sm['customPerKm'] as num?)?.toDouble();
      }
    }
    if (customBaseFare == null && _selectedCategoryName.isNotEmpty) {
      final catSnap = await FirebaseFirestore.instance
          .collection('custom_categories')
          .where('name', isEqualTo: _selectedCategoryName)
          .limit(1)
          .get();
      if (catSnap.docs.isNotEmpty) {
        final cm = catSnap.docs.first.data();
        if (cm['customBaseFare'] != null) {
          customFreeKm = (cm['customFreeKm'] as num?)?.toDouble();
          customBaseFare = (cm['customBaseFare'] as num?)?.toDouble();
          customPerKm = (cm['customPerKm'] as num?)?.toDouble();
        }
      }
    }

    if (customBaseFare != null) {
      final double fKm = customFreeKm ?? 3.0;
      final double pKm = customPerKm ?? 3.0;
      final double extra = dist > fKm ? (dist - fKm) : 0.0;
      fee = (customBaseFare + (extra * pKm)).ceilToDouble();
    } else if (_selectedType == 'ride' || _selectedType == 'banota') {
      final String pfx = _selectedType;
      final String vPfx = _vehicleType == 'car' ? 'Car' : 'Moto';
      final double base = ((cfg['${pfx}${vPfx}Base'] ?? cfg['${_vehicleType == 'car' ? 'carBaseFare' : 'rideBaseFare'}'] ?? (_vehicleType == 'car' ? 25 : 15)) as num).toDouble();
      final double perKm = ((cfg['${pfx}${vPfx}PerKm'] ?? cfg['${_vehicleType == 'car' ? 'carPerKm' : 'ridePerKm'}'] ?? (_vehicleType == 'car' ? 7 : 5)) as num).toDouble();
      final double perMin = ((cfg['${pfx}${vPfx}PerMin'] ?? cfg['${_vehicleType == 'car' ? 'carPerMin' : 'ridePerMin'}'] ?? (_vehicleType == 'car' ? 1.5 : 1)) as num).toDouble();
      final double minFare = ((cfg['${pfx}${vPfx}MinFare'] ?? cfg['${_vehicleType == 'car' ? 'carMinFare' : 'rideMinFare'}'] ?? (_vehicleType == 'car' ? 35 : 25)) as num).toDouble();
      final double calc = base + (dist * perKm) + (mins * perMin);
      fee = (calc < minFare ? minFare : calc).ceilToDouble();
    } else if (_selectedType == 'shipping') {
      if (_vehicleType == 'truck') {
        final double base = ((cfg['shipBase'] ?? cfg['truckBaseFare'] ?? 80) as num).toDouble();
        final double perKm = ((cfg['shipPerKm'] ?? cfg['truckPerKm'] ?? 12) as num).toDouble();
        fee = (base + (dist * perKm)).ceilToDouble();
      } else {
        final double base = ((cfg['shipBase'] ?? cfg['tricycleBaseFare'] ?? cfg['shippingBaseFare'] ?? 35) as num).toDouble();
        final double perKm = ((cfg['shipPerKm'] ?? cfg['tricyclePerKm'] ?? cfg['shippingPerKm'] ?? 7) as num).toDouble();
        fee = (base + (dist * perKm)).ceilToDouble();
      }
    } else {
      final double base = ((cfg['normalBase'] ?? cfg['normalBaseFare'] ?? cfg['baseFare'] ?? 20) as num).toDouble();
      final double freeKm = ((cfg['normalFreeKm'] ?? 3) as num).toDouble();
      final double perKm = ((cfg['normalPerKm'] ?? cfg['perKmRate'] ?? 3) as num).toDouble();
      final double extra = dist > freeKm ? (dist - freeKm) : 0.0;
      fee = (base + (extra * perKm)).ceilToDouble();
    }

    final String sPfx = (_selectedType == 'ride' || _selectedType == 'banota')
        ? _selectedType
        : (_selectedType == 'shipping' ? 'ship' : 'normal');
    final bool peakOn = cfg['${sPfx}PeakOn'] == true || _isSurgeActive;
    final double peakPct = ((cfg['${sPfx}PeakPct'] ?? _surgePercent) as num).toDouble();
    final bool rainOn = cfg['${sPfx}RainOn'] == true;
    final double rainPct = ((cfg['${sPfx}RainPct'] ?? 0) as num).toDouble();
    final double extraPct = (peakOn ? peakPct : 0) + (rainOn ? rainPct : 0);

    if (extraPct > 0) {
      fee = (fee * (1 + (extraPct / 100))).ceilToDouble();
    }
    
    // التحقق من وجود غرامة إلغاء سابقة غير مدفوعة وإضافتها للسعر
    double pendingPenalty = 0.0;
    try {
      final cancelledSnap = await FirebaseFirestore.instance
          .collection('orders')
          .where('clientId', isEqualTo: _clientId)
          .where('status', isEqualTo: 'cancelled')
          .get();
      for (final d in cancelledSnap.docs) {
        final data = d.data();
        final comp = ((data['compensationFee'] ?? 0) as num).toDouble();
        if (comp > 0 && data['feeCollected'] != true) {
          pendingPenalty += comp;
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _distanceKm = dist;
        _durationMin = mins;
        _deliveryFee = fee + pendingPenalty;
      });
    }
  }

  Future<void> _openCategoryStoresSheet(String categoryName) async {
    String searchQuery = '';
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.78,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                    child: Row(
                      children: [
                        const Icon(Icons.storefront, color: kPrimary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'متاجر ومطاعم ($categoryName)',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: kPrimary),
                          ),
                        ),
                        IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم المطعم أو المتجر أو الصيدلية...',
                        prefixIcon: const Icon(Icons.search, color: kPrimary),
                        isDense: true,
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (v) => setSheetState(() => searchQuery = v.trim()),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kPrimary,
                        side: const BorderSide(color: kPrimary),
                        minimumSize: const Size(double.infinity, 42),
                      ),
                      icon: const Icon(Icons.add_location_alt),
                      label: const Text('اطلب من أي مكان آخر خارج القائمة'),
                      onPressed: () {
                        setState(() {
                          _selectedStoreId = '';
                          _selectedStoreName = '';
                        });
                        Navigator.pop(ctx);
                        _homeScrollCtrl.animateTo(260, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
                      },
                    ),
                  ),
                  const Divider(),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('stores')
                          .where('isActive', isEqualTo: true)
                          .snapshots(),
                      builder: (context, snap) {
                        if (!snap.hasData) {
                          return const Center(child: CircularProgressIndicator(color: kPrimary));
                        }
                        final filtered = snap.data!.docs.where((d) {
                          final data = d.data() as Map<String, dynamic>;
                          final cat = (data['category'] ?? data['categoryName'] ?? '').toString();
                          final name = (data['name'] ?? data['storeName'] ?? '').toString();
                          final addr = (data['address'] ?? '').toString();

                          if (categoryName != 'الصدارة' && cat.isNotEmpty && cat != categoryName) {
                            return false;
                          }
                          if (categoryName == 'الصدارة' && data['isFeatured'] != true && cat != 'الصدارة') {
                            return false;
                          }
                          if (searchQuery.isNotEmpty) {
                            return name.contains(searchQuery) || addr.contains(searchQuery);
                          }
                          return true;
                        }).toList();

                        if (filtered.isEmpty) {
                          return const Center(
                            child: Text('لا توجد متاجر مطابقة لبحثك، اطلب من أي مكان بالزر أعلاه'),
                          );
                        }

                        return ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final doc = filtered[i];
                            final s = doc.data() as Map<String, dynamic>;
                            final String name = (s['name'] ?? s['storeName'] ?? 'متجر').toString();
                            final String addr = (s['address'] ?? '').toString();
                            final double rating = ((s['rating'] ?? 5.0) as num).toDouble();
                            final bool isOpen = s['isOpen'] != false;

                            return Card(
                              color: isOpen ? Colors.white : Colors.grey.shade200,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: isOpen ? kPrimary : Colors.grey,
                                  child: const Icon(Icons.storefront, color: Colors.white),
                                ),
                                title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text('$addr\n⭐ ${rating.toStringAsFixed(1)}', style: const TextStyle(fontSize: 11)),
                                isThreeLine: true,
                                trailing: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: isOpen ? kPrimary : Colors.grey,
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: !isOpen ? null : () async {
                                    setState(() {
                                      _selectedStoreId = doc.id;
                                      _selectedStoreName = name;
                                      if (addr.isNotEmpty) _pickupAddrCtrl.text = addr;
                                      if (s['lat'] != null && s['lng'] != null) {
                                        _pickupLatLng = LatLng(
                                          (s['lat'] as num).toDouble(),
                                          (s['lng'] as num).toDouble(),
                                        );
                                      }
                                    });
                                    Navigator.pop(ctx);
                                    _recalculateTrip();
                                    await _openStoreMenuPicker(doc.id, name);
                                    _homeScrollCtrl.animateTo(260, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
                                    _snack('تم اختيار ($name) كنقطة استلام');
                                  },
                                  child: Text(isOpen ? 'اختيار' : 'مغلق'),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

   Future<void> _openStoreMenuPicker(String storeId, String storeName) async {
    final snap = await FirebaseFirestore.instance
        .collection('stores')
        .doc(storeId)
        .collection('menu_items')
        .where('isAvailable', isEqualTo: true)
        .get();
    if (!mounted) return;
    if (snap.docs.isEmpty) {
      _snack('لا توجد أصناف مسجلة حالياً لهذا المتجر، اكتب طلبك يدوياً');
      return;
    }

    final Map<String, int> qtyMap = {};
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          double itemsTotal = 0;
          for (final d in snap.docs) {
            final q = qtyMap[d.id] ?? 0;
            if (q > 0) {
              final p = ((d.data()['price'] ?? 0) as num).toDouble();
              itemsTotal += p * q;
            }
          }

          return Directionality(
            textDirection: TextDirection.rtl,
            child: Container(
              height: MediaQuery.of(ctx).size.height * 0.72,
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Icon(Icons.storefront, color: kPrimary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'أصناف ومنيو: $storeName',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: kPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const Divider(),
                  Expanded(
                    child: ListView.separated(
                      itemCount: snap.docs.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final doc = snap.docs[i];
                        final item = doc.data();
                        final String nm = (item['name'] ?? '').toString();
                        final double pr = ((item['price'] ?? 0) as num).toDouble();
                        final String imgB64 = (item['imageBase64'] ?? '').toString();
                        final String imgUrl = (item['imageUrl'] ?? '').toString();
                        final int q = qtyMap[doc.id] ?? 0;

                        Widget itemLeading;
                        if (imgB64.isNotEmpty) {
                          itemLeading = ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.memory(
                              base64Decode(imgB64),
                              width: 56,
                              height: 56,
                              fit: BoxFit.cover,
                            ),
                          );
                        } else if (imgUrl.isNotEmpty) {
                          itemLeading = ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.network(
                              imgUrl,
                              width: 56,
                              height: 56,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const CircleAvatar(
                                backgroundColor: Color(0xFFFCE4EC),
                                child: Icon(Icons.shopping_bag, color: kPrimary),
                              ),
                            ),
                          );
                        } else {
                          itemLeading = const CircleAvatar(
                            backgroundColor: Color(0xFFFCE4EC),
                            child: Icon(Icons.shopping_bag, color: kPrimary),
                          );
                        }

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(vertical: 4),
                          leading: itemLeading,
                          title: Text(nm, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(
                            '$pr ج.م',
                            style: const TextStyle(color: kPrimary, fontWeight: FontWeight.bold),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (q > 0) ...[
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                                  onPressed: () => setSt(() => qtyMap[doc.id] = q - 1),
                                ),
                                Text('$q', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              ],
                              IconButton(
                                icon: const Icon(Icons.add_circle, color: kPrimary),
                                onPressed: () => setSt(() => qtyMap[doc.id] = q + 1),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
             const SizedBox(height: 10),
              SafeArea(
                top: false,
                child: SizedBox(   
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kPrimary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        final List<String> lines = [];
                        for (final d in snap.docs) {
                          final q = qtyMap[d.id] ?? 0;
                          if (q > 0) {
                            final nm = (d.data()['name'] ?? '').toString();
                            final pr = ((d.data()['price'] ?? 0) as num).toDouble();
                            lines.add('$q × $nm (${(pr * q).toInt()} ج)');
                          }
                        }
                        if (lines.isNotEmpty) {
                          final existing = _detailsCtrl.text.trim();
                          final summary = '${lines.join(' + ')}\nإجمالي الأصناف: ${itemsTotal.toInt()} ج';
                          setState(() {
                            _detailsCtrl.text = existing.isEmpty ? summary : '$existing\n$summary';
                          });
                        }
                        Navigator.pop(ctx);
                      },
                      child: Text(
                        itemsTotal > 0
                            ? 'تأكيد الأصناف (${itemsTotal.toInt()} ج.م)'
                            : 'تخطي وكتابة الطلب يدوياً',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ),
                 ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
  
            Future<void> _pickLocationDialog(String target) async {
        final LatLng fallbackCenter = _pickupLatLng ?? _dropoffLatLng ?? const LatLng(30.0444, 31.2357);
    LatLng center = target == 'pickup'
        ? (_pickupLatLng ?? fallbackCenter)
        : (target == 'stop'
            ? (_stopLatLng ?? fallbackCenter)
            : (_dropoffLatLng ?? fallbackCenter));

    final searchCtrl = TextEditingController();
    final mapCtrl = MapController();
    List<Map<String, dynamic>> searchResults = [];
    bool searching = false;
    String resolvedAddress = '';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => Directionality(
          textDirection: TextDirection.rtl,
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.85,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      const Icon(Icons.location_on, color: kPrimary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          target == 'pickup'
                              ? 'حرك الخريطة لتحديد نقطة الانطلاق'
                              : (target == 'stop'
                                  ? 'حرك الخريطة لتحديد نقطة التوقف'
                                  : 'حرك الخريطة لتحديد الوجهة'),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: searchCtrl,
                          decoration: InputDecoration(
                            hintText: 'ابحث باسم المكان أو الشارع أو المعلم...',
                            isDense: true,
                            prefixIcon: const Icon(Icons.search),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onSubmitted: (q) async {
                            if (q.trim().isEmpty) return;
                            setSt(() => searching = true);
                            try {
                              final uri = Uri.parse(
                          'https://openstreetmap.org{Uri.encodeComponent(q.trim())}&format=json&limit=1&countrycodes=eg');
                              final res = await http.get(uri, headers: {
                                'User-Agent': 'AsmaaClientApp/1.0'
                              });
                              if (res.statusCode == 200) {
                                final list = jsonDecode(res.body) as List;
                                setSt(() {
                                  searchResults = list
                                      .map((e) => {
                                            'name': e['display_name'] ?? '',
                                            'lat': double.tryParse(
                                                    e['lat'].toString()) ??
                                                30.0444,
                                            'lng': double.tryParse(
                                                    e['lon'].toString()) ??
                                                31.2357,
                                          })
                                      .toList();
                                });
                              }
                            } catch (_) {}
                            setSt(() => searching = false);
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        style: IconButton.styleFrom(
                          backgroundColor: kPrimary,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.my_location),
                        tooltip: 'موقعي الحالي',
                        onPressed: () async {
                          final pos =
                              await ClientHelpers.getCurrentPositionSafe();
                          if (pos != null) {
                            final pt = LatLng(pos.latitude, pos.longitude);
                            setSt(() {
                              center = pt;
                              resolvedAddress = 'موقعي الحالي (GPS)';
                            });
                            mapCtrl.move(pt, 16);
                          }
                        },
                      ),
                    ],
                  ),
                ),
                if (searching)
                  const Padding(
                    padding: EdgeInsets.all(6),
                    child: LinearProgressIndicator(color: kPrimary),
                  ),
                if (searchResults.isNotEmpty)
                  Container(
                    constraints: const BoxConstraints(maxHeight: 140),
                    margin:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: searchResults.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final item = searchResults[i];
                        return ListTile(
                          dense: true,
                          leading:
                              const Icon(Icons.place, color: kPrimary, size: 18),
                          title: Text(
                            item['name'],
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          onTap: () {
                            final pt = LatLng(item['lat'], item['lng']);
                            setSt(() {
                              center = pt;
                              resolvedAddress = item['name'];
                              searchResults = [];
                            });
                            mapCtrl.move(pt, 16);
                          },
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 6),
                Expanded(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      FlutterMap(
                    mapController: mapCtrl,
                    options: MapOptions(
                      initialCenter: center,
                      initialZoom: 15.5,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                      onPositionChanged: (pos, hasGesture) {
                        if (hasGesture && pos.center != null) {
                          center = pos.center!;
                          resolvedAddress = '';
                        }
                      },
                    ),
                    children: [
                      TileLayer(
                         urlTemplate:
                      'https://'
                      'server.arcgisonline'
                      '.com/ArcGIS/rest/services/'
                      'World_Street_Map/MapServer/tile/{z}/{y}/{x}',
                        userAgentPackageName: 'com.asmaa.client',
                      ),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.only(bottom: 36),
                        child: Icon(
                          Icons.location_pin,
                          size: 46,
                          color: Colors.red,
                        ),
                      ),
                    ],
                  ),
                ),
               SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kPrimary,
                            side: const BorderSide(color: kPrimary),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                icon: const Icon(Icons.map_outlined),
                label: const Text(
                  'فتح الموقع في خرائط جوجل',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                onPressed: () async {
                  final lat = center.latitude;
                  final lng = center.longitude;
                  final geoUri = Uri.parse('geo:$lat,$lng?q=$lat,$lng');
                  if (await canLaunchUrl(geoUri)) {
                    await launchUrl(geoUri);
                  } else {
                  final webUri = Uri.parse(
                        'https://google.com{center.latitude},${center.longitude}');
                    await launchUrl(
                      webUri,
                      mode: LaunchMode.externalApplication,
                    );
                  }
                },
              ),
            ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kPrimary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.check_circle),
                          label: const Text(
                            'تأكيد هذا الموقع',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                              onPressed: () async {
                     String finalAddr = resolvedAddress.trim();
                      if (finalAddr.isEmpty || finalAddr.contains('GPS')) {
                        finalAddr = await ClientHelpers.getAddressFromLatLng(
                          center.latitude,
                          center.longitude,
                        );
                      }
                      if (finalAddr.trim().isEmpty) {
                        finalAddr = 'موقع محدد (${center.latitude.toStringAsFixed(4)}, ${center.longitude.toStringAsFixed(4)})';
                      }
                                _applyPickedPoint(target, center, finalAddr);
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                            ),
                          ),
                        ],
                     ),
                   ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _applyPickedPoint(String target, LatLng ll, String addr) {
    setState(() {
      if (target == 'pickup') {
        _pickupLatLng = ll;
        _pickupAddrCtrl.text = addr;
      } else if (target == 'stop') {
        _stopLatLng = ll;
        _stopAddrCtrl.text = addr;
      } else {
        _dropoffLatLng = ll;
        _dropoffAddrCtrl.text = addr;
      }
    });
    _recalculateTrip();
  }

  void _resetOrderForm() {
    setState(() {
      _detailsCtrl.clear();
      _stopAddrCtrl.clear();
      _promoCtrl.clear();
      _tipCtrl.text = '0';
      _stopLatLng = null;
      _orderPhotoBase64 = null;
      _discountAmount = 0.0;
      _appliedPromo = '';
      _selectedStoreId = '';
      _selectedStoreName = '';
      _distanceKm = 0.0;
      _deliveryFee = 0.0;
    });
    _snack('تم إلغاء وتصفير بيانات الطلب');
  }
  Future<void> _showRatingDialog(String orderId, Map<String, dynamic> order) async {
    int driverStars = 5;
    int storeStars = 5;
    final noteCtrl = TextEditingController();
    final bool hasStore = (order['storeName'] ?? '').toString().isNotEmpty ||
        order['serviceType'] == 'normal';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تقييم الخدمة', style: TextStyle(color: kPrimary, fontWeight: FontWeight.bold)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('تقييم الكابتن (${order['driverName'] ?? 'المندوب'})'),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (i) {
                      return IconButton(
                        icon: Icon(
                          i < driverStars ? Icons.star : Icons.star_border,
                          color: Colors.amber,
                          size: 30,
                        ),
                        onPressed: () => setSt(() => driverStars = i + 1),
                      );
                    }),
                  ),
                  if (hasStore) ...[
                    const Divider(),
                    Text('تقييم المتجر / المطعم (${order['storeName'] ?? order['categoryName'] ?? ''})'),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(5, (i) {
                        return IconButton(
                          icon: Icon(
                            i < storeStars ? Icons.star : Icons.star_border,
                            color: Colors.amber,
                            size: 30,
                          ),
                          onPressed: () => setSt(() => storeStars = i + 1),
                        );
                      }),
                    ),
                  ],
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(hintText: 'اكتب رأيك أو ملاحظتك (اختياري)'),
                  ),
                ],
              ),
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: kPrimary, foregroundColor: Colors.white),
                onPressed: () async {
                  await FirebaseFirestore.instance.collection('orders').doc(orderId).update({
                    'driverRatingByClient': driverStars,
                    if (hasStore) 'storeRatingByClient': storeStars,
                    'clientRatingNote': noteCtrl.text.trim(),
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  _snack('شكراً لتقييمك!');
                },
                child: const Text('إرسال التقييم'),
              ),
            ],
          ),
        ),
      ),
    );
  }

    Future<void> _applyPromoCode() async {
    final code = _promoCtrl.text.trim().toUpperCase();
    if (code.isEmpty) return;

    // 1. البحث أولاً في كوبونات الخصم التي أنشأها المدير (promo_codes)
    final promoDoc = await FirebaseFirestore.instance
        .collection('promo_codes')
        .doc(code)
        .get();
    if (promoDoc.exists) {
      final d = promoDoc.data()!;
      final bool isAct = d['isActive'] != false;
      final int maxUses = ((d['maxUses'] ?? 100) as num).toInt();
      final int used = ((d['usedCount'] ?? 0) as num).toInt();
      if (!isAct || used >= maxUses) {
        _snack('هذا الكوبون منتهي الصلاحية أو غير نشط', isError: true);
        return;
      }
      final double rawVal = ((d['value'] ?? 0) as num).toDouble();
      final String pType = (d['type'] ?? 'fixed').toString();
      final double discount = pType == 'percent'
          ? (_deliveryFee * (rawVal / 100.0)).ceilToDouble()
          : rawVal;
      await promoDoc.reference.update({'usedCount': FieldValue.increment(1)});
      setState(() {
        _discountAmount = discount;
        _appliedPromo = code;
      });
      _snack('تم تطبيق كوبون ($code) بخصم ${discount.toInt()} جنيه 🎉');
      return;
    }

    // 2. البحث في العروض القديمة (offers) كخيار احتياطي
    final snap = await FirebaseFirestore.instance
        .collection('offers')
        .where('code', isEqualTo: code)
        .where('isActive', isEqualTo: true)
        .limit(1)
        .get();
    if (snap.docs.isEmpty) {
      _snack('كود الخصم غير صحيح أو منتهي الصلاحية', isError: true);
      return;
    }
    final d = snap.docs.first.data();
    final double val = ((d['discountAmount'] ?? 10) as num).toDouble();
    setState(() {
      _discountAmount = val;
      _appliedPromo = code;
    });
    _snack('تم تطبيق كود الخصم ($code) بقيمة ${val.toInt()} جنيه');
  }

  Future<void> _redeemPointsForDiscount() async {
    final cfgDoc = await FirebaseFirestore.instance.collection('app_config').doc('master').get();
    final cfg = cfgDoc.data() ?? {};
    final int minPts = ((cfg['minRedeemPoints'] ?? 100) as num).toInt();
    final double rewardEgp = ((cfg['pointsRewardAmount'] ?? 20) as num).toDouble();

    if (_clientPoints < minPts) {
      _snack('تحتاج إلى $minPts نقطة على الأقل للاستبدال (رصيدك $_clientPoints نقطة)', isError: true);
      return;
    }

    await FirebaseFirestore.instance.collection('clients').doc(_clientId).update({
      'points': FieldValue.increment(-minPts),
    });
    setState(() {
      _discountAmount += rewardEgp;
      _appliedPromo = 'POINTS_$minPts';
    });
    _snack('مبروك! تم استبدال $minPts نقطة بخصم ${rewardEgp.toInt()} جنيه!');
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
                if (_clientId.isNotEmpty) {
                  final newItem = {
                    'title': title,
                    'address': targetAddr,
                    'lat': targetLat.latitude,
                    'lng': targetLat.longitude,
                  };
                  await FirebaseFirestore.instance.collection('clients').doc(_clientId).update({
                    'savedAddresses': FieldValue.arrayUnion([newItem]),
                  });
                }
                if (ctx.mounted) Navigator.pop(ctx);
                _snack('تم حفظ العنوان في دفتر عناوينك');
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
          title: const Text('درع أمان مشوار بنوتة', style: TextStyle(color: kPrimary)),
          content: const Text(
            'رحلتك معزولة تماماً لكابتن بنوتة موثقة. يرجى تصوير البطاقة الشخصية لمرة واحدة فقط لتفعيل الخدمة بأمان كامل.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: kPrimary, foregroundColor: Colors.white),
              icon: const Icon(Icons.camera_alt),
              label: const Text('تصوير البطاقة'),
              onPressed: () async {
                final picked = await ImagePicker().pickImage(
                  source: ImageSource.camera,
                  imageQuality: 45,
                  maxWidth: 700,
                );
                if (picked != null && _clientId.isNotEmpty) {
                  final bytes = await File(picked.path).readAsBytes();
                  await FirebaseFirestore.instance.collection('clients').doc(_clientId).update({
                    'banotaIdBase64': base64Encode(bytes),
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
    if (_pickupAddrCtrl.text.trim().isEmpty || _dropoffAddrCtrl.text.trim().isEmpty) {
  _snack('يرجى كتابة أو تحديد نقطة الانطلاق ونقطة الوصول', isError: true);
  return;
}

    if (_selectedType == 'banota') {
      final ok = await _ensureBanotaIdVerified();
      if (!ok) return;
    }
    if (_selectedType == 'ride' || _selectedType == 'banota') {
      final activeRides = await FirebaseFirestore.instance
          .collection('orders')
          .where('clientId', isEqualTo: _clientId)
          .where('status', whereIn: ['pending', 'accepted', 'arrived_store', 'picked_up', 'in_progress', 'arrived_client'])
          .get();
      final hasActiveRide = activeRides.docs.any((d) {
        final t = (d.data()['serviceType'] ?? '').toString();
        return t == 'ride' || t == 'banota';
      });
      if (hasActiveRide) {
        _snack('لديك مشوار نشط بالفعل، يرجى إنهاؤه أو إلغاؤه قبل طلب مشوار جديد', isError: true);
        return;
      }
    }
    
    setState(() => _isSubmitting = true);
    await ClientHelpers.playClick();

    try {
    final double tip = double.tryParse(_tipCtrl.text.trim()) ?? 0.0;
    final bool needsPin = (_selectedType == 'ride' || _selectedType == 'banota');
    final String? deliveryPin = needsPin ? ClientHelpers.generatePin4() : null;

    double parsedItemsTotal = 0.0;
    final priceMatches = RegExp(r'\((\d+(?:\.\d+)?)\s*ج\.م\)').allMatches(_detailsCtrl.text);
    for (final m in priceMatches) {
      parsedItemsTotal += double.tryParse(m.group(1) ?? '0') ?? 0.0;
    }

    final double baseFee = (_deliveryFee <= 0 && (_pickupLatLng == null || _dropoffLatLng == null)) ? 40.0 : _deliveryFee;
    final double netFee = (baseFee - _discountAmount).clamp(0, 99999).toDouble();

    String targetDriverId = '';
    List<dynamic> storeAssignedDrivers = [];
    double storeCommissionAmount = 0.0;
    double storeVatAmount = 0.0;

    if (_selectedStoreId.isNotEmpty && !_selectedStoreId.startsWith('GEN_')) {
      final stDoc = await FirebaseFirestore.instance.collection('stores').doc(_selectedStoreId).get();
      if (stDoc.exists) {
        final st = stDoc.data()!;
        storeAssignedDrivers = (st['assignedDrivers'] as List?) ?? [];
        if (st['isB2B'] == true) {
          final cType = (st['commissionType'] ?? 'percent').toString();
          final cVal = ((st['commissionValue'] ?? 0) as num).toDouble();
          final vRate = ((st['vatRate'] ?? 14) as num).toDouble();
          final double commissionBase = parsedItemsTotal > 0 ? parsedItemsTotal : netFee;
          storeCommissionAmount = cType == 'percent' ? (commissionBase * (cVal / 100.0)) : cVal;
          storeVatAmount = storeCommissionAmount * (vRate / 100.0);
        }
      }
    }

     final String targetSpecialty = _selectedType == 'banota'
          ? 'banota'
          : (_selectedType == 'shipping'
              ? 'shipping'
              : (_selectedType == 'ride' ? 'ride' : 'normal'));

      final drvSnap = await FirebaseFirestore.instance
          .collection('drivers')
          .where('isOnline', isEqualTo: true)
          .where('isApproved', isEqualTo: true)
          .get();

      double bestDist = double.infinity;
      for (final d in drvSnap.docs) {
        final dd = d.data();
        final bool isB2BOnly = dd['isB2BOnly'] == true;
        final bool isThisStoreDriver = storeAssignedDrivers.contains(d.id);

        if (storeAssignedDrivers.isNotEmpty) {
          if (!isThisStoreDriver) continue;
        } else {
          if (isB2BOnly) continue;
          final spec = (dd['specialty'] ?? 'normal').toString();
          if (spec != targetSpecialty && spec != 'all') continue;
        }

        final dLat = (dd['lat'] as num?)?.toDouble();
        final dLng = (dd['lng'] as num?)?.toDouble();
        if (dLat == null || dLng == null) continue;

        final distFromPickup = _pickupLatLng != null ? Geolocator.distanceBetween(_pickupLatLng!.latitude, _pickupLatLng!.longitude, dLat, dLng) : 0.0;
        final distFromDropoff = _dropoffLatLng != null ? Geolocator.distanceBetween(_dropoffLatLng!.latitude, _dropoffLatLng!.longitude, dLat, dLng) : 0.0;
        final dist = distFromPickup < distFromDropoff ? distFromPickup : distFromDropoff;

        if (dist < bestDist) {
          bestDist = dist;
          targetDriverId = d.id;
        }
      }

      await FirebaseFirestore.instance.collection('orders').add({
        'clientId': _clientId,
        'clientName': _clientName,
        'clientPhone': _clientPhone,
        'serviceType': _selectedType,
        'categoryName': _selectedStoreName.isNotEmpty ? _selectedStoreName : _selectedCategoryName,
        'vehicleType': _vehicleType,
        'paymentMethod': _paymentMethod,
        'itemsBudgetRange': _selectedType == 'normal' ? _itemsBudgetRange : '',
        'isSurgeOrder': _isSurgeActive,
        'surgeReason': _isSurgeActive ? _surgeReason : '',
        'storeId': _selectedStoreId,
        'storeName': _selectedStoreName,
        'isStoreOrder': _selectedStoreId.isNotEmpty && !_selectedStoreId.startsWith('GEN_'),
        'storeStatus': (_selectedStoreId.isNotEmpty && !_selectedStoreId.startsWith('GEN_')) ? 'preparing' : 'ready',
        'isDedicatedB2B': _selectedStoreId.isNotEmpty && !_selectedStoreId.startsWith('GEN_'),
        'requiredGender': _selectedType == 'banota' ? 'female' : 'any',
        'details': _detailsCtrl.text.trim(),
        'pickupAddress': _pickupAddrCtrl.text.trim(),
        'pickupLat': _pickupLatLng?.latitude,
        'pickupLng': _pickupLatLng?.longitude,
        'dropoffAddress': _dropoffAddrCtrl.text.trim(),
        'dropoffLat': _dropoffLatLng?.latitude,
        'dropoffLng': _dropoffLatLng?.longitude,
        'stopAddress': _stopAddrCtrl.text.trim(),
        'stopLat': _stopLatLng?.latitude,
        'stopLng': _stopLatLng?.longitude,
        'distanceKm': _distanceKm,
        'durationMinutes': _durationMin,
        'deliveryFee': netFee,
        'itemsTotal': parsedItemsTotal,
        'discountAmount': _discountAmount,
        'promoCode': _appliedPromo,
        'tip': tip,
        'totalPrice': parsedItemsTotal + netFee + tip,
        'deliveryPin': deliveryPin,
        'orderPhotoBase64': _orderPhotoBase64,
        'hiddenByClient': false,
        'status': 'pending',
        'targetDriverId': targetDriverId,
        'assignedDrivers': storeAssignedDrivers,
        'storeCommissionAmount': storeCommissionAmount,
        'storeVatAmount': storeVatAmount,
        'zone': _pickupAddrCtrl.text.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      // تصفير أي غرامات إلغاء سابقة بعد إضافتها على هذا الطلب
      final oldCancelled = await FirebaseFirestore.instance
          .collection('orders')
          .where('clientId', isEqualTo: _clientId)
          .where('status', isEqualTo: 'cancelled')
          .get();
      for (final d in oldCancelled.docs) {
        final comp = ((d.data()['compensationFee'] ?? 0) as num).toDouble();
        if (comp > 0 && d.data()['feeCollected'] != true) {
          await d.reference.update({'feeCollected': true});
        }
      }
    
      await ClientHelpers.playAlert();
      _resetOrderForm();
      setState(() => _tabIndex = 1);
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
    _countdownTimer?.cancel();
    _orderStatusSub?.cancel();
    _shareSub?.cancel();
    _supportChatSub?.cancel();
    _orderChatSub?.cancel();
    _homeScrollCtrl.dispose();
    _detailsCtrl.dispose();
    _pickupAddrCtrl.dispose();
    _dropoffAddrCtrl.dispose();
    _stopAddrCtrl.dispose();
    _tipCtrl.dispose();
    _promoCtrl.dispose();
    super.dispose();
  }

    @override
  Widget build(BuildContext context) {
    final pages = [
      _buildHomeTab(),
      _buildCartAndActiveTab(),
      _buildOrdersHistoryTab(),
      _buildAccountAndOffersTab(),
    ];

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('app_config').doc('general').snapshots(),
      builder: (context, cfgSnap) {
        final cfgData = cfgSnap.data?.data() as Map<String, dynamic>? ?? {};
        final isMaintenance = cfgData['maintenanceMode'] == true;

        if (isMaintenance) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              backgroundColor: const Color(0xFFFFF8FA),
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: const [
                      Icon(Icons.engineering_rounded, size: 80, color: kPrimary),
                      SizedBox(height: 16),
                      Text(
                        'جاري تحديث النظام لتحسين الخدمة',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: kPrimary),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'نعمل حالياً على إضافة تحسينات جديدة لتجربة أسرع، سنعود للعمل خلال دقائق قليلة.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: const Color(0xFFFFF8FA),
            body: AsmaaAnimatedWatermark(
          child: SafeArea(child: pages[_tabIndex]),
        ),
            bottomNavigationBar: SafeArea(
              child: BottomNavigationBar(
                currentIndex: _tabIndex,
                onTap: (i) {
                  ClientHelpers.playClick();
                  setState(() => _tabIndex = i);
                },
                type: BottomNavigationBarType.fixed,
                selectedItemColor: kPrimary,
                unselectedItemColor: Colors.grey.shade600,
                selectedFontSize: 12,
                unselectedFontSize: 11,
                items: const [
                  BottomNavigationBarItem(icon: Icon(Icons.home_rounded), label: 'الرئيسية'),
                  BottomNavigationBarItem(icon: Icon(Icons.shopping_bag_rounded), label: 'السلة والمتابعة'),
                  BottomNavigationBarItem(icon: Icon(Icons.receipt_long_rounded), label: 'طلباتي'),
                  BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'حسابي'),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ==================== التبويب 1: الرئيسية ====================
  Widget _buildHomeTab() {
    final bool isRideOrBanota = _selectedType == 'ride' || _selectedType == 'banota';
    final bool isShipping = _selectedType == 'shipping';
    final bool isOpenZone = isRideOrBanota || isShipping;
    final String currentAddr = isRideOrBanota ? _pickupAddrCtrl.text : _dropoffAddrCtrl.text;
        final baseCategories = <Map<String, dynamic>>[
      {'type': 'ride', 'name': 'وصلني مشوار', 'sub': 'أسرع مشوار', 'icon': Icons.two_wheeler, 'color': Colors.blue},
      {'type': 'banota', 'name': 'مشوار بنوتة', 'sub': 'كابتن بنوتة فقط', 'icon': Icons.woman_2, 'color': kAccent},
      {'type': 'shipping', 'name': 'اشحن أي حاجة', 'sub': 'تروسيكل / نقل', 'icon': Icons.local_shipping, 'color': Colors.indigo},
      {'type': 'normal', 'name': 'مطاعم', 'sub': 'اطلب طعامك', 'icon': Icons.restaurant, 'color': Colors.orange},
      {'type': 'normal', 'name': 'صيدليات', 'sub': 'أدوية وروشتات', 'icon': Icons.local_pharmacy, 'color': Colors.teal},
      {'type': 'normal', 'name': 'سوبرماركت', 'sub': 'مقاضي البيت', 'icon': Icons.shopping_cart, 'color': Colors.green},
      {'type': 'normal', 'name': 'حلويات', 'sub': 'شرقي وغربي', 'icon': Icons.cake, 'color': Colors.pink},
          
  ];
    
    return RefreshIndicator(
      color: kPrimary,
      onRefresh: () async {
        await _detectMyCurrentLocation();
        await _cleanupExpiredPendingOrders();
      },
      child: ListView(
        controller: _homeScrollCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
        children: [
          // إعلان الإدارة المتحرك (لو المدير كاتب رسالة)
          if (_adminBroadcast.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.amber.shade100,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.shade400),
              ),
              child: Row(
                children: [
                  const Icon(Icons.campaign, color: kPrimary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _adminBroadcast,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: kPrimary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          StreamBuilder<DocumentSnapshot>(
            stream: FirebaseFirestore.instance.collection('app_config').doc('promo_banner').snapshots(),
            builder: (context, promoSnap) {
              final p = promoSnap.data?.data() as Map<String, dynamic>? ?? {};
              if (p['isActive'] != true) return const SizedBox.shrink();
              final targetZone = (p['targetZone'] ?? 'الكل').toString().trim();
              final myZone = _pickupAddrCtrl.text + _dropoffAddrCtrl.text;
              if (targetZone != 'الكل' && !myZone.contains(targetZone)) {
                return const SizedBox.shrink();
              }
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.deepOrange.shade50,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.deepOrange.shade400),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.local_fire_department, color: Colors.deepOrange, size: 28),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p['title']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.deepOrange)),
                          Text(p['message']?.toString() ?? '', style: const TextStyle(fontSize: 12, color: Colors.black87)),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          // شريط عنوان التوصيل التلقائي
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [kPrimary, kAccent]),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(Icons.location_on, color: Colors.white, size: 26),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isRideOrBanota ? 'موقع الانطلاق الحالي' : 'التوصيل إلى موقعك الحالي',
                        style: const TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                      Text(
                        currentAddr.isEmpty ? 'جاري تحديد موقعك تلقائياً...' : currentAddr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: _isLocating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location, color: Colors.white),
                  onPressed: _isLocating ? null : _detectMyCurrentLocation,
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // شريط عروض المتاجر الحية في الواجهة الرئيسية
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('store_offers')
                .where('isActive', isEqualTo: true)
                .snapshots(),
            builder: (context, stOffSnap) {
              final now = DateTime.now();
              final validOffers = (stOffSnap.data?.docs ?? []).where((d) {
                final m = d.data() as Map<String, dynamic>;
                final exp = m['expiresAt'] as Timestamp?;
                return exp == null || exp.toDate().isAfter(now);
              }).toList();

              if (validOffers.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Text(
                      '🔥 عروض المتاجر اليوم (اضغط للطلب فوراً):',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: kPrimary),
                    ),
                  ),
                  SizedBox(
                    height: 92,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: validOffers.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        final off = validOffers[i].data() as Map<String, dynamic>;
                        final b64 = (off['imageBase64'] ?? '').toString();
                        final offPrice = ((off['offerPrice'] ?? 0) as num).toInt();
                        final origPrice = ((off['originalPrice'] ?? 0) as num).toInt();
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            setState(() {
                              _selectedType = 'normal';
                              _selectedStoreId = (off['storeId'] ?? '').toString();
                              _selectedStoreName = (off['storeName'] ?? '').toString();
                              if ((off['storeAddress'] ?? '').toString().isNotEmpty) {
                                _pickupAddrCtrl.text = off['storeAddress'].toString();
                              }
                              if (off['storeLat'] != null && off['storeLng'] != null) {
                                _pickupLatLng = LatLng(
                                  (off['storeLat'] as num).toDouble(),
                                  (off['storeLng'] as num).toDouble(),
                                );
                              }
                              final cur = _detailsCtrl.text.trim();
                              final line = '1 × عرض ${off['title']} ($offPrice ج.م)';
                              _detailsCtrl.text = cur.isEmpty ? line : '$cur\n$line';
                            });
                            _recalculateTrip();
                            _homeScrollCtrl.animateTo(260, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
                            _snack('تم إضافة العرض لطلبك من (${off['storeName']}) ✅');
                          },
                          child: Container(
                            width: 265,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.deepOrange.shade300, width: 1.5),
                              boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 3)],
                            ),
                            child: Row(
                              children: [
                                if (b64.isNotEmpty)
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.memory(base64Decode(b64), width: 68, height: 74, fit: BoxFit.cover),
                                  )
                                else
                                  Container(
                                    width: 68,
                                    height: 74,
                                    decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(10)),
                                    child: const Icon(Icons.local_fire_department, color: Colors.deepOrange, size: 32),
                                  ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        (off['title'] ?? '').toString(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: kPrimary),
                                      ),
                                      Text(
                                        (off['storeName'] ?? '').toString(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11, color: Colors.black54),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$offPrice ج.م بدلاً من $origPrice ج',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Colors.red),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              );
            },
          ),

          const SizedBox(height: 12),

          // شبكة الأقسام (تحترم قفل أي قسم من تطبيق المدير لحظياً)
              StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('custom_categories').where('isActive', isEqualTo: true).snapshots(),
      builder: (context, snap) {
        final activeBase = baseCategories.where((c) => !_disabledCategories.contains(c['name'])).toList();
        final baseNames = activeBase.map((e) => e['name']).toSet();
        IconData mapIcon(String? k) {
          switch (k) {
            case 'restaurant': return Icons.restaurant;
            case 'drinks': return Icons.local_cafe;
            case 'sweets': return Icons.cake;
            case 'supermarket': return Icons.shopping_cart;
            case 'pharmacy': return Icons.local_pharmacy;
            case 'butcher': return Icons.kebab_dining;
            case 'vegetables': return Icons.eco;
            case 'electronics': return Icons.devices;
            case 'clothes': return Icons.checkroom;
            case 'gifts': return Icons.card_giftcard;
            default: return Icons.storefront;
          }
        }
        Color mapColor(String? k) {
          switch (k) {
            case 'restaurant': return Colors.deepOrange;
            case 'drinks': return Colors.brown;
            case 'sweets': return Colors.pink;
            case 'supermarket': return Colors.green;
            case 'pharmacy': return Colors.teal;
            case 'butcher': return Colors.red;
            case 'vegetables': return Colors.lightGreen;
            case 'electronics': return Colors.indigo;
            case 'clothes': return Colors.purple;
            case 'gifts': return Colors.amber;
            default: return kPrimary;
          }
        }
              final extraCats = (snap.data?.docs ?? [])
            .where((d) {
  final data = d.data() as Map<String, dynamic>;
  final nm = (data['name'] ?? '').toString();
  final low = nm.toLowerCase();
  return nm.isNotEmpty && !nm.contains('الصدارة') && !nm.contains('صدارة') && !low.contains('sadara') && !baseNames.contains(nm) && !_disabledCategories.contains(nm);
})
            .map((d) {
              final data = d.data() as Map<String, dynamic>;
              final ik = data['iconKey']?.toString();
              return {
                'type': 'normal',
                'name': (data['name'] ?? '').toString(),
                'sub': (data['storeId'] ?? '').toString().isNotEmpty ? 'متجر شريك' : 'توصيل سريع',
                'icon': mapIcon(ik),
                'color': mapColor(ik),
                'storeId': (data['storeId'] ?? '').toString(),
              };
            })
            .toList();

        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('stores')
              .where('isActive', isEqualTo: true)
              .snapshots(),
          builder: (context, storesSnap) {
            final existingCatNames = {...baseNames, ...extraCats.map((e) => e['name'])};
            final b2bStoreCats = (storesSnap.data?.docs ?? [])
                .where((sd) {
                  final s = sd.data() as Map<String, dynamic>;
                  final sName = (s['name'] ?? s['storeName'] ?? '').toString();
                  final sCat = (s['category'] ?? '').toString();
                 const standardCats = ['مطاعم', 'صيدليات', 'سوبرماركت', 'حلويات', 'اشحن أي حاجة'];
                    final lowS = sName.toLowerCase();
return sName.isNotEmpty &&
    !sName.contains('الصدارة') &&
    !sName.contains('صدارة') &&
    !lowS.contains('sadara') &&
    !standardCats.contains(sCat) &&
    !existingCatNames.contains(sName);
                    })
                  .map((sd) {
                  final s = sd.data() as Map<String, dynamic>;
                  final sName = (s['name'] ?? s['storeName'] ?? 'متجر').toString();
                  return {
                    'type': 'normal',
                    'name': sName,
                    'sub': 'متجر شريك',
                    'icon': Icons.storefront,
                    'color': kPrimary,
                    'storeId': sd.id,
                  };
                })
                .toList();

            final allCats = [...activeBase, ...extraCats, ...b2bStoreCats];
            final bool isSadaraSelected = _selectedCategoryName == 'الصدارة للأدوات المنزلية';
            
               void showProductsSheet(String storeIdOrPhone, String title, String tier) {
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                  ),
                  builder: (ctx) => Directionality(
                    textDirection: TextDirection.rtl,
                    child: SizedBox(
                      height: MediaQuery.of(context).size.height * 0.78,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(14),
                            child: Text(title,
                                style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: kPrimary)),
                          ),
                          Expanded(
                            child: FutureBuilder<QuerySnapshot>(
                              future: FirebaseFirestore.instance
                                  .collection('stores')
                                  .where('phone', isEqualTo: storeIdOrPhone)
                                  .limit(1)
                                  .get(),
                              builder: (context, storeLookup) {
                                if (storeLookup.connectionState == ConnectionState.waiting) {
                                  return const Center(child: CircularProgressIndicator());
                                }
                                final resolvedStoreId = (storeLookup.data?.docs.isNotEmpty ?? false)
                                    ? storeLookup.data!.docs.first.id
                                    : storeIdOrPhone;
                                return StreamBuilder<QuerySnapshot>(
                                  stream: tier == 'all'
                                      ? FirebaseFirestore.instance
                                          .collection('stores')
                                          .doc(resolvedStoreId)
                                          .collection('menu_items')
                                          .snapshots()
                                      : FirebaseFirestore.instance
                                          .collection('stores')
                                          .doc(resolvedStoreId)
                                          .collection('menu_items')
                                          .where('tier', isEqualTo: tier)
                                          .snapshots(),
                              builder: (context, snap) {
                                final docs = snap.data?.docs ?? [];
                                if (docs.isEmpty) {
                                  return const Center(
                                      child: Text(
                                          'لا توجد أصناف مضافة في هذا القسم بعد'));
                                }
                               final Map<String, int> qtyMap = {};
return StatefulBuilder(
  builder: (context, setSheetState) {
    return GridView.builder( 
                                  padding:
                                      const EdgeInsets.fromLTRB(12, 12, 12, 42),
                                  gridDelegate:
                                      const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    mainAxisSpacing: 10,
                                    crossAxisSpacing: 10,
                                    childAspectRatio: 0.62,
                                  ),
                                  itemCount: docs.length,
                                  itemBuilder: (_, i) {
                                    final m = docs[i].data()
                                        as Map<String, dynamic>;
                                    final b64 =
                                        (m['imageBase64'] ?? '').toString();
                                    final name = (m['name'] ?? '').toString();
                                    final price = (m['price'] ?? 0).toString();
                                    final offerPrice =
                                        (m['offerPrice'] ?? '').toString();
                                    final hasOffer = offerPrice.isNotEmpty &&
                                        (double.tryParse(offerPrice) ?? 0) > 0;
                                    final finalPrice =
                                        hasOffer ? offerPrice : price;
                                    return Card(
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14)),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(
                                            child: GestureDetector(
                                              onTap: b64.isEmpty
                                                  ? null
                                                  : () {
                                                      showDialog(
                                                        context: context,
                                                        builder: (_) => Dialog(
                                                          child:
                                                              InteractiveViewer(
                                                            child: Image.memory(
                                                              base64Decode(b64),
                                                              fit: BoxFit
                                                                  .contain,
                                                            ),
                                                          ),
                                                        ),
                                                      );
                                                    },
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  b64.isNotEmpty
                                                      ? ClipRRect(
                                                          borderRadius:
                                                              const BorderRadius
                                                                  .vertical(
                                                                  top: Radius
                                                                      .circular(
                                                                          14)),
                                                          child: Image.memory(
                                                              base64Decode(b64),
                                                              fit:
                                                                  BoxFit.cover),
                                                        )
                                                      : const Icon(
                                                          Icons.shopping_bag,
                                                          size: 48,
                                                          color: Colors.grey),
                                                  if (hasOffer)
                                                    Positioned(
                                                      top: 6,
                                                      right: 6,
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 6,
                                                                vertical: 2),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: Colors.red,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(6),
                                                        ),
                                                        child: const Text(
                                                          'عرض 🔥',
                                                          style: TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontSize: 10,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold),
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.all(6),
                                            child: Column(
                                              children: [
                                                Text(name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12.5)),
                                                if (hasOffer)
                                                  Text(
                                                    '$offerPrice ج.م (بدلاً من $price)',
                                                    style: const TextStyle(
                                                        color: Colors.red,
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.bold),
                                                  )
                                                else
                                                  Text('$price ج.م',
                                                      style: const TextStyle(
                                                          color: kPrimary,
                                                          fontSize: 12,
                                                          fontWeight:
                                                          FontWeight.bold)),
                                                const SizedBox(height: 4),
                                                StatefulBuilder(
  builder: (ctxBtn, setBtnState) {
    final docId = docs[i].id;
    final q = qtyMap[docId] ?? 1;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            InkWell(
              onTap: () {
                if (q > 1) {
                  setBtnState(() => qtyMap[docId] = q - 1);
                }
              },
              child: const Icon(Icons.remove_circle_outline, color: Colors.red, size: 22),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text('$q', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            ),
            InkWell(
              onTap: () => setBtnState(() => qtyMap[docId] = q + 1),
              child: const Icon(Icons.add_circle, color: kPrimary, size: 22),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 28,
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kPrimary,
              foregroundColor: Colors.white,
              padding: EdgeInsets.zero,
            ),
            onPressed: () {
              final unitPr = double.tryParse(finalPrice) ?? 0;
              final totalPr = (unitPr * q).toInt();
              setState(() {
                _selectedType = 'normal';
                _selectedStoreId = resolvedStoreId;
                _selectedStoreName = title;
                final current = _detailsCtrl.text.trim();
                final line = '$q × $name ($totalPr ج.م)';
                _detailsCtrl.text = current.isEmpty ? line : '$current\n$line';
              });
              Navigator.pop(ctx);
              _homeScrollCtrl.animateTo(260, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
              _snack('تمت إضافة ($q × $name) إلى طلبك ✅');
            },
                      child: const Text('أضف للطلب', style: TextStyle(fontSize: 11)),
        ),
      ),
    ],
  );
},
),
],
),
),
],
),
);
},
);
},
);
},
);
},
),
),
],
),
),
),
);
}

              void openTierSheet(String storeId, String ownerTitle) {
                showModalBottomSheet(
                  context: context,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                  ),
                  builder: (ctx) => Directionality(
                    textDirection: TextDirection.rtl,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 42),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(ownerTitle,
                              style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: kPrimary)),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    showProductsSheet(
                                        storeId, '$ownerTitle - قطاعي', 'retail');
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: Colors.pink.shade50,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: Colors.pink.shade300),
                                    ),
                                    child: Column(
                                      children: [
                                        Icon(Icons.storefront,
                                            size: 38, color: Colors.pink.shade700),
                                        const SizedBox(height: 8),
                                        const Text('قطاعي',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 15)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    showProductsSheet(storeId,
                                        '$ownerTitle - جملة الجملة', 'wholesale');
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: Colors.orange.shade50,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                          color: Colors.orange.shade300),
                                    ),
                                    child: Column(
                                      children: [
                                        Icon(Icons.inventory_2,
                                            size: 38,
                                            color: Colors.orange.shade800),
                                        const SizedBox(height: 8),
                                        const Text('جملة الجملة',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 15)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  ),
                );
              }

              Future<void> openSadaraStore() async {
                ClientHelpers.playClick();
                showModalBottomSheet(
                  context: context,
                  shape: const RoundedRectangleBorder(
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(22)),
                  ),
                  builder: (ctx) => Directionality(
                    textDirection: TextDirection.rtl,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 42),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'الصدارة للأدوات المنزلية',
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: kPrimary),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    openTierSheet('01126678705', 'أحمد صدارة');
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: Colors.purple.shade50,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                          color: Colors.purple.shade300),
                                    ),
                                    child: Column(
                                      children: [
                                        Icon(Icons.person_pin,
                                            size: 40,
                                            color: Colors.purple.shade700),
                                        const SizedBox(height: 8),
                                        const Text('أحمد صدارة',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 15)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    openTierSheet('01111776537', 'حمادة صدارة');
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: Colors.teal.shade50,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                          color: Colors.teal.shade300),
                                    ),
                                    child: Column(
                                      children: [
                                        Icon(Icons.person_pin_circle,
                                            size: 40,
                                            color: Colors.teal.shade700),
                                        const SizedBox(height: 8),
                                        const Text('حمادة صدارة',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 15)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  ),
                );
              }
            
            return Column(
              children: [
                if (!_disabledCategories.contains('الصدارة')) ...[
                  // 1. الشريط الترويجي المتحرك فوق
                  _SadaraMovingBanner(onTap: openSadaraStore),
                  // 2. أيقونة الصدارة للأدوات المنزلية في صف لوحدها
                  Center(
                    child: SizedBox(
                      width: 155,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: openSadaraStore,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isSadaraSelected ? kPrimary : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: isSadaraSelected ? kPrimary : Colors.amber.shade700, width: 1.8),
                            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 3)],
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CircleAvatar(
                                radius: 20,
                                backgroundColor: isSadaraSelected ? Colors.white24 : Colors.amber.withOpacity(0.15),
                                child: Icon(
                                  Icons.workspace_premium,
                                  color: isSadaraSelected ? Colors.white : Colors.amber.shade800,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                'الصدارة للأدوات المنزلية',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: isSadaraSelected ? Colors.white : Colors.black87,
                                ),
                              ),
                              Text(
                                'اطلب الآن',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  color: isSadaraSelected ? Colors.white70 : Colors.black54,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],

                  GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    childAspectRatio: 1.05,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: allCats.length,
                  itemBuilder: (_, i) {
                    final c = allCats[i];
                    final selected = _selectedCategoryName == c['name'];
                    final Color col = c['color'] as Color;
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () async {
                        ClientHelpers.playClick();
                        setState(() {
                          _selectedType = c['type'];
                          _selectedCategoryName = c['name'];
                          if (_selectedType == 'shipping') {
                            _vehicleType = 'tricycle';
                          } else {
                            _vehicleType = 'bike';
                          }
                          if ((_selectedType == 'ride' || _selectedType == 'banota') &&
                              _pickupAddrCtrl.text.isEmpty &&
                              _dropoffAddrCtrl.text.isNotEmpty) {
                            _pickupAddrCtrl.text = _dropoffAddrCtrl.text;
                            _pickupLatLng = _dropoffLatLng;
                            _dropoffAddrCtrl.clear();
                            _dropoffLatLng = null;
                          }
                        });
                        _recalculateTrip();
                        if (_selectedType == 'normal') {
                          String sid = (c['storeId'] ?? '').toString();
                          Map<String, dynamic> matchedStore = {};
                          final String catName = c['name'].toString().trim();

                          if (sid.isNotEmpty) {
                            final stDoc = await FirebaseFirestore.instance.collection('stores').doc(sid).get();
                            matchedStore = stDoc.data() ?? {};
                          } else {
                            final byName = (storesSnap.data?.docs ?? []).where((sd) {
                              final s = sd.data() as Map<String, dynamic>;
                              final sn = (s['name'] ?? s['storeName'] ?? '').toString().trim();
                              return sn.isNotEmpty &&
                                  (sn == catName || sn.contains(catName) || catName.contains(sn));
                            }).toList();
                            if (byName.isNotEmpty) {
                              sid = byName.first.id;
                              matchedStore = byName.first.data() as Map<String, dynamic>;
                            }
                          }
                          _openCategoryStoresSheet(catName);
                        } else {
                          _homeScrollCtrl.animateTo(260, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: selected ? kPrimary : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: selected ? kPrimary : Colors.grey.shade200, width: 1.5),
                          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 3)],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: selected ? Colors.white24 : col.withOpacity(0.12),
                              child: Icon(c['icon'] as IconData, color: selected ? Colors.white : col, size: 20),
                            ),
                            const SizedBox(height: 5),
                                                        Text(
                              c['name'],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: selected ? Colors.white : Colors.black87,
                              ),
                            ),
                            Text(
                              c['sub'],
                              maxLines: 1,
                              style: TextStyle(fontSize: 9.5, color: selected ? Colors.white70 : Colors.black54),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    ),

          const SizedBox(height: 10),

          // شارة وقت الذروة أو المطر لو مفعلة من المدير
          if (_isSurgeActive) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.deepOrange.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.deepOrange),
              ),
              child: Row(
                children: [
                  const Icon(Icons.thunderstorm, color: Colors.deepOrange, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'تسعيرة $_surgeReason مفعلة حالياً (+${_surgePercent.toInt()}%) لضمان سرعة توافر الكباتن.',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.deepOrange.shade900),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // شارة النطاق المفتوح لكل الجمهورية
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.blue.shade200),
            ),
            child: Row(
              children: [
                Icon(Icons.public, color: Colors.blue.shade800, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'نطاق مفتوح بالكامل: اطلب من أي مكان لأي مكان في جمهورية مصر العربية',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.blue.shade900,
                    ),
                  ),
                ),
              ],
            ),
          ),

          if (_selectedStoreName.isNotEmpty) ...[
            const SizedBox(height: 8),
            Chip(
              avatar: const Icon(Icons.store, color: Colors.white, size: 16),
              backgroundColor: kPrimary,
              label: Text('المتجر المختار: $_selectedStoreName', style: const TextStyle(color: Colors.white)),
              deleteIconColor: Colors.white,
              onDeleted: () => setState(() {
                _selectedStoreId = '';
                _selectedStoreName = '';
              }),
            ),
          ],

          if (_selectedType == 'banota') ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.pink.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kAccent),
              ),
              child: const Row(
                children: [
                  Icon(Icons.verified_user, color: kPrimary),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'درع أمان بنوتة: رحلتك معزولة تماماً لكابتن بنوتة موثقة بالبطاقة والسيلفي الحي.',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: kPrimary),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // اختيار نوع المركبة للمشاوير (يحترم التخصصات المقفولة من المدير)
          if (isRideOrBanota) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (!_disabledVehicles.contains('bike'))
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('موتوسيكل / سكوتر')),
                      selected: _vehicleType == 'bike',
                      selectedColor: kPrimary,
                      labelStyle: TextStyle(color: _vehicleType == 'bike' ? Colors.white : Colors.black),
                      onSelected: (_) {
                        setState(() => _vehicleType = 'bike');
                        _recalculateTrip();
                      },
                    ),
                  ),
                if (!_disabledVehicles.contains('bike') && !_disabledVehicles.contains('car'))
                  const SizedBox(width: 8),
                if (!_disabledVehicles.contains('car'))
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('سيارة مكيفة')),
                      selected: _vehicleType == 'car',
                      selectedColor: kPrimary,
                      labelStyle: TextStyle(color: _vehicleType == 'car' ? Colors.white : Colors.black),
                      onSelected: (_) {
                        setState(() => _vehicleType = 'car');
                        _recalculateTrip();
                      },
                    ),
                  ),
              ],
            ),
          ],

          // اختيار نوع المركبة للشحن (يحترم التخصصات المقفولة من المدير)
          if (isShipping) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (!_disabledVehicles.contains('tricycle'))
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('تروسيكل نقل')),
                      selected: _vehicleType == 'tricycle',
                      selectedColor: kPrimary,
                      labelStyle: TextStyle(color: _vehicleType == 'tricycle' ? Colors.white : Colors.black),
                      onSelected: (_) {
                        setState(() => _vehicleType = 'tricycle');
                        _recalculateTrip();
                      },
                    ),
                  ),
                if (!_disabledVehicles.contains('tricycle') && !_disabledVehicles.contains('truck'))
                  const SizedBox(width: 8),
                if (!_disabledVehicles.contains('truck'))
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('عربية نقل / ربع نقل')),
                      selected: _vehicleType == 'truck',
                      selectedColor: kPrimary,
                      labelStyle: TextStyle(color: _vehicleType == 'truck' ? Colors.white : Colors.black),
                      onSelected: (_) {
                        setState(() => _vehicleType = 'truck');
                        _recalculateTrip();
                      },
                    ),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 12),

          if (_savedAddresses.isNotEmpty) ...[
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _savedAddresses.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final a = _savedAddresses[i];
                  return ActionChip(
                    avatar: const Icon(Icons.bookmark, size: 15, color: kPrimary),
                    label: Text(a['title'] ?? 'عنوان', style: const TextStyle(fontSize: 12)),
                    onPressed: () {
                      final ll = LatLng((a['lat'] as num).toDouble(), (a['lng'] as num).toDouble());
                      _applyPickedPoint(isRideOrBanota ? 'pickup' : 'dropoff', ll, a['address'] ?? '');
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],

          TextField(
            controller: _pickupAddrCtrl,
            readOnly: true,
            onTap: () => _pickLocationDialog('pickup'),
            decoration: InputDecoration(
              labelText: 'نقطة الانطلاق / الاستلام (اضغط للتحديد)',
              prefixIcon: const Icon(Icons.trip_origin, color: Colors.green),
              suffixIcon: const Icon(Icons.map, color: kPrimary),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),

          if (isRideOrBanota) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _stopAddrCtrl,
              readOnly: true,
              onTap: () => _pickLocationDialog('stop'),
              decoration: InputDecoration(
                labelText: '+ إضافة نقطة توقف في الطريق (لأخذ صديق)',
                prefixIcon: const Icon(Icons.add_location_alt, color: Colors.orange),
                suffixIcon: _stopLatLng != null
                    ? IconButton(
                        icon: const Icon(Icons.close, color: Colors.red),
                        onPressed: () {
                          setState(() {
                            _stopLatLng = null;
                            _stopAddrCtrl.clear();
                          });
                          _recalculateTrip();
                        },
                      )
                    : const Icon(Icons.map, color: Colors.orange),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],

          const SizedBox(height: 8),

          TextField(
            controller: _dropoffAddrCtrl,
            readOnly: true,
            onTap: () => _pickLocationDialog('dropoff'),
            decoration: InputDecoration(
              labelText: 'نقطة الوصول / التسليم (اضغط للتحديد)',
              prefixIcon: const Icon(Icons.location_on, color: Colors.red),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.bookmark_add, color: kPrimary),
                    onPressed: _saveCurrentAddressDialog,
                  ),
                  const Icon(Icons.map, color: kPrimary),
                  const SizedBox(width: 8),
                ],
              ),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),

          // نطاق سعر المشتريات المتوقع للطلبات التجارية
          if (_selectedType == 'normal') ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _itemsBudgetRange,
              decoration: InputDecoration(
                labelText: 'تكلفة المشتريات المتوقعة (لضمان توافر كاش مع الكابتن)',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              items: ['أقل من 150 ج', 'من 150 إلى 400 ج', 'أكثر من 400 ج']
                  .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _itemsBudgetRange = v);
              },
            ),
          ],

          const SizedBox(height: 10),

          TextField(
            controller: _detailsCtrl,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: 'تفاصيل الطلب / الملاحظات',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: ['اتصل عند الوصول', 'لا ترن الجرس', 'توصيل عند الباب', 'معي فكة'].map((note) {
              return ActionChip(
                label: Text(note, style: const TextStyle(fontSize: 11)),
                onPressed: () {
                  final cur = _detailsCtrl.text.trim();
                  _detailsCtrl.text = cur.isEmpty ? note : '$cur - $note';
                },
              );
            }).toList(),
          ),

          const SizedBox(height: 8),

              if (isShipping)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 44),
                      side: const BorderSide(color: kPrimary),
                    ),
                    onPressed: () async {
                      final img = await ImagePicker().pickImage(
                        source: ImageSource.camera,
                        imageQuality: 45,
                        maxWidth: 700,
                      );
                      if (img != null && mounted) {
                        final bytes = await File(img.path).readAsBytes();
                        setState(() => _orderPhotoBase64 = base64Encode(bytes));
                      }
                    },
                    icon: const Icon(Icons.camera_alt, color: kPrimary, size: 20),
                    label: Text(
                      _orderPhotoBase64 == null ? 'تصوير الشحنة بالكاميرا' : 'تم التصوير ✓',
                      style: const TextStyle(color: kPrimary, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 44),
                      side: const BorderSide(color: kPrimary),
                    ),
                    onPressed: () async {
                      final img = await ImagePicker().pickImage(
                        source: ImageSource.gallery,
                        imageQuality: 45,
                        maxWidth: 700,
                      );
                      if (img != null && mounted) {
                        final bytes = await File(img.path).readAsBytes();
                        setState(() => _orderPhotoBase64 = base64Encode(bytes));
                      }
                    },
                    icon: const Icon(Icons.photo_library, color: kPrimary, size: 20),
                    label: Text(
                      _orderPhotoBase64 == null ? 'صورة من الاستوديو' : 'تم الإرفاق ✓',
                      style: const TextStyle(color: kPrimary, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                ),
              ],
            )
          else
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 44),
                side: const BorderSide(color: kPrimary),
              ),
              onPressed: () async {
                final img = await ImagePicker().pickImage(
                  source: ImageSource.camera,
                  imageQuality: 45,
                  maxWidth: 700,
                );
                if (img != null && mounted) {
                  final bytes = await File(img.path).readAsBytes();
                  setState(() => _orderPhotoBase64 = base64Encode(bytes));
                }
              },
              icon: const Icon(Icons.camera_alt, color: kPrimary, size: 20),
              label: Text(
                _orderPhotoBase64 == null ? 'تصوير روشتة أو قائمة طلبات بالكاميرا' : 'تم إرفاق صورة الطلب ✓',
                style: const TextStyle(color: kPrimary, fontWeight: FontWeight.bold),
              ),
            ),

          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('كاش عند الاستلام')),
                  selected: _paymentMethod == 'cash',
                  selectedColor: Colors.green.shade700,
                  labelStyle: TextStyle(color: _paymentMethod == 'cash' ? Colors.white : Colors.black),
                  onSelected: (_) => setState(() => _paymentMethod = 'cash'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('تحويل للمندوب (إنستاباي/محفظة)')),
                  selected: _paymentMethod == 'transfer',
                  selectedColor: Colors.blue.shade800,
                  labelStyle: TextStyle(
                    color: _paymentMethod == 'transfer' ? Colors.white : Colors.black,
                    fontSize: 11,
                  ),
                  onSelected: (_) => setState(() => _paymentMethod = 'transfer'),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _promoCtrl,
                  decoration: InputDecoration(
                    labelText: 'كود خصم',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    suffixIcon: TextButton(onPressed: _applyPromoCode, child: const Text('تطبيق')),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _tipCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'إكرامية (ج)',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),

          if (_distanceKm > 0) ...[
            const SizedBox(height: 12),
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
                    'التكلفة: ${(_deliveryFee - _discountAmount).clamp(0, 99999).toInt()} ج',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: kPrimary, fontSize: 15),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),

          Row(
            children: [
              Expanded(
                flex: 3,
                child: SizedBox(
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
                        : const Text('تأكيد وإرسال الطلب الآن', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 1,
                child: SizedBox(
                  height: 52,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                      side: const BorderSide(color: Colors.red, width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _isSubmitting ? null : _resetOrderForm,
                    child: const Text('إلغاء', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==================== التبويب 2: السلة والطلب النشط (Timeline + QR + SOS + 122) ====================
  Widget _buildCartAndActiveTab() {
    return RefreshIndicator(
      color: kPrimary,
      onRefresh: () async {
        await _cleanupExpiredPendingOrders();
        if (mounted) setState(() {});
      },
      child: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('orders')
            .where('clientId', isEqualTo: _clientId)
            .where('status', whereIn: ['pending', 'accepted', 'arrived_store', 'picked_up', 'in_progress', 'arrived_client'])
            .snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator(color: kPrimary));
          }
          final docs = snap.data!.docs.where((d) => (d.data() as Map)['hiddenByClient'] != true).toList();
          if (docs.isEmpty) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(height: MediaQuery.of(context).size.height * 0.25),
                const Icon(Icons.shopping_bag_outlined, size: 70, color: Colors.grey),
                const SizedBox(height: 10),
                const Center(
                  child: Text('لا يوجد طلب نشط حالياً في السلة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 12),
                Center(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: kPrimary, foregroundColor: Colors.white),
                    onPressed: () => setState(() => _tabIndex = 0),
                    child: const Text('اطلب الآن من الرئيسية'),
                  ),
                ),
              ],
            );
          }

          return ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(14),
            itemCount: docs.length,
            itemBuilder: (_, i) {
              final doc = docs[i];
              final o = doc.data() as Map<String, dynamic>;
              _watchActiveOrderChat(doc.id);
              final String st = (o['status'] ?? 'pending').toString();
              final String sType = (o['serviceType'] ?? 'normal').toString();
              final num displayPrice = (o['totalPrice'] ?? o['price'] ?? o['deliveryFee'] ?? 0) as num;
              final String pinStr = (o['deliveryPin'] ?? '').toString();
              final Timestamp? createdAt = o['createdAt'] as Timestamp?;
              final int elapsedSec = createdAt == null
                  ? 0
                  : DateTime.now().difference(createdAt.toDate()).inSeconds;
              final int remainSec = (300 - elapsedSec).clamp(0, 300);
              final bool canCancel = st != 'delivered' && st != 'cancelled';
              final bool isRideOrBanota = sType == 'ride' || sType == 'banota';

              return Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                elevation: 3,
                margin: const EdgeInsets.only(bottom: 14),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.delivery_dining, color: kPrimary, size: 28),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${o['categoryName'] ?? 'طلب'} ($displayPrice ج)',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: kPrimary),
                            ),
                          ),
                          if (pinStr.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.amber.shade200,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                'كود التسليم: $pinStr',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                            ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _stepBadge(o['storeStatus'] == 'preparing' ? 'المتجر يجهز' : 'تم الإرسال', true),
                            _stepBadge('تم القبول', st != 'pending'),
                            _stepBadge('في الطريق', st == 'in_progress' || st == 'arrived_client'),
                            _stepBadge('وصل عندك', st == 'arrived_client'),
                          ],
                        ),
                      ),
                      if (pinStr.isNotEmpty) ...[
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.grey.shade300),
                            ),
                            child: Column(
                              children: [
                                QrImageView(
                                  data: 'ASMAA_ORDER:${doc.id}:$pinStr',
                                  version: QrVersions.auto,
                                  size: 95,
                                ),
                                const Text('امسح الكود عند الاستلام', style: TextStyle(fontSize: 10, color: Colors.black54)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      const Divider(),
                      Text('من: ${o['pickupAddress'] ?? ''}', style: const TextStyle(fontSize: 12.5)),
                      if ((o['stopAddress'] ?? '').toString().isNotEmpty)
                        Text('توقف عند: ${o['stopAddress']}', style: const TextStyle(fontSize: 12.5, color: Colors.orange)),
                      Text('إلى: ${o['dropoffAddress'] ?? ''}', style: const TextStyle(fontSize: 12.5)),
                      const SizedBox(height: 6),
                      if (((o['purchaseAmount'] ?? 0) as num) > 0) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.amber.shade400),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'تفصيل الحساب: مشتريات (${((o['purchaseAmount'] ?? 0) as num).toInt()} ج) + توصيل (${((o['deliveryFee'] ?? 0) as num).toInt()} ج) = الإجمالي (${displayPrice.toInt()} ج)',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: kPrimary),
                              ),
                              if ((o['purchaseReceiptBase64'] ?? '').toString().isNotEmpty) ...[
                                const SizedBox(height: 6),
                                const Text('صورة فاتورة الشراء (اضغط للتكبير):', style: TextStyle(fontSize: 11, color: Colors.black54)),
                                const SizedBox(height: 4),
                                GestureDetector(
                                  onTap: () {
                                    showDialog(
                                      context: context,
                                      builder: (_) => Dialog(
                                        child: InteractiveViewer(
                                          child: Image.memory(base64Decode(o['purchaseReceiptBase64'].toString())),
                                        ),
                                      ),
                                    );
                                  },
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.memory(
                                      base64Decode(o['purchaseReceiptBase64'].toString()),
                                      height: 120,
                                      width: double.infinity,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      Text(
                        'طريقة الدفع: ${o['paymentMethod'] == 'transfer' ? 'تحويل للمندوب (إنستاباي/محفظة)' : 'كاش عند الاستلام'}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.green),
                      ),
                      if ((o['driverName'] ?? '').toString().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: kPrimary,
                                backgroundImage: (o['driverPhotoBase64'] ?? '').toString().isNotEmpty
                                    ? MemoryImage(base64Decode(o['driverPhotoBase64']))
                                    : null,
                                child: (o['driverPhotoBase64'] ?? '').toString().isEmpty
                                    ? const Icon(Icons.person, color: Colors.white)
                                    : null,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('الكابتن: ${o['driverName']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                    Text(
                                      'الهاتف: ${o['driverPhone'] ?? ''} ${(o['driverPlate'] ?? '').toString().isNotEmpty ? '| لوحة: ${o['driverPlate']}' : ''}',
                                      style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                             if (st == 'pending') ...[
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.teal.shade700,
                                      foregroundColor: Colors.white),
                                  icon: const Icon(Icons.bolt, size: 18),
                                  label: const Text('زود 5 ج لتسريع القبول'),
                                  onPressed: () async {
                                    await doc.reference.update({
                                      'deliveryFee': FieldValue.increment(5),
                                      'totalPrice': FieldValue.increment(5),
                                      'driverEarn': FieldValue.increment(5),
                                    });
                                    _snack('تمت زيادة 5 ج.م لتسريع قبول الكابتن ⚡');
                                  },
                                ),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.deepOrange,
                                      foregroundColor: Colors.white),
                                  icon: const Icon(Icons.flash_on, size: 18),
                                  label: const Text('زود 10 ج لتسريع القبول'),
                                  onPressed: () async {
                                    await doc.reference.update({
                                      'deliveryFee': FieldValue.increment(10),
                                      'totalPrice': FieldValue.increment(10),
                                      'driverEarn': FieldValue.increment(10),
                                    });
                                    _snack('تمت زيادة 10 ج.م لتسريع قبول الكابتن 🚀');
                                  },
                                ),
                              ],
                          if (canCancel)
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                              icon: const Icon(Icons.cancel, size: 18),
                              label: Text(
                                remainSec > 0
                                    ? 'إلغاء الطلب (${(remainSec ~/ 60)}:${(remainSec % 60).toString().padLeft(2, '0')})'
                                    : 'إلغاء الطلب',
                              ),
                              onPressed: () async {
                        final st = (o['status'] ?? '').toString();
                        final hasDriver =
                            (o['driverId'] ?? '').toString().isNotEmpty &&
                            st != 'pending';
                                                final cfgSnap = await FirebaseFirestore.instance
                            .collection('app_config')
                            .doc('master')
                            .get();
                        final compFee =
                            ((cfgSnap.data()?['clientCancelCompensation'] ?? 15)
                                    as num)
                                .toDouble();

                        if (hasDriver) {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => Directionality(
                              textDirection: TextDirection.rtl,
                              child: AlertDialog(
                                title: const Text('تنبيه غرامة إلغاء'),
                                content: Text(
                                  'الكابتن قبل الطلب بالفعل. في حال الإلغاء الآن سيتم إضافة غرامة تعويض ($compFee ج) تلقائياً على طلبك القادم. هل تريد المتابعة؟',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('تراجع'),
                                  ),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.red,
                                    ),
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('تأكيد الإلغاء بالغرامة'),
                                  ),
                                ],
                              ),
                            ),
                          );
                          if (confirm != true) return;
                        }

                        await doc.reference.update({
                          'status': 'cancelled',
                          'cancelledBy': 'client',
                          'hiddenByClient': !hasDriver,
                          if (hasDriver) 'compensationFee': compFee,
                        });
                        _snack(
                          hasDriver
                              ? 'تم إلغاء الطلب وتسجيل غرامة $compFee ج على الطلب القادم'
                              : 'تم إلغاء الطلب بنجاح',
                        );
                      },
                            ),
                         if (o['driverLat'] != null && o['driverLng'] != null) ...[
                        Container(
                          height: 200,
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: FlutterMap(
                              options: MapOptions(
                                initialCenter: LatLng(
                                  (o['driverLat'] as num).toDouble(),
                                  (o['driverLng'] as num).toDouble(),
                                ),
                                initialZoom: 15.0,
                              ),
                              children: [
                                TileLayer(
                                  urlTemplate: 'https://'
                                      'server.arcgisonline'
                                      '.com/ArcGIS/rest/services/'
                                      'World_Street_Map/MapServer/'
                                      'tile/{z}/{y}/{x}',
                                  userAgentPackageName: 'com.asmaa.client',
                                ),
                                MarkerLayer(
                                  markers: [
                                    Marker(
                                      point: LatLng(
                                        (o['driverLat'] as num).toDouble(),
                                        (o['driverLng'] as num).toDouble(),
                                      ),
                                      width: 48,
                                      height: 48,
                                      child: const Icon(
                                        Icons.delivery_dining,
                                        color: kPrimary,
                                        size: 38,
                                      ),
                                    ),
                                    if (o['dropoffLat'] != null && o['dropoffLng'] != null)
                                      Marker(
                                        point: LatLng(
                                          (o['dropoffLat'] as num).toDouble(),
                                          (o['dropoffLng'] as num).toDouble(),
                                        ),
                                        width: 44,
                                        height: 44,
                                        child: const Icon(
                                          Icons.location_pin,
                                          color: Colors.red,
                                          size: 38,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                          if (o['driverLat'] != null && o['driverLng'] != null)
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade800, foregroundColor: Colors.white),
                              icon: const Icon(Icons.map, size: 18),
                              label: const Text('تتبع الكابتن على خرائط جوجل'),
                              onPressed: () => ClientHelpers.openGoogleMapsTrack(
                                (o['driverLat'] as num).toDouble(),
                                (o['driverLng'] as num).toDouble(),
                              ),
                            ),
                          if (o['driverId'] != null)
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: kPrimary, foregroundColor: Colors.white),
                              icon: const Icon(Icons.chat, size: 18),
                              label: const Text('شات الكابتن'),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => ClientChatScreen(
                                      chatDocPath: 'orders/${doc.id}/messages',
                                      title: 'محادثة الكابتن ${o['driverName'] ?? ''}',
                                    ),
                                  ),
                                );
                              },
                            ),
                          if ((o['driverPhone'] ?? '').toString().isNotEmpty)
                            OutlinedButton.icon(
                              icon: const Icon(Icons.call, size: 18, color: Colors.green),
                              label: const Text('اتصال'),
                              onPressed: () => ClientHelpers.callPhone(o['driverPhone']),
                            ),
                          if (isRideOrBanota && o['driverId'] != null)
                            OutlinedButton.icon(
                              icon: const Icon(Icons.share, size: 18),
                              label: const Text('مشاركة الرحلة واتساب'),
                              onPressed: () {
                                ClientHelpers.openWhatsApp(
                                  'SHARE_ONLY',
                                  'أتابع رحلتي الآن مع أسماء المصطفى:\nالكابتن: ${o['driverName'] ?? ''}\nهاتف الكابتن: ${o['driverPhone'] ?? ''}\nمن: ${o['pickupAddress']}\nإلى: ${o['dropoffAddress']}',
                                );
                              },
                            ),
                          if (isRideOrBanota && st != 'pending')
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade900, foregroundColor: Colors.white),
                              icon: const Icon(Icons.sos, size: 18),
                              label: const Text('استغاثة SOS / 122'),
                              onPressed: () async {
                                final pos = await ClientHelpers.getCurrentPositionSafe();
                                await FirebaseFirestore.instance.collection('sos_alerts').add({
                                  'orderId': doc.id,
                                  'clientId': _clientId,
                                  'clientName': _clientName,
                                  'clientPhone': _clientPhone,
                                  'driverId': o['driverId'] ?? '',
                                  'driverName': o['driverName'] ?? '',
                                  'lat': pos?.latitude ?? o['pickupLat'],
                                  'lng': pos?.longitude ?? o['pickupLng'],
                                  'createdAt': FieldValue.serverTimestamp(),
                                  'resolved': false,
                                });
                               ClientHelpers.callPhone('122');
                                if (!mounted) return;
                                showDialog(
                                  context: context,
                                  builder: (ctx) => Directionality(
                                    textDirection: TextDirection.rtl,
                                    child: AlertDialog(
                                      title: const Text('تم إرسال استغاثة عاجلة للإدارة!', style: TextStyle(color: Colors.red)),
                                      content: const Text('تم إرسال موقعك الحي لغرفة طوارئ أسماء المصطفى فوراً. هل تريد الاتصال بشرطة النجدة 122؟'),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                                          icon: const Icon(Icons.call),
                                          label: const Text('اتصال بالنجدة 122'),
                                          onPressed: () => ClientHelpers.callPhone('122'),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(foregroundColor: Colors.deepOrange),
                            icon: const Icon(Icons.report_problem, size: 18),
                            label: const Text('شكوى سريعة للإدارة'),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ClientChatScreen(
                                    chatDocPath: 'complaints/${doc.id}/messages',
                                    title: 'شكوى عاجلة على الطلب #${doc.id.substring(0, 5)}',
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _stepBadge(String label, bool active) {
    return Column(
      children: [
        CircleAvatar(
          radius: 10,
          backgroundColor: active ? Colors.green : Colors.grey.shade300,
          child: Icon(active ? Icons.check : Icons.circle, size: 12, color: Colors.white),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: active ? FontWeight.bold : FontWeight.normal,
            color: active ? Colors.green.shade800 : Colors.grey,
          ),
        ),
      ],
    );
  }

  // ==================== التبويب 3: طلباتي ====================
  Widget _buildOrdersHistoryTab() {
    return RefreshIndicator(
      color: kPrimary,
      onRefresh: () async {
        if (mounted) setState(() {});
      },
      child: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('orders')
            .where('clientId', isEqualTo: _clientId)
            .snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: kPrimary),
            );
          }
          final allDocs = snap.data!.docs;
          double unpaidPenalty = 0.0;
          for (final d in allDocs) {
            final m = d.data() as Map<String, dynamic>;
            final comp = ((m['compensationFee'] ?? 0) as num).toDouble();
            if (m['status'] == 'cancelled' &&
                comp > 0 &&
                m['feeCollected'] != true) {
              unpaidPenalty += comp;
            }
          }

          final docs = allDocs.where((d) {
            final m = d.data() as Map<String, dynamic>;
            final comp = ((m['compensationFee'] ?? 0) as num).toDouble();
            final hasPenalty = m['status'] == 'cancelled' && comp > 0;
            return m['hiddenByClient'] != true || hasPenalty;
          }).toList();

          int totalCount = docs.length;
          int completedCount = 0;
          double totalSpent = 0;

          for (final d in docs) {
            final m = d.data() as Map<String, dynamic>;
            if (m['status'] == 'completed' || m['status'] == 'delivered') {
              completedCount++;
              final val = (m['totalPrice'] ?? m['price'] ?? 0) as num;
              totalSpent += val.toDouble();
            }
          }

          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(14),
            children: [
              Row(
                children: [
                  _statCard(
                    'إجمالي الطلبات',
                    '$totalCount',
                    Icons.shopping_bag,
                    kPrimary,
                  ),
                  const SizedBox(width: 8),
                  _statCard(
                    'المكتملة',
                    '$completedCount',
                    Icons.check_circle,
                    Colors.green,
                  ),
                  const SizedBox(width: 8),
                  _statCard(
                    'المدفوعات',
                    '${totalSpent.toInt()} ج',
                    Icons.payments,
                    Colors.blue,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (unpaidPenalty > 0) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.red.shade300),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: Colors.red,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'عليك غرامة إلغاء سابقة ($unpaidPenalty ج) سيتم إضافتها تلقائياً على طلبك القادم',
                          style: const TextStyle(
                            color: Colors.red,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              const Text(
                'سجل وتاريخ طلباتك',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              if (docs.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text('لا توجد طلبات في سجلك حالياً'),
                  ),
                ),
              ...docs.map((d) {
                final m = d.data() as Map<String, dynamic>;
                final p = (m['totalPrice'] ?? m['price'] ?? m['deliveryFee'] ?? 0) as num;
                final ts = m['createdAt'] as Timestamp?;
                final dtStr = ts == null
                    ? ''
                    : '${ts.toDate().year}/${ts.toDate().month}/${ts.toDate().day} - ${ts.toDate().hour}:${ts.toDate().minute.toString().padLeft(2, '0')}';
                final stLabel = m['status'] == 'cancelled'
                    ? 'ملغي'
                    : (m['status'] == 'completed' || m['status'] == 'delivered')
                        ? 'مكتمل'
                        : 'جاري';

                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: kPrimary,
                      child: Icon(Icons.receipt, color: Colors.white, size: 18),
                    ),
                    title: Text(
                      '${m['categoryName'] ?? 'طلب'} - ${p.toInt()} ج ($stLabel)',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    subtitle: Text(
                      '${m['dropoffAddress'] ?? ''}\n$dtStr',
                      style: const TextStyle(fontSize: 11),
                    ),
                    isThreeLine: true,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.refresh, color: kPrimary),
                          tooltip: 'إعادة الطلب',
                          onPressed: () {
                            setState(() {
                              _selectedType = (m['serviceType'] ?? 'normal').toString();
                              _selectedCategoryName = (m['categoryName'] ?? 'مطاعم').toString();
                              _pickupAddrCtrl.text = (m['pickupAddress'] ?? '').toString();
                              _dropoffAddrCtrl.text = (m['dropoffAddress'] ?? '').toString();
                              if (m['pickupLat'] != null) {
                                _pickupLatLng = LatLng(
                                  (m['pickupLat'] as num).toDouble(),
                                  (m['pickupLng'] as num).toDouble(),
                                );
                              }
                              if (m['dropoffLat'] != null) {
                                _dropoffLatLng = LatLng(
                                  (m['dropoffLat'] as num).toDouble(),
                                  (m['dropoffLng'] as num).toDouble(),
                                );
                              }
                              _tabIndex = 0;
                            });
                            _recalculateTrip();
                            _snack('تم تجهيز بيانات الطلب السابق، اضغط تأكيد للإرسال');
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline,
                            color: Colors.red,
                          ),
                          tooltip: 'حذف من سجلي',
                          onPressed: () async {
                            await d.reference.update({'hiddenByClient': true});
                            _snack('تم حذف الطلب من سجلك (يبقى محفوظاً لدى الإدارة)');
                          },
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          );
        },
      ),
    );
  }
  
  Widget _statCard(String title, String val, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 3)],
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(val, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: color)),
            Text(title, style: const TextStyle(fontSize: 10.5, color: Colors.black54)),
          ],
        ),
      ),
    );
  }

  // ==================== التبويب 4: حسابي والعروض + QR + الإرشادات وحول أسماء المصطفى ====================
  Widget _buildAccountAndOffersTab() {
    return RefreshIndicator(
      color: kPrimary,
      onRefresh: () async {
        if (mounted) setState(() {});
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [kPrimary, kAccent]),
              borderRadius: BorderRadius.circular(18),
            ),
             child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _clientName,
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit, color: Colors.white, size: 20),
                      tooltip: 'تعديل الاسم',
                      onPressed: () {
                        final editCtrl = TextEditingController(text: _clientName);
                        showDialog(
                          context: context,
                          builder: (ctx) => Directionality(
                            textDirection: TextDirection.rtl,
                            child: AlertDialog(
                              title: const Text('تعديل الاسم', style: TextStyle(color: kPrimary)),
                              content: TextField(
                                controller: editCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'الاسم الجديد',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('إلغاء'),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(backgroundColor: kPrimary, foregroundColor: Colors.white),
                                  onPressed: () async {
                                    final newName = editCtrl.text.trim();
                                    if (newName.length < 2 || _clientId.isEmpty) return;
                                    final db = FirebaseFirestore.instance;
                                    await db.collection('clients').doc(_clientId).set({'name': newName}, SetOptions(merge: true));
                                    await db.collection('users').doc(_clientId).set({'name': newName}, SetOptions(merge: true));
                                    final prefs = await SharedPreferences.getInstance();
                                    await prefs.setString('client_name', newName);
                                    if (mounted) setState(() => _clientName = newName);
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    _snack('تم تحديث اسمك بنجاح');
                                  },
                                  child: const Text('حفظ'),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                Text(_clientPhone, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                const Divider(color: Colors.white24, height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('رصيد نقاط المكافآت', style: TextStyle(color: Colors.white70, fontSize: 12)),
                        Text(
                          '$_clientPoints نقطة',
                          style: const TextStyle(color: Colors.amber, fontSize: 22, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: kPrimary),
                      icon: const Icon(Icons.redeem),
                      label: const Text('استبدل النقاط بخصم'),
                      onPressed: _redeemPointsForDiscount,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
                    StreamBuilder<DocumentSnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('app_config')
                          .doc('master')
                          .snapshots(),
                      builder: (context, cfgSnap) {
                        final cfg =
                            (cfgSnap.data?.data() as Map<String, dynamic>?) ??
                                {};
                        final clientLink = (cfg['clientUpdateUrl'] ??
                                'https://google.com')
                            .toString();
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                QrImageView(
                                  data: clientLink,
                                  version: QrVersions.auto,
                                  size: 75,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'كود الدعوة: Asmaa_Elmostafa_3112',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13),
                                      ),
                                      const SizedBox(height: 4),
                                      const Text(
                                        'امسح الـ QR Code أو شارك الكود مع أصدقائك واكسب نقاط مكافآت.',
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            color: Colors.black54),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.share, color: kPrimary),
                                  onPressed: () {
                                    ClientHelpers.openWhatsApp(
                                      'SHARE_ONLY',
                                      'حمّل تطبيق أسماء المصطفى الآن:\n$clientLink\nكود الدعوة: Asmaa_Elmostafa_3112',
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),

          Card(
            child: ListTile(
              leading: const Icon(Icons.support_agent, color: kPrimary, size: 30),
              title: const Text('شات الدعم المباشر مع الإدارة', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: const Text('تواصل بالصوت والصورة والنص مع خدمة العملاء'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ClientChatScreen(
                      chatDocPath: 'support_chats/$_clientId/messages',
                      title: 'الدعم الفني - إدارة أسماء المصطفى',
                    ),
                  ),
                );
              },
            ),
          ),

          Card(
            child: ListTile(
              leading: const Icon(Icons.chat, color: Colors.green, size: 30),
              title: const Text('تواصل معنا عبر واتساب', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('خدمة العملاء (${_whatsappNumbers.first['phone']})'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () {
                if (_whatsappNumbers.length == 1) {
                  ClientHelpers.openWhatsApp(
                    _whatsappNumbers.first['phone'].toString(),
                    'مرحباً إدارة أسماء المصطفى، معكم العميل $_clientName',
                  );
                } else {
                  showModalBottomSheet(
                    context: context,
                    builder: (ctx) => Directionality(
                      textDirection: TextDirection.rtl,
                      child: SafeArea(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: _whatsappNumbers.map((w) {
                            return ListTile(
                              leading: const Icon(Icons.chat, color: Colors.green),
                              title: Text(w['label'].toString()),
                              subtitle: Text(w['phone'].toString()),
                              onTap: () {
                                Navigator.pop(ctx);
                                ClientHelpers.openWhatsApp(
                                  w['phone'].toString(),
                                  'مرحباً إدارة أسماء المصطفى، معكم العميل $_clientName',
                                );
                              },
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  );
                }
              },
            ),
          ),

          Card(
            child: ListTile(
              leading: const Icon(Icons.menu_book, color: Colors.blue, size: 30),
              title: const Text('إرشادات الاستخدام', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: const Text('تعليمات ونصائح استخدام التطبيق'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () {
                showDialog(
                  context: context,
                  builder: (ctx) => Directionality(
                    textDirection: TextDirection.rtl,
                    child: AlertDialog(
                      title: const Text('إرشادات استخدام التطبيق', style: TextStyle(color: kPrimary)),
                      content: SingleChildScrollView(child: Text(_instructionsText)),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً')),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline, color: kPrimary, size: 30),
              title: const Text('حول أسماء المصطفى', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: const Text('نبذة عن المنصة وخدماتنا'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () {
                showDialog(
                  context: context,
                  builder: (ctx) => Directionality(
                    textDirection: TextDirection.rtl,
                    child: AlertDialog(
                      title: const Text('حول أسماء المصطفى', style: TextStyle(color: kPrimary)),
                      content: SingleChildScrollView(child: Text(_aboutText)),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 16),

          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red,
              side: const BorderSide(color: Colors.red),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: const Icon(Icons.logout),
            label: const Text('تسجيل الخروج', style: TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.clear();
            if (mounted) {
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => const ClientAuthScreen()),
                (_) => false,
              );
            }
          },
        ),
                  const SizedBox(height: 10),
        TextButton.icon(
          icon: const Icon(Icons.delete_forever, color: Colors.grey),
          label: const Text('حذف حسابي نهائياً', style: TextStyle(color: Colors.grey, fontSize: 12)),
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => Directionality(
                textDirection: TextDirection.rtl,
                child: AlertDialog(
                  title: const Text('تأكيد حذف الحساب'),
                  content: const Text('هل أنت متأكد من حذف حسابك نهائياً من التطبيق؟'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('حذف نهائي'),
                    ),
                  ],
                ),
              ),
            );
            if (ok == true && _clientId.isNotEmpty) {
              await FirebaseFirestore.instance.collection('clients').doc(_clientId).delete();
              final prefs = await SharedPreferences.getInstance();
              await prefs.clear();
              if (mounted) {
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => const ClientAuthScreen()),
                  (_) => false,
                );
              }
            }
          },
        ),
      ],
    ),
  );
  }
  }
   class _SadaraMovingBanner extends StatefulWidget {
  final VoidCallback onTap;
  const _SadaraMovingBanner({required this.onTap});

  @override
  State<_SadaraMovingBanner> createState() => _SadaraMovingBannerState();
}

class _SadaraMovingBannerState extends State<_SadaraMovingBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat();

    _slideAnim = Tween<Offset>(
      begin: const Offset(-1.0, 0.0),
      end: const Offset(1.0, 0.0),
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.linear));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: widget.onTap,
      child: Container(
        width: double.infinity,
        height: 42,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Colors.amber.shade700, Colors.deepOrange.shade500],
          ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)],
        ),
        child: ClipRect(
          child: Row(
            children: [
              const Icon(Icons.card_giftcard, color: Colors.white, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: SlideTransition(
                  position: _slideAnim,
                  child: const Text(
                    'جهّز عروستك / جهّز بنتك ✨ جهاز العروسة من الصدارة للأدوات المنزلية ☺️ بشرى سارة لاصحاب المحلات بيع جمله و جملة الجمله☺️ ☺️',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.arrow_forward_ios, color: Colors.white, size: 14),
            ],
          ),
        ),
      ),
    );
  }
}
     
class AsmaaAnimatedWatermark extends StatefulWidget {
  final Widget child;
  const AsmaaAnimatedWatermark({super.key, required this.child});

  @override
  State<AsmaaAnimatedWatermark> createState() => _AsmaaAnimatedWatermarkState();
}

class _AsmaaAnimatedWatermarkState extends State<AsmaaAnimatedWatermark>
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
                                        fontSize: 20,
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
