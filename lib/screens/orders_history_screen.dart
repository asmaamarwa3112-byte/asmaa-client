import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/client_helpers.dart';
import 'map_picker_screen.dart';

class OrdersHistoryScreen extends StatefulWidget {
  const OrdersHistoryScreen({super.key});

  @override
  State<OrdersHistoryScreen> createState() => _OrdersHistoryScreenState();
}

class _OrdersHistoryScreenState extends State<OrdersHistoryScreen> {
  String _clientPhone = '';
  String _clientUid = '';

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    _clientUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final profile = await ClientHelpers.loadClientProfile();
    if (!mounted) return;
    setState(() => _clientPhone = (profile['phone'] ?? '').toString());
  }

  Future<void> _cancelOrder(String orderId) async {
    await ClientHelpers.playSound();
    try {
      await FirebaseFirestore.instance.collection('orders').doc(orderId).update({
        'status': 'cancelled',
        'cancelledAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إلغاء الطلب بنجاح'), backgroundColor: Colors.orange),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر إلغاء الطلب: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _callDriver(String phone) async {
    await ClientHelpers.playSound();
    final uri = Uri(scheme: 'tel', path: phone);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _showFullInvoice(String imageUrl, double amount) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: const Color(0xFF1E1E1E),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppBar(
                backgroundColor: const Color(0xFF121212),
                title: Text('صورة الفاتورة (${amount.toStringAsFixed(0)} ج.م)', style: const TextStyle(color: Colors.amber, fontSize: 15)),
                leading: IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(ctx)),
              ),
              InteractiveViewer(
                child: Image.network(imageUrl, fit: BoxFit.contain),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _statusArabic(String status) {
    switch (status) {
      case 'pending':
        return 'قيد الانتظار (جاري البحث عن كابتن)';
      case 'accepted':
        return 'تم قبول الطلب والكابتن في الطريق';
      case 'picked_up':
        return 'تم استلام الطلب وجاري التوصيل إليك';
      case 'completed':
      case 'delivered':
        return 'تم التوصيل بنجاح';
      case 'cancelled':
        return 'ملغي';
      default:
        return status;
    }
  }
  @override
  Widget build(BuildContext context) {
    final query = _clientPhone.isNotEmpty
        ? FirebaseFirestore.instance.collection('orders').where('clientPhone', isEqualTo: _clientPhone)
        : FirebaseFirestore.instance.collection('orders').where('clientId', isEqualTo: _clientUid);

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('سجل وتتبّع طلباتي'),
        backgroundColor: const Color(0xFF1E1E1E),
        foregroundColor: const Color(0xFFFFB300),
      ),
      body: (_clientPhone.isEmpty && _clientUid.isEmpty)
          ? const Center(
              child: Text('لم تقم بإرسال أي طلبات بعد', style: TextStyle(color: Colors.white70, fontSize: 16)),
            )
          : StreamBuilder<QuerySnapshot>(
              stream: query.snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('خطأ: ${snapshot.error}', style: const TextStyle(color: Colors.red)));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator(color: Color(0xFFE65100)));
                }
                final docs = snapshot.data!.docs;
                if (docs.isEmpty) {
                  return const Center(child: Text('لا توجد طلبات مسجلة حالياً', style: TextStyle(color: Colors.white70)));
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final data = doc.data() as Map<String, dynamic>;
                    final status = (data['status'] ?? 'pending').toString();
                    final isPending = status == 'pending';
                    final isActive = status == 'accepted' || status == 'picked_up';
                    final driverPhone = (data['driverPhone'] ?? '').toString();
                    final driverName = (data['driverName'] ?? 'كابتن أسماء المصطفى').toString();

                    final deliveryFee = ((data['finalDeliveryFee'] ?? data['deliveryPrice'] ?? data['estimatedPrice'] ?? 0) as num).toDouble();
                    final invoiceAmount = ((data['invoiceAmount'] ?? 0) as num).toDouble();
                    final invoiceUrl = (data['invoiceImageUrl'] ?? '').toString();
                    final grandTotal = deliveryFee + invoiceAmount;

                    return Card(
                      color: const Color(0xFF1E1E1E),
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: isPending ? const Color(0xFFE65100) : Colors.grey.shade800),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  data['category'] ?? 'طلب توصيل',
                                  style: const TextStyle(color: Color(0xFFFFB300), fontSize: 18, fontWeight: FontWeight.bold),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: status == 'cancelled' ? Colors.red.withOpacity(0.2) : Colors.green.withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'التوصيل: ${deliveryFee.toStringAsFixed(0)} ج.م',
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'الحالة: ${_statusArabic(status)}',
                              style: TextStyle(
                                color: status == 'cancelled' ? Colors.redAccent : Colors.lightGreenAccent,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (isActive)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text('الكابتن: $driverName', style: const TextStyle(color: Colors.amber, fontSize: 13)),
                              ),
                            const SizedBox(height: 6),
                            Text('التفاصيل: ${data['details'] ?? ''}', style: const TextStyle(color: Colors.white70)),

                            // عرض فاتورة المشتريات المرسلة من المندوب
                            if (invoiceAmount > 0 || invoiceUrl.isNotEmpty) ...[
                              const Divider(color: Colors.white12, height: 20),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.amber.withOpacity(0.4)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text('فاتورة المشتريات (من المندوب):', style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 13)),
                                        Text('${invoiceAmount.toStringAsFixed(0)} ج.م', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text('الإجمالي المطلوب نقداً:', style: TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold, fontSize: 14)),
                                        Text('${grandTotal.toStringAsFixed(0)} ج.م', style: const TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold, fontSize: 16)),
                                      ],
                                    ),
                                    if (invoiceUrl.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      InkWell(
                                        onTap: () => _showFullInvoice(invoiceUrl, invoiceAmount),
                                        child: Row(
                                          children: const [
                                            Icon(Icons.image, color: Colors.amber, size: 18),
                                            SizedBox(width: 6),
                                            Text('اضغط لعرض صورة الفاتورة', style: TextStyle(color: Colors.amber, decoration: TextDecoration.underline, fontSize: 12)),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),

                            if (isPending)
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  onPressed: () => _cancelOrder(doc.id),
                                  icon: const Icon(Icons.cancel),
                                  label: const Text('إلغاء الطلب الآن'),
                                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade800, foregroundColor: Colors.white),
                                ),
                              ),

                            if (isActive)
                              Row(
                                children: [
                                  if (driverPhone.isNotEmpty)
                                    Expanded(
                                      child: ElevatedButton.icon(
                                        onPressed: () => _callDriver(driverPhone),
                                        icon: const Icon(Icons.call, size: 18),
                                        label: const Text('اتصال بالكابتن'),
                                        style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade700, foregroundColor: Colors.white),
                                      ),
                                    ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            final dLat = (data['driverLat'] ?? data['dropLat'] ?? 30.0444).toDouble();
                            final dLng = (data['driverLng'] ?? data['dropLng'] ?? 31.2357).toDouble();
                            ClientHelpers.openExternalMap(dLat, dLng);
                          },
                                                
                      icon: const Icon(Icons.map, color: Colors.green),
                      onPressed: () {
                        final lat = d['dropLat'] ?? d['pickupLat'];
                        final lng = d['dropLng'] ?? d['pickupLng'];
                        if (lat != null && lng != null) {
                          ClientHelpers.openExternalMap((lat as num).toDouble(), (lng as num).toDouble());
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  ),
);
}
}
