import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/client_helpers.dart';
import 'client_auth_screen.dart';
import 'client_chat_screen.dart';

class StoreB2BScreen extends StatefulWidget {
  final String storeId;
  const StoreB2BScreen({super.key, required this.storeId});

  @override
  State<StoreB2BScreen> createState() => _StoreB2BScreenState();
}

class _StoreB2BScreenState extends State<StoreB2BScreen> {
  static const Color kPrimary = Color(0xFF880E4F);
  static const Color kAccent = Color(0xFFD81B60);

  final _quickNoteCtrl = TextEditingController();
  String? _receiptPhotoBase64;
  bool _submitting = false;

  StreamSubscription<QuerySnapshot>? _incomingSub;
  StreamSubscription<QuerySnapshot>? _supportMsgSub;
  final Set<String> _seenIncomingIds = {};
  final Set<String> _seenSupportMsgIds = {};
  bool _initialLoaded = false;
  bool _supportInitialLoaded = false;

  @override
  void initState() {
    super.initState();
    _listenIncomingClientOrders();
    _listenSupportMessages();
      FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.storeId)
        .snapshots()
        .listen((doc) async {
      if (!mounted) return;
      if (!doc.exists || doc.data()?['isActive'] == false) {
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
    });
  }

  void _listenSupportMessages() {
    _supportMsgSub = FirebaseFirestore.instance
        .collection('store_support')
        .doc(widget.storeId)
        .collection('messages')
        .snapshots()
        .listen((snap) {
      if (!_supportInitialLoaded) {
        for (final d in snap.docs) {
          _seenSupportMsgIds.add(d.id);
        }
        _supportInitialLoaded = true;
        return;
      }
      for (final d in snap.docs) {
        if (!_seenSupportMsgIds.contains(d.id)) {
          _seenSupportMsgIds.add(d.id);
          final m = d.data();
          final sender = (m['senderRole'] ?? m['sender'] ?? '').toString();
          if (sender == 'admin' || sender == 'supervisor') {
            ClientHelpers.showInstantNotification(
              'رسالة جديدة من إدارة أسماء المصطفى',
              (m['text'] ?? 'لديك رسالة جديدة من الدعم الفني').toString(),
            );
          }
        }
      }
    });
  }

  void _listenIncomingClientOrders() {
    _incomingSub = FirebaseFirestore.instance
        .collection('orders')
        .where('storeId', isEqualTo: widget.storeId)
        .where('storeStatus', isEqualTo: 'preparing')
        .snapshots()
        .listen((snap) {
      if (!_initialLoaded) {
        for (final d in snap.docs) {
          _seenIncomingIds.add(d.id);
        }
        _initialLoaded = true;
        return;
      }
      for (final d in snap.docs) {
        if (!_seenIncomingIds.contains(d.id)) {
          _seenIncomingIds.add(d.id);
          final o = d.data();
          ClientHelpers.playAlert();
          ClientHelpers.showInstantNotification(
            'طلب جديد من تطبيق العميل!',
            'العميل ${o['clientName'] ?? ''} طلب من متجرك الآن - يرجى التجهيز',
          );
        }
      }
    });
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

  /// طلب مندوب بضغطة زرار واحدة بدون كتابة (مع صورة اختيارية بالكاميرا)
  Future<void> _oneTapCallDriver(Map<String, dynamic> storeData) async {
    setState(() => _submitting = true);
    await ClientHelpers.playClick();

    try {
      final double storeLat =
          double.tryParse((storeData['lat'] ?? '').toString()) ?? 30.0444;
      final double storeLng =
          double.tryParse((storeData['lng'] ?? '').toString()) ?? 31.2357;

      final cfgDoc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('master')
          .get();
      final cfg = cfgDoc.data() ?? {};
      final double baseFee = double.tryParse(
              (cfg['normalBaseFare'] ?? cfg['baseFare'] ?? '20').toString()) ??
          20.0;

      final String pin = ClientHelpers.generatePin4();
      final String storeName = (storeData['name'] ?? 'متجر شريك').toString();
      final List<String> assignedDrivers =
          List<String>.from(storeData['assignedDrivers'] ?? []);
      
      await FirebaseFirestore.instance.collection('orders').add({
        'clientId': 'B2B_${widget.storeId}',
        'clientName': 'طلب تليفون - $storeName',
        'clientPhone': (storeData['phone'] ?? '').toString(),
        'serviceType': 'normal',
        'categoryName': (storeData['category'] ?? 'مطاعم').toString(),
        'vehicleType': 'bike',
        'paymentMethod': 'cash',
        'storeId': widget.storeId,
        'storeName': storeName,
        'isStoreOrder': true,
        'isDedicatedB2B': true,
        'assignedDrivers': assignedDrivers,
        'targetDriverId': assignedDrivers.isNotEmpty ? assignedDrivers.first : '',
        'storeStatus': 'ready',
        'details': _quickNoteCtrl.text.trim().isEmpty
            ? 'أوردر جاهز للاستلام من $storeName'
            : _quickNoteCtrl.text.trim(),
        'pickupAddress':
            (storeData['address'] ?? storeName).toString(),
        'pickupLat': storeLat,
        'pickupLng': storeLng,
        'dropoffAddress': 'يتم تحديده من فاتورة المتجر عند الاستلام',
        'dropoffLat': storeLat,
        'dropoffLng': storeLng,
        'distanceKm': 2.0,
        'durationMinutes': 10,
        'deliveryFee': baseFee,
        'totalPrice': baseFee,
        'deliveryPin': pin,
        'orderPhotoBase64': _receiptPhotoBase64,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      _quickNoteCtrl.clear();
      setState(() => _receiptPhotoBase64 = null);
      await ClientHelpers.playAlert();
      _snack('تم استدعاء مندوب المتجر بنجاح! كود التسليم: $pin');
    } catch (_) {
      _snack('تعذر إرسال الطلب، تأكد من الإنترنت', isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
  Future<void> _openAddProductDialog() async {
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final offerCtrl = TextEditingController();
    String? itemPhotoBase64;
    bool saving = false;
    String selectedTier = 'retail';
    
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text(
              'إضافة صنف / منتج جديد',
              style: TextStyle(color: kPrimary, fontWeight: FontWeight.bold),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم الصنف أو المنتج',
                      border: OutlineInputBorder(),
                    ),
                  ),
                    const SizedBox(height: 10),
                 TextField(
                  controller: priceCtrl,      
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'السعر (جنيه مصري)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: offerCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'سعر العرض / الخصم (اختياري)',
                    hintText: 'اتركه فارغاً إذا لم يكن هناك عرض',
                    border: OutlineInputBorder(),
                  ),
                ),
               const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: selectedTier,
                  decoration: const InputDecoration(
                    labelText: 'قسم العرض (قطاعي / جملة الجملة)',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'retail', child: Text('قطاعي (للأفراد)')),
                    DropdownMenuItem(
                        value: 'wholesale',
                        child: Text('جملة الجملة (للمحلات والتجار)')),
                  ],
                  onChanged: (v) => setSt(() => selectedTier = v ?? 'retail'),
                ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.camera_alt, size: 18),
                          label: const Text('كاميرا', style: TextStyle(fontSize: 12)),
                          onPressed: () async {
                            final img = await ImagePicker().pickImage(
                              source: ImageSource.camera,
                              imageQuality: 45,
                              maxWidth: 600,
                            );
                            if (img != null) {
                              final bytes = await File(img.path).readAsBytes();
                              setSt(() => itemPhotoBase64 = base64Encode(bytes));
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.photo_library, size: 18),
                          label: const Text('استوديو', style: TextStyle(fontSize: 12)),
                          onPressed: () async {
                            final img = await ImagePicker().pickImage(
                              source: ImageSource.gallery,
                              imageQuality: 45,
                              maxWidth: 600,
                            );
                            if (img != null) {
                              final bytes = await File(img.path).readAsBytes();
                              setSt(() => itemPhotoBase64 = base64Encode(bytes));
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                   if (itemPhotoBase64 != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        base64Decode(itemPhotoBase64!),
                        height: 110,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimary,
                  foregroundColor: Colors.white,
                ),
                onPressed: saving
                    ? null
                    : () async {
                        final nm = nameCtrl.text.trim();
                        final pr = double.tryParse(priceCtrl.text.trim()) ?? 0;
                        if (nm.isEmpty || pr <= 0) return;
                        setSt(() => saving = true);
                        await FirebaseFirestore.instance
                            .collection('stores')
                            .doc(widget.storeId)
                            .collection('menu_items')
                            .add({
                          'name': nm,
                          'price': pr,
                          'imageBase64': itemPhotoBase64 ?? '',
                          'imageUrl': '',
                          'isAvailable': true,
                          'tier': selectedTier,
                          'offerPrice': offerCtrl.text.trim(),
                          'createdAt': FieldValue.serverTimestamp(),
                        });
                        if (ctx.mounted) Navigator.pop(ctx);
                        _snack('تم إضافة الصنف بنجاح وظهر للعملاء!');
                      },
                child: Text(saving ? 'جاري الحفظ...' : 'حفظ الصنف'),
              ),
            ],
          ),
        ),
      ),
    );
  }
  
  @override
  void dispose() {
    _incomingSub?.cancel();
    _supportMsgSub?.cancel();
    _quickNoteCtrl.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance
            .collection('stores')
            .doc(widget.storeId)
            .snapshots(),
        builder: (context, storeSnap) {
           if (storeSnap.hasData &&
            (!storeSnap.data!.exists ||
                ((storeSnap.data!.data() as Map<String, dynamic>?)?['isBlocked'] ==
                    true))) {
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.clear();
            if (mounted) {
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => const ClientAuthScreen()),
                (_) => false,
              );
            }
          });
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
                 }
          final storeData =
              (storeSnap.data?.data() as Map<String, dynamic>?) ?? {};
          final String storeName =
              (storeData['name'] ?? 'متجر شريك - أسماء المصطفى').toString();

          return Scaffold(
            backgroundColor: const Color(0xFFFDF8FA),
            appBar: AppBar(
              backgroundColor: kPrimary,
              foregroundColor: Colors.white,
              title: Text(
                storeName,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.support_agent),
                  tooltip: 'الدعم الفني للإدارة',
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ClientChatScreen(
                          chatDocPath:
                              'store_support/${widget.storeId}/messages',
                          title: 'دعم المتاجر - إدارة أسماء المصطفى',
                        ),
                      ),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.logout),
                  onPressed: () async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.clear();
                    if (mounted) {
                      Navigator.pushAndRemoveUntil(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const ClientAuthScreen()),
                        (_) => false,
                      );
                    }
                  },
                ),
              ],
            ),
       body: AsmaaClientAuthWatermark(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              // 1. شريط موقع المتجر الذكي
              Container(
                margin: const EdgeInsets.only(bottom: 8),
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
                          const Text(
                            'موقع وعنوان المتجر المسجل للعملاء',
                            style: TextStyle(color: Colors.white70, fontSize: 11),
                          ),
                          Text(
                            (storeData['address'] ?? 'اضغط لتحديد موقع المتجر').toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.my_location, color: Colors.white),
                      tooltip: 'تحديث موقع المتجر الحالي (GPS)',
                      onPressed: () async {
                        final pos = await ClientHelpers.getCurrentPositionSafe();
                        if (pos == null) return;
                        final newAddr = await ClientHelpers.getAddressFromLatLng(
                          pos.latitude,
                          pos.longitude,
                        );
                        await FirebaseFirestore.instance
                            .collection('stores')
                            .doc(widget.storeId)
                            .update({
                          'lat': pos.latitude,
                          'lng': pos.longitude,
                          'address': newAddr,
                        });
                        _snack('تم تحديث موقع وعنوان المتجر بنجاح ✓');
                      },
                    ),
                  ],
                ),
              ),

              // 2. بطاقة حالة المتجر (مفتوح / مغلق) تحت الموقع مباشرة
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: storeData['isOpen'] != false ? Colors.green.shade300 : Colors.red.shade300,
                  ),
                ),
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: Colors.green,
                  secondary: Icon(
                    storeData['isOpen'] != false ? Icons.storefront : Icons.lock_clock,
                    color: storeData['isOpen'] != false ? Colors.green : Colors.red,
                  ),
                  title: Text(
                    storeData['isOpen'] != false ? 'المتجر مفتوح الآن' : 'المتجر مغلق حالياً',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: storeData['isOpen'] != false ? Colors.green.shade800 : Colors.red.shade800,
                    ),
                  ),
                  subtitle: Text(
                    storeData['isOpen'] != false
                        ? 'يظهر للعملاء ويمكنهم الطلب منك الآن'
                        : 'لن يتمكن العملاء من الطلب حتى تفتحه مرة أخرى',
                    style: const TextStyle(fontSize: 11),
                  ),
                  value: storeData['isOpen'] != false,
                  onChanged: (val) async {
                    await FirebaseFirestore.instance
                        .collection('stores')
                        .doc(widget.storeId)
                        .update({'isOpen': val});
                    _snack(val ? 'تم فتح المتجر للعملاء ✓' : 'تم إغلاق المتجر مؤقتاً');
                  },
                ),
              ),
                          if (storeData['contractBase64'] != null &&
                storeData['contractBase64'].toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kPrimary,
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: kPrimary),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.description),
                    label: const Text(
                      'معاينة نسخة العقد / العهدة الموقعة مع الإدارة',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    onPressed: () {
                      showDialog(
                        context: context,
                        builder: (_) => Dialog(
                          child: InteractiveViewer(
                            child: Image.memory(
                              base64Decode(storeData['contractBase64'].toString()),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: kPrimary.withOpacity(0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.card_giftcard, color: kPrimary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'كود دعوة المتجر الموحد',
                            style: TextStyle(fontSize: 11, color: Colors.black54),
                          ),
                          Text(
                            '${storeData['referralCode'] ?? 'Asmaa_Elmostafa_3112${widget.storeId.length >= 4 ? widget.storeId.substring(widget.storeId.length - 4) : widget.storeId}'}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: kPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            // لوحة الحسابات المالية والمديونية ونوع المناديب ونطاق المتجر
              Builder(builder: (_) {
                final bool isOpenRepublic = storeData['isOpenRepublic'] != false;
                final double debtAmount = ((storeData['debtAmount'] ?? 0) as num).toDouble();
                final List<dynamic> assignedDrivers = (storeData['assignedDrivers'] as List?) ?? [];

                return StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('orders')
                      .where('storeId', isEqualTo: widget.storeId)
                      .snapshots(),
                  builder: (context, ordSnap) {
                    final allOrders = ordSnap.data?.docs ?? [];
                    double totalOrdersSum = 0;
                    double totalAdminComm = 0;
                    int completedCount = 0;

                    for (final doc in allOrders) {
                      final o = doc.data() as Map<String, dynamic>;
                      if (o['status'] == 'completed' || o['status'] == 'delivered') {
                        completedCount++;
                        final p = ((o['totalPrice'] ?? o['deliveryFee'] ?? 0) as num).toDouble();
                        final c = ((o['storeCommissionAmount'] ?? 0) as num).toDouble();
                        totalOrdersSum += p;
                        totalAdminComm += c;
                      }
                    }
                    final double storeNet = (totalOrdersSum - totalAdminComm).clamp(0, 999999);

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: kPrimary.withOpacity(0.3)),
                        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'الحسابات المالية والمديونية',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: kPrimary),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: assignedDrivers.isNotEmpty ? Colors.blue.shade100 : Colors.purple.shade100,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  assignedDrivers.isNotEmpty ? 'مناديب خاصة بالمتجر' : 'مناديب تطبيق أسماء',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                          const Divider(),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              Column(children: [
                                Text('$completedCount', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                const Text('أوردرات مكتملة', style: TextStyle(fontSize: 10, color: Colors.black54)),
                              ]),
                              Column(children: [
                                Text('${storeNet.toInt()} ج', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.green)),
                                const Text('صافي المتجر', style: TextStyle(fontSize: 10, color: Colors.black54)),
                              ]),
                              Column(children: [
                                Text('${totalAdminComm.toInt()} ج', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.orange)),
                                const Text('عمولة الإدارة', style: TextStyle(fontSize: 10, color: Colors.black54)),
                              ]),
                              Column(children: [
                                Text('${debtAmount.toInt()} ج', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.red)),
                                const Text('المديونية عليك', style: TextStyle(fontSize: 10, color: Colors.black54)),
                              ]),
                            ],
                          ),
                          const Divider(),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            activeColor: kPrimary,
                            title: const Text('نطاق البيع: مفتوح لكل الجمهورية', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                            subtitle: Text(
                              isOpenRepublic ? 'متجرك متاح للطلب من جميع محافظات مصر' : 'متجرك متاح داخل محافظتك فقط',
                              style: const TextStyle(fontSize: 11),
                            ),
                            value: isOpenRepublic,
                            onChanged: (val) async {
                              await FirebaseFirestore.instance.collection('stores').doc(widget.storeId).update({'isOpenRepublic': val});
                            },
                          ),
                        ],
                      ),
                    );
                  },
                );
              }),
              // إدارة أصناف ومنتجات المتجر (تظهر للعملاء مباشرة)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'أصنافي ومنتجاتي (منيو المتجر)',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: kPrimary),
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: kPrimary, foregroundColor: Colors.white),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('إضافة صنف'),
                          onPressed: _openAddProductDialog,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('stores')
                          .doc(widget.storeId)
                          .collection('menu_items')
                          .snapshots(),
                      builder: (context, menuSnap) {
                        final menuDocs = menuSnap.data?.docs ?? [];
                        if (menuDocs.isEmpty) {
                          return const Padding(
                            padding: EdgeInsets.all(10),
                            child: Text(
                              'لم تضف أي أصناف بعد. اضغط "إضافة صنف" لرفع منتجاتك بالصور والأسعار.',
                              style: TextStyle(fontSize: 12, color: Colors.black54),
                            ),
                          );
                        }
                        return Column(
                          children: menuDocs.map((mDoc) {
                            final m = mDoc.data() as Map<String, dynamic>;
                            final String imgB64 = (m['imageBase64'] ?? '').toString();
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: imgB64.isNotEmpty
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: Image.memory(base64Decode(imgB64), width: 44, height: 44, fit: BoxFit.cover),
                                    )
                                  : const CircleAvatar(
                                      backgroundColor: kPrimary,
                                      child: Icon(Icons.fastfood, color: Colors.white, size: 18),
                                    ),
                              title: Text((m['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              subtitle: Text('${m['price'] ?? 0} ج.م', style: const TextStyle(color: kPrimary, fontWeight: FontWeight.bold)),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                onPressed: () => mDoc.reference.delete(),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ),
              ),

                  // 2. استدعاء مندوب بضغطة زر واحدة (لأوردرات التليفون بدون كتابة)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(color: Colors.black12, blurRadius: 5)
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'طلب مندوب المتجر بضغطة واحدة',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: kPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'لأوردرات التليفون الجاهزة - لا حاجة لكتابة أي بيانات',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 58,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kAccent,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            icon: const Icon(Icons.delivery_dining, size: 30),
                            label: _submitting
                                ? const CircularProgressIndicator(
                                    color: Colors.white)
                                : const Text(
                                    'اطلب مندوب المتجر فوراً',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                            onPressed: _submitting
                                ? null
                                : () => _oneTapCallDriver(storeData),
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            side: const BorderSide(color: kPrimary),
                          ),
                          icon: const Icon(Icons.camera_alt, color: kPrimary),
                          label: Text(
                            _receiptPhotoBase64 == null
                                ? 'تصوير الفاتورة / العنوان بالكاميرا'
                                : 'تم تصوير الفاتورة ✓',
                            style: const TextStyle(
                              color: kPrimary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () async {
                            final img = await ImagePicker().pickImage(
                              source: ImageSource.camera,
                              imageQuality: 45,
                              maxWidth: 700,
                            );
                            if (img != null && mounted) {
                              final bytes = await File(img.path).readAsBytes();
                              setState(() => _receiptPhotoBase64 =
                                  base64Encode(bytes));
                            }
                          },
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _quickNoteCtrl,
                          decoration: const InputDecoration(
                            hintText: 'ملاحظة سريعة اختيارية (مثلاً: 2 أوردر)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // 3. متابعة الأوردرات الجارية + الخريطة + الشات الداخلي مع المندوب والعميل
                  const Text(
                    'الأوردرات الجارية (تتبع وشات مباشر):',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: kPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('orders')
                        .where('storeId', isEqualTo: widget.storeId)
                        .where('status', whereIn: [
                      'pending',
                      'accepted',
                      'arrived_store',
                      'in_progress',
                      'arrived_client'
                    ]).snapshots(),
                    builder: (context, activeSnap) {
                      final list = activeSnap.data?.docs ?? [];
                      if (list.isEmpty) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('لا توجد أوردرات نشطة حالياً'),
                          ),
                        );
                      }
                      return Column(
                        children: list.map((d) {
                          final o = d.data() as Map<String, dynamic>;
                          final bool hasDriver = o['driverId'] != null;
                          final bool hasClientPhone =
                              (o['clientPhone'] ?? '').toString().isNotEmpty;
                          final double tot =
                              ((o['totalPrice'] ?? o['deliveryFee'] ?? 0) as num)
                                  .toDouble();
                          final double adm =
                              ((o['storeCommissionAmount'] ?? 0) as num)
                                  .toDouble();
                          final double net = (tot - adm).clamp(0, 999999);
                                                   return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${o['clientName'] ?? ''}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: Colors.amber.shade200,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          'كود: ${o['deliveryPin'] ?? ''}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'المندوب: ${o['driverName'] ?? 'في انتظار قبول المندوب...'}',
                                    style: TextStyle(
                                      color: hasDriver
                                          ? Colors.green.shade800
                                          : Colors.orange.shade800,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'الحساب: الإجمالي ${tot.toInt()} ج | عمولة الإدارة ${adm.toInt()} ج | صافي المتجر ${net.toInt()} ج',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.black87,
                                    ),
                                  ),
                                                                        if ((o['details'] ?? '')
                                          .toString()
                                          .trim()
                                          .isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: Colors.amber.shade50,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                                color: Colors.amber.shade300),
                                          ),
                                          child: Text(
                                            'الأصناف المطلوبة:\n${o['details']}',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.black87,
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (o['storeStatus'] != 'ready') ...[
                                        const SizedBox(height: 8),
                                        SizedBox(
                                          width: double.infinity,
                                          child: ElevatedButton.icon(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  Colors.green.shade700,
                                              foregroundColor: Colors.white,
                                            ),
                                            icon: const Icon(Icons.check_circle,
                                                size: 18),
                                            label: const Text(
                                                'تم تجهيز الأوردر (جاهز للمندوب)'),
                                            onPressed: () async {
                                              await d.reference.update({
                                                'storeStatus': 'ready',
                                              });
                                              _snack(
                                                  'تم إشعار المندوب والعميل بأن الأوردر جاهز ✅');
                                            },
                                          ),
                                        ),
                                      ],
                                  
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      if (o['driverLat'] != null &&
                                          o['driverLng'] != null)
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                Colors.blue.shade800,
                                            foregroundColor: Colors.white,
                                          ),
                                          icon:
                                              const Icon(Icons.map, size: 16),
                                          label: const Text('تتبع على الخريطة'),
                                          onPressed: () =>
                                              ClientHelpers.openGoogleMapsTrack(
                                            (o['driverLat'] as num).toDouble(),
                                            (o['driverLng'] as num).toDouble(),
                                          ),
                                        ),
                                      if (hasDriver)
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: kPrimary,
                                            foregroundColor: Colors.white,
                                          ),
                                          icon:
                                              const Icon(Icons.chat, size: 16),
                                          label: const Text('شات المندوب'),
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    ClientChatScreen(
                                                  chatDocPath:
                                                      'orders/${d.id}/messages',
                                                  title:
                                                      'محادثة المندوب ${o['driverName'] ?? ''}',
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      if (hasDriver &&
                                          (o['driverPhone'] ?? '')
                                              .toString()
                                              .isNotEmpty)
                                        OutlinedButton.icon(
                                          icon: const Icon(Icons.call,
                                              color: Colors.green, size: 16),
                                          label: const Text('اتصال بالمندوب'),
                                          onPressed: () =>
                                              ClientHelpers.callPhone(
                                                  o['driverPhone']),
                                        ),
                                      if (hasClientPhone &&
                                          !(o['clientId'] ?? '')
                                              .toString()
                                              .startsWith('B2B_'))
                                        OutlinedButton.icon(
                                          icon: const Icon(Icons.call,
                                              color: Colors.green, size: 16),
                                          label: const Text('اتصال بالعميل'),
                                          onPressed: () =>
                                              ClientHelpers.callPhone(
                                                  o['clientPhone']),
                                        ),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.red,
                                          side: const BorderSide(
                                              color: Colors.red),
                                        ),
                                        icon: const Icon(Icons.cancel, size: 16),
                                        label: const Text('إلغاء الأوردر'),
                                        onPressed: () async {
                                          await d.reference.update({
                                            'status': 'cancelled',
                                            'cancelledBy': 'store',
                                          });
                                          _snack('تم إلغاء الأوردر بنجاح');
                                        },
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  }
}
 
