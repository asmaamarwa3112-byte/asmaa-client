import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'main.dart';
import 'client_screens.dart';

class RideBookingWidget extends StatefulWidget {
  final String uid, zone;
  final Map<String, dynamic> user;
  final bool hasDiscount;
  const RideBookingWidget({super.key, required this.uid, required this.user, required this.zone, required this.hasDiscount});

  @override
  State<RideBookingWidget> createState() => _RideBookingWidgetState();
}

class _RideBookingWidgetState extends State<RideBookingWidget> {
  final _fromCtrl = TextEditingController();
  final _toCtrl = TextEditingController();
  final _kmCtrl = TextEditingController(text: "3");
  double _lat = 30.0131, _lng = 31.3189;

  Future<void> _pinGps() async {
    AppHelper.playClick();
    try {
      LocationPermission p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      Position pos = await Geolocator.getCurrentPosition();
      setState(() {
        _lat = pos.latitude;
        _lng = pos.longitude;
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم تثبيت دبوس موقعك بنجاح")));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    double km = double.tryParse(_kmCtrl.text) ?? 3.0;
    double price = PricingEngine.calcRidePrice(km, widget.hasDiscount);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          const Text("وصلني مشوار (25ج لأول 3 كم + 5ج لكل كم إضافي)", style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFE65100))),
          const SizedBox(height: 12),
          TextField(controller: _fromCtrl, decoration: const InputDecoration(labelText: "نقطة الانطلاق (أو اضغط تثبيت الدبوس)", border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _toCtrl, decoration: const InputDecoration(labelText: "الوجهة (رايح فين؟)", border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(
            controller: _kmCtrl,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: "المسافة التقديرية بالكيلومتر (شاملة تحرك الكابتن)", border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.push_pin, color: Colors.red), label: const Text("تثبيت دبوس GPS"), onPressed: _pinGps)),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.map, color: Colors.blue),
                  label: const Text("فتح الخريطة"),
                  onPressed: () async {
                    final u = Uri.parse('https://google.com');
                    if (await canLaunchUrl(u)) await launchUrl(u, mode: LaunchMode.externalApplication);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text("التكلفة الإجمالية: ${price.toStringAsFixed(0)} ج.م (نقدي)", style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.green)),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () async {
                AppHelper.playClick();
                if (_toCtrl.text.isEmpty) return;
                double adminProfit = price * 0.20;
                await FirebaseFirestore.instance.collection('orders').add({
                  'clientId': widget.uid,
                  'clientName': widget.user['name'] ?? '',
                  'clientPhone': widget.user['phone'] ?? '',
                  'type': 'وصلني مشوار',
                  'storeName': 'مشوار إلى ${_toCtrl.text.trim()}',
                  'zoneName': widget.zone,
                  'details': 'من: ${_fromCtrl.text} -> إلى: ${_toCtrl.text} (${km} كم)',
                  'clientPrice': price,
                  'driverEarnings': price - adminProfit,
                  'adminProfit': adminProfit,
                  'dropLat': _lat,
                  'dropLng': _lng,
                  'status': 'pending',
                  'createdAt': FieldValue.serverTimestamp(),
                });
                await FirebaseFirestore.instance.collection('users').doc(widget.uid).update({'ordersCount': FieldValue.increment(1)});
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم طلب المشوار بنجاح!")));
              },
              child: const Text("تأكيد طلب المشوار"),
            ),
          ),
        ],
      ),
    );
  }
}

class CustomOrderWidget extends StatelessWidget {
  final String uid, zone;
  final Map<String, dynamic> user;
  final bool hasDiscount;
  const CustomOrderWidget({super.key, required this.uid, required this.user, required this.zone, required this.hasDiscount});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: ElevatedButton.icon(
          icon: const Icon(Icons.shopping_bag),
          label: const Text("اطلب أي حاجة من أي مكان (تبدأ من 40 ج.م)"),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OrderConfirmScreen(uid: uid, user: user, zone: zone, type: "اطلب أي حاجة", storeName: "طلب خاص", storeLat: 30.0131, storeLng: 31.3189, hasDiscount: hasDiscount))),
        ),
      ),
    );
  }
}

class OrderConfirmScreen extends StatefulWidget {
  final String uid, zone, type, storeName;
  final Map<String, dynamic> user;
  final double storeLat, storeLng;
  final bool hasDiscount;
  const OrderConfirmScreen({super.key, required this.uid, required this.user, required this.zone, required this.type, required this.storeName, required this.storeLat, required this.storeLng, required this.hasDiscount});

  @override
  State<OrderConfirmScreen> createState() => _OrderConfirmScreenState();
}

class _OrderConfirmScreenState extends State<OrderConfirmScreen> {
  final _details = TextEditingController();
  double _lat = 30.0131, _lng = 31.3189;
  double _km = 2.0;

  Future<void> _locateMe() async {
    AppHelper.playClick();
    try {
      LocationPermission p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      Position pos = await Geolocator.getCurrentPosition();
      setState(() {
        _lat = pos.latitude;
        _lng = pos.longitude;
        _km = PricingEngine.distanceKm(widget.storeLat, widget.storeLng, _lat, _lng) + 1.0;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    double price = PricingEngine.calcOrderPrice(_km, widget.hasDiscount);
    return Scaffold(
      appBar: AppBar(title: Text(widget.storeName)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(controller: _details, maxLines: 4, decoration: const InputDecoration(labelText: "اكتب طلبك وعنوانك بالتفصيل", border: OutlineInputBorder())),
            const SizedBox(height: 12),
            ElevatedButton.icon(icon: const Icon(Icons.my_location), label: const Text("تثبيت موقعي بالدبوس وحساب المسافة"), onPressed: _locateMe),
            const SizedBox(height: 12),
            Text("المسافة التقديرية: ${_km.toStringAsFixed(1)} كم", style: const TextStyle(fontWeight: FontWeight.bold)),
            Text("إجمالي التوصيل: ${price.toStringAsFixed(0)} ج.م (نقدي)", style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.green)),
            const Text("للدفع إنستاباي أو محفظة كاش يتم التنسيق مع الكابتن", style: TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  AppHelper.playClick();
                  if (_details.text.isEmpty) return;
                  double adminProfit = price * 0.20;
                  await FirebaseFirestore.instance.collection('orders').add({
                    'clientId': widget.uid,
                    'clientName': widget.user['name'] ?? '',
                    'clientPhone': widget.user['phone'] ?? '',
                    'type': widget.type,
                    'storeName': widget.storeName,
                    'zoneName': widget.zone,
                    'details': _details.text.trim(),
                    'clientPrice': price,
                    'driverEarnings': price - adminProfit,
                    'adminProfit': adminProfit,
                    'dropLat': _lat,
                    'dropLng': _lng,
                    'status': 'pending',
                    'createdAt': FieldValue.serverTimestamp(),
                  });
                  await FirebaseFirestore.instance.collection('users').doc(widget.uid).update({'ordersCount': FieldValue.increment(1)});
                  if (mounted) {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("تم إرسال طلبك بنجاح!")));
                  }
                },
                child: const Text("إرسال الطلب الآن"),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MyOrdersScreen extends StatelessWidget {
  final String uid;
  const MyOrdersScreen({super.key, required this.uid});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
