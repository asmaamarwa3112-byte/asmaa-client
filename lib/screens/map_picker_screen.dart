import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../utils/client_helpers.dart';

class MapPickerScreen extends StatefulWidget {
  final LatLng? initialLocation;
  final LatLng? captainLocation; // في حال كان هناك كابتن مرتبط بالطلب

  const MapPickerScreen({
    super.key,
    this.initialLocation,
    this.captainLocation,
  });

  @override
  State<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends State<MapPickerScreen> {
  final MapController _mapController = MapController();

  // الموقع الافتراضي: مدينة نصر - القاهرة
  LatLng _currentCenter = const LatLng(30.0561, 31.3301);

  LatLng? _captainLatLng;
  LatLng? _firstDestination; // الوجهة الأولى (الاستلام)
  LatLng? _lastDestination;  // الوجهة الأخيرة (التسليم)

  String _firstAddress = 'حرّك الخريطة لتحديد الوجهة الأولى (الاستلام)';
  String _lastAddress = 'لم يتم تحديد الوجهة الأخيرة (التسليم) بعد';
  String _livePinAddress = 'جاري تحديد المنطقة والشارع...';

  // وضع التحديد الحالي: 1 = الوجهة الأولى، 2 = الوجهة الأخيرة
  int _selectingStep = 1;

  // بيانات المسافة والتسعير
  double _captainToFirstKm = 0.0;
  double _firstToLastKm = 0.0;
  double _totalDistanceKm = 0.0;
  double _estimatedPrice = 0.0;
  List<LatLng> _routePoints = [];

  // إعدادات التسعير من الإدارة
  double _baseFare = 20.0;
  double _pricePerKm = 5.0;

  bool _isDarkMap = true;
  bool _isCalculating = false;
  Timer? _geocodeDebounce;

  @override
  void initState() {
    super.initState();
    if (widget.initialLocation != null) {
      _currentCenter = widget.initialLocation!;
    }
    _captainLatLng = widget.captainLocation;
    _loadPricingAndNearestCaptain();
    _initUserLocation();
  }

  @override
  void dispose() {
    _geocodeDebounce?.cancel();
    super.dispose();
  }

  /// جلب تسعيرة التوصيل من الإدارة + موقع أقرب كابتن متاح
  Future<void> _loadPricingAndNearestCaptain() async {
    try {
      final settingsDoc = await FirebaseFirestore.instance
          .collection('settings')
          .doc('pricing')
          .get();

      if (settingsDoc.exists && settingsDoc.data() != null) {
        final data = settingsDoc.data()!;
        setState(() {
          _baseFare = (data['baseFare'] as num?)?.toDouble() ?? 20.0;
          _pricePerKm = (data['pricePerKm'] as num?)?.toDouble() ?? 5.0;
        });
      }

      // إذا لم يُمرر موقع كابتن، نبحث عن أقرب كابتن متصل (Online)
      if (_captainLatLng == null) {
        final captainsSnap = await FirebaseFirestore.instance
            .collection('captains')
            .where('isOnline', isEqualTo: true)
            .limit(10)
            .get();

        if (captainsSnap.docs.isNotEmpty) {
          double minKm = double.infinity;
          LatLng? nearest;
          for (final doc in captainsSnap.docs) {
            final d = doc.data();
            final lat = (d['lat'] ?? d['latitude']) as num?;
            final lng = (d['lng'] ?? d['longitude']) as num?;
            if (lat != null && lng != null) {
              final capLoc = LatLng(lat.toDouble(), lng.toDouble());
              final dist = ClientHelpers.calculateApproxRoadDistanceKm(
                capLoc,
                _currentCenter,
              );
              if (dist < minKm) {
                minKm = dist;
                nearest = capLoc;
              }
            }
          }
          if (nearest != null && mounted) {
            setState(() => _captainLatLng = nearest);
          }
        }
      }
    } catch (_) {}
  }

  /// تحديد موقع العميل الحالي عبر GPS
  Future<void> _initUserLocation() async {
    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.whileInUse ||
          perm == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
        );
        final userLatLng = LatLng(pos.latitude, pos.longitude);
        if (mounted) {
          setState(() => _currentCenter = userLatLng);
          _mapController.move(userLatLng, 15.5);
          _reverseGeocode(userLatLng);
        }
      } else {
        _reverseGeocode(_currentCenter);
      }
    } catch (_) {
      _reverseGeocode(_currentCenter);
    }
  }

  /// تحويل الإحداثيات إلى اسم منطقة وشارع واضح باللغة العربية
  Future<void> _reverseGeocode(LatLng point) async {
    try {
      final url = Uri.parse(
        'https://openstreetmap.org{point.latitude}&lon=${point.longitude}&accept-language=ar',
      );
      final res = await http.get(
        url,
        headers: {'User-Agent': 'AsmaaClientApp/1.0'},
      ).timeout(const Duration(seconds: 5));

      if (res.statusCode == 200 && mounted) {
        final data = json.decode(res.body);
        final addr = data['address'] as Map<String, dynamic>?;
        String readable = data['display_name'] ?? 'موقع محدد على الخريطة';

        if (addr != null) {
          final road = addr['road'] ?? addr['pedestrian'] ?? addr['residential'] ?? '';
          final suburb = addr['suburb'] ?? addr['neighbourhood'] ?? addr['city_district'] ?? '';
          final city = addr['city'] ?? addr['town'] ?? addr['state'] ?? '';
          final parts = [road, suburb, city]
              .where((e) => e.toString().trim().isNotEmpty)
              .toList();
          if (parts.isNotEmpty) {
            readable = parts.join(' - ');
          }
        }

        setState(() {
          _livePinAddress = readable;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _livePinAddress =
              'إحداثيات: ${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
        });
      }
    }
  }

  /// تثبيت الوجهة المختارة (الأولى أو الأخيرة) وحساب المسافة الفعلي
  Future<void> _confirmCurrentPin() async {
    await ClientHelpers.playNotificationSound();

    if (_selectingStep == 1) {
      setState(() {
        _firstDestination = _currentCenter;
        _firstAddress = _livePinAddress;
        _selectingStep = 2;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم تثبيت الوجهة الأولى! حرّك الخريطة لتحديد الوجهة الأخيرة.'),
            backgroundColor: Colors.teal,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } else {
      setState(() {
        _lastDestination = _currentCenter;
        _lastAddress = _livePinAddress;
      });
    }

    if (_firstDestination != null && _lastDestination != null) {
      await _recalculateTrip();
    }
  }

  /// حساب المسافة من الكابتن -> الوجهة الأولى -> الوجهة الأخيرة
  Future<void> _recalculateTrip() async {
    if (_firstDestination == null || _lastDestination == null) return;

    setState(() => _isCalculating = true);

    final result = await ClientHelpers.calculateFullTripRoute(
      captainLocation: _captainLatLng,
      firstDestination: _firstDestination!,
      lastDestination: _lastDestination!,
    );

    final double capToFirst = result['captainToFirstKm'];
    final double firstToLast = result['firstToLastKm'];
    final double totalKm = result['totalDistanceKm'];
    final List<LatLng> points = result['routePoints'];

    final double price = ClientHelpers.calculateDeliveryPrice(
      totalDistanceKm: totalKm,
      baseFare: _baseFare,
      pricePerKm: _pricePerKm,
    );

    if (mounted) {
      setState(() {
        _captainToFirstKm = capToFirst;
        _firstToLastKm = firstToLast;
        _totalDistanceKm = totalKm;
        _estimatedPrice = price;
        _routePoints = points;
        _isCalculating = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // رابط الخريطة الداكنة مع إظهار كافة أسماء الشوارع والمناطق بوضوح تام
    final String tileUrl = _isDarkMap
        ? 'https://{s}://{z}/{x}/{y}{r}.png'
        : 'https://openstreetmap.org{z}/{x}/{y}.png';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF121212),
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E1E1E),
          title: const Text(
            'تحديد المسار والمسافة على الخريطة',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          actions: [
            // زر تبديل وضع الخريطة (داكن مع أسماء الشوارع / نهاري تفصيلي)
            IconButton(
              tooltip: _isDarkMap ? 'تبديل للخريطة النهارية' : 'تبديل للخريطة الداكنة',
              icon: Icon(
                _isDarkMap ? Icons.light_mode : Icons.dark_mode,
                color: Colors.amber,
              ),
              onPressed: () {
                setState(() => _isDarkMap = !_isDarkMap);
              },
            ),
            // زر إعادة تعيين المسار
            IconButton(
              tooltip: 'إعادة تحديد من البداية',
              icon: const Icon(Icons.refresh, color: Colors.redAccent),
              onPressed: () {
                setState(() {
                  _firstDestination = null;
                  _lastDestination = null;
                  _routePoints = [];
                  _totalDistanceKm = 0.0;
                  _captainToFirstKm = 0.0;
                  _firstToLastKm = 0.0;
                  _estimatedPrice = 0.0;
                  _selectingStep = 1;
                  _firstAddress = 'حرّك الخريطة لتحديد الوجهة الأولى (الاستلام)';
                  _lastAddress = 'لم يتم تحديد الوجهة الأخيرة (التسليم) بعد';
                });
