import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/client_helpers.dart';

class OrdersHistoryScreen extends StatefulWidget {
  const OrdersHistoryScreen({super.key});

  @override
  State<OrdersHistoryScreen> createState() => _OrdersHistoryScreenState();
}

class _OrdersHistoryScreenState extends State<OrdersHistoryScreen> {
  String _clientPhone = '';

  @override
  void initState() {
    super.initState();
    _loadPhone();
  }

  Future<void> _loadPhone() async {
    final profile = await ClientHelpers.loadClientProfile();
    if (!mounted) return;
    setState(() => _clientPhone = profile['phone'] ?? '');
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
        const SnackBar(
          content: Text('تم إلغاء الطلب بنجاح'),
          backgroundColor: Colors.orange,
        ),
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
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  String _statusArabic(String status) {
    switch (status) {
      case 'pending':
        return 'قيد الانتظار (جاري البحث عن كابتن)';
      case 'accepted':
        return 'تم قبول الطلب والكابتن في الطريق';
      case 'completed':
        return 'تم التوصيل بنجاح';
      case 'cancelled':
        return 'ملغي';
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('سجل وتتبّع طلباتي'),
        backgroundColor: const Color(0xFF1E1E1E),
        foregroundColor: const Color(0xFFFFB300),
      ),
      body: _clientPhone.isEmpty
          ? const Center(
              child: Text(
                'لم تقم بإرسال أي طلبات بعد من هذا الهاتف',
                style: TextStyle(color: Colors.white70, fontSize: 16),
              ),
            )
          : StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('orders')
                  .where('clientPhone', isEqualTo: _clientPhone)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Text('خطأ: ${snapshot.error}',
                        style: const TextStyle(color: Colors.red)),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(
                      child: CircularProgressIndicator(color: Color(0xFFE65100)));
                }
                final docs = snapshot.data!.docs;
                if (docs.isEmpty) {
                  return const Center(
                    child: Text('لا توجد طلبات مسجلة لرقمك حالياً',
                        style: TextStyle(color: Colors.white70)),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final data = doc.data() as Map<String, dynamic>;
                    final status = data['status'] ?? 'pending';
                    final isPending = status == 'pending';
                    final driverPhone = data['driverPhone'] ?? '';

                    return Card(
                      color: const Color(0xFF1E1E1E),
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isPending
                              ? const Color(0xFFE65100)
                              : Colors.grey.shade800,
                        ),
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
                                  style: const TextStyle(
                                    color: Color(0xFFFFB300),
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: status == 'cancelled'
                                        ? Colors.red.withOpacity(0.2)
                                        : Colors.green.withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${data['finalDeliveryFee'] ?? data['estimatedPrice'] ?? 0} ج.م',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'الحالة: ${_statusArabic(status)}',
                              style: TextStyle(
                                color: status == 'cancelled'
                                    ? Colors.redAccent
                                    : Colors.lightGreenAccent,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'التفاصيل: ${data['details'] ?? ''}',
                              style: const TextStyle(color: Colors.white70),
                            ),
                            const SizedBox(height: 12),

                            // زر إلغاء الطلب يظهر بوضوح طالما الطلب قيد الانتظار
                            if (isPending)
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  onPressed: () => _cancelOrder(doc.id),
                                  icon: const Icon(Icons.cancel),
                                  label: const Text('إلغاء الطلب الآن'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.red.shade800,
                                    foregroundColor: Colors.white,
                                  ),
                                ),
                              ),

                            // زر الاتصال بالكابتن عند قبول الطلب
                            if (status == 'accepted' && driverPhone.isNotEmpty)
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  onPressed: () => _callDriver(driverPhone),
                                  icon: const Icon(Icons.phone_in_talk),
                                  label: Text(
                                      'اتصال بالكابتن (${data['driverName'] ?? ''})'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.green.shade700,
                                    foregroundColor: Colors.white,
                                  ),
                                ),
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
}
