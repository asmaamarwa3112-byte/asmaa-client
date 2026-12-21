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
                  StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('orders')
                        .where('storeId', isEqualTo: widget.storeId)
                        .where('storeStatus', isEqualTo: 'preparing')
                        .snapshots(),
                    builder: (context, incSnap) {
                      final incDocs = incSnap.data?.docs ?? [];
                      if (incDocs.isEmpty) return const SizedBox.shrink();

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade100,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: Colors.amber.shade700, width: 1.5),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.notifications_active,
                                    color: kPrimary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'طلبات جديدة من تطبيق العميل (${incDocs.length}) - يرجى التجهيز:',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: kPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...incDocs.map((d) {
                            final o = d.data() as Map<String, dynamic>;
                            final String photoB64 =
                                (o['orderPhotoBase64'] ?? '').toString();
                            return Card(
                              color: Colors.white,
                              elevation: 3,
                              margin: const EdgeInsets.only(bottom: 10),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'العميل: ${o['clientName'] ?? ''} (${o['clientPhone'] ?? ''})',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15),
                                    ),
                                    Text('الطلبات: ${o['details'] ?? ''}'),
                                    Text(
                                        'العنوان: ${o['dropoffAddress'] ?? ''}'),
                                    if (photoB64.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Image.memory(
                                          base64Decode(photoB64),
                                          height: 140,
                                          width: double.infinity,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: kPrimary,
                                            foregroundColor: Colors.white,
                                          ),
                                          icon: const Icon(Icons.chat, size: 18),
                                          label: const Text('شات مع العميل'),
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    ClientChatScreen(
                                                  chatDocPath:
                                                      'orders/${d.id}/messages',
                                                  title:
                                                      'محادثة العميل ${o['clientName'] ?? ''}',
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                        if ((o['clientPhone'] ?? '')
                                            .toString()
                                            .isNotEmpty)
                                          OutlinedButton.icon(
                                            icon: const Icon(Icons.call,
                                                color: Colors.green, size: 18),
                                            label: const Text('اتصال بالعميل'),
                                            onPressed: () =>
                                                ClientHelpers.callPhone(
                                                    o['clientPhone']),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    SizedBox(
                                      width: double.infinity,
                                      height: 46,
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              Colors.green.shade700,
                                          foregroundColor: Colors.white,
                                        ),
                                        icon: const Icon(Icons.check_circle),
                                        label: const Text(
                                          'تم التجهيز (استدعاء مندوب المتجر الآن)',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold),
                                        ),
                                        onPressed: () async {
                                          await d.reference.update({
                                            'storeStatus': 'ready',
                                          });
                                          await ClientHelpers.playAlert();
                                          _snack(
                                              'تم إرسال إشعار لمندوب المتجر للاستلام فوراً!');
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                          const Divider(height: 24),
                        ],
                      );
                    },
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
                                    'المندوب: ${o['driverName'] ?? 'في انتظار قبول مندوب المتجر...'}',
                                    style: TextStyle(
                                      color: hasDriver
                                          ? Colors.green.shade800
                                          : Colors.orange.shade800,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12.5,
                                    ),
                                  ),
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
                                      if (hasClientPhone)
                                        OutlinedButton.icon(
                                          icon: const Icon(Icons.call,
                                              color: Colors.green, size: 16),
                                          label: const Text('اتصال بالعميل'),
                                          onPressed: () =>
                                              ClientHelpers.callPhone(
                                                  o['clientPhone']),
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
