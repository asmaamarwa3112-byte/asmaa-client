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
  final LatLng? initialPickup;
  final LatLng? initialDropoff;
  final LatLng? captainLocation;
  final bool isRideCategory;
  final bool isRideService;

  const MapPickerScreen({
    super.key,
    this.initialLocation,
    this.initialPickup,
    this.initialDropoff,
    this.captainLocation,
    this.isRideCategory = false,
    this.isRideService = false,
  });

  @override
  State<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends State<MapPickerScreen> {
  final MapController _mapController = MapController();
  LatLng _currentCenter = const LatLng(30.0561, 31.3301);

  LatLng? _captainLatLng;
  LatLng? _firstDestination;
  LatLng? _lastDestination;

  String _firstAddress = 'حرّك الخريطة أو اضغط لتحديد الوجهة الأولى';
  String _lastAddress = 'حدد الوجهة الأخيرة على الخريطة';
  String _livePinAddress = 'جاري تحديد المنطقة والشارع...';

  int _selectingStep = 1; // 1 = الأولى، 2 = الأخيرة، 3 = تم التثبيت
  int _mapStyleIndex = 0; // 0 = شوارع واضحة، 1 = شوارع تفصيلية، 2 = ليلي
  double _captainToFirstKm = 0.0;
  double _firstToLastKm = 0.0;
  double _totalDistanceKm = 0.0;
  double _estimatedPrice = 0.0;
  List<LatLng> _routePoints = [];
  bool _isCalculating = false;
  Timer? _geocodeDebounce;

  bool get _isRide => widget.isRideCategory || widget.isRideService;

  @override
  void initState() {
    super.initState();
    _captainLatLng = widget.captainLocation;
    _firstDestination = widget.initialPickup;
    _lastDestination = widget.initialDropoff;

    if (_firstDestination != null) {
      _currentCenter = _firstDestination!;
      _selectingStep = _lastDestination == null ? 2 : 3;
      _reverseGeocode(_firstDestination!, target: 1);
    } else if (widget.initialLocation != null) {
      _currentCenter = widget.initialLocation!;
    }

    if (_lastDestination != null) {
      _reverseGeocode(_lastDestination!, target: 2);
    }

    _loadNearestCaptain();
    if (_firstDestination != null && _lastDestination != null) {
      _recalculateTrip();
    } else {
      _initUserLocation();
    }
  }

  @override
  void dispose() {
    _geocodeDebounce?.cancel();
    super.dispose();
  }

  Future<void> _loadNearestCaptain() async {
    try {
      if (_captainLatLng != null) return;
      final snap = await FirebaseFirestore.instance
          .collection('captains')
          .where('isOnline', isEqualTo: true)
          .limit(10)
          .get();

      if (snap.docs.isNotEmpty) {
        double minKm = double.infinity;
        LatLng? nearest;
        for (final doc in snap.docs) {
          final d = doc.data();
          final lat = (d['lat'] ?? d['latitude']) as num?;
          final lng = (d['lng'] ?? d['longitude']) as num?;
          if (lat != null && lng != null) {
            final capLoc = LatLng(lat.toDouble(), lng.toDouble());
            final dist = ClientHelpers.calculateApproxRoadDistanceKm(capLoc, _currentCenter);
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
    } catch (_) {}
  }

  Future<void> _initUserLocation() async {
    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.whileInUse || perm == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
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

  Future<void> _reverseGeocode(LatLng point, {int target = 0}) async {
    try {
      final api =
          'https://bigdatacloud.net{point.latitude}&longitude=${point.longitude}&localityLanguage=ar';
      final res = await http.get(Uri.parse(api)).timeout(const Duration(seconds: 5));

      if (res.statusCode == 200 && mounted) {
        final data = json.decode(res.body);
        final locality = data['locality'] ?? '';
        final city = data['city'] ?? '';
        final gov = data['principalSubdivision'] ?? '';
        final parts = [locality, city, gov].where((e) => e.toString().trim().isNotEmpty).toSet().toList();
        final resolved = parts.isNotEmpty
            ? parts.join(' - ')
            : '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
        setState(() {
          if (target == 1) _firstAddress = resolved;
          if (target == 2) _lastAddress = resolved;
          if (target == 0) _livePinAddress = resolved;
        });
        return;
      }
    } catch (_) {}
    if (mounted) {
      final fallback = '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
      setState(() {
        if (target == 1) _firstAddress = fallback;
        if (target == 2) _lastAddress = fallback;
        if (target == 0) _livePinAddress = fallback;
      });
    }
  }

  Future<void> _setPinAt(LatLng point) async {
    await ClientHelpers.playNotificationSound();
    setState(() {
      _currentCenter = point;
      if (_selectingStep == 1) {
        _firstDestination = point;
        _firstAddress = _livePinAddress;
        _selectingStep = 2;
      } else {
        _lastDestination = point;
        _lastAddress = _livePinAddress;
        _selectingStep = 3;
      }
    });
    _reverseGeocode(point, target: _selectingStep == 2 ? 1 : 2);
    if (_firstDestination != null && _lastDestination != null) {
      await _recalculateTrip();
    }
  }

  Future<void> _recalculateTrip() async {
    if (_firstDestination == null || _lastDestination == null) return;
    setState(() => _isCalculating = true);

    final result = await ClientHelpers.calculateFullTripRoute(
      captainLocation: _captainLatLng,
      firstDestination: _firstDestination!,
      lastDestination: _lastDestination!,
    );

    final double capToFirst = (result['captainToFirstKm'] ?? 0.0).toDouble();
    final double firstToLast = (result['firstToLastKm'] ?? 0.0).toDouble();
    final double totalKm = (result['totalKm'] ?? 0.0).toDouble();
    final List<LatLng> points = List<LatLng>.from(result['routePoints'] ?? []);
    final double price = ClientHelpers.calculateDeliveryFee(totalKm, isRide: _isRide);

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

  String _getTileUrl() {
    switch (_mapStyleIndex) {
      case 1:
        return 'https://arcgisonline.com{z}/{y}/{x}';
      case 2:
        return 'https://cartocdn.com{z}/{x}/{y}@2x.png';
      default:
        return 'https://cartocdn.com{z}/{x}/{y}@2x.png';
    }
  }
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF121212),
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E1E1E),
          title: Text(
            _isRide ? 'تحديد مسار المشوار' : 'تحديد مسار الطلب',
            style: const TextStyle(color: Colors.amber, fontSize: 16, fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              tooltip: 'تغيير شكل الخريطة',
              icon: const Icon(Icons.layers, color: Colors.amber),
              onPressed: () => setState(() => _mapStyleIndex = (_mapStyleIndex + 1) % 3),
            ),
            IconButton(
              tooltip: 'إعادة ضبط الدبابيس',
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
                  _firstAddress = 'حرّك الخريطة لتحديد الوجهة الأولى';
                  _lastAddress = 'حدد الوجهة الأخيرة على الخريطة';
                });
              },
            ),
          ],
        ),
        body: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _currentCenter,
                initialZoom: 15.5,
                onTap: (_, latLng) => _setPinAt(latLng),
                onPositionChanged: (camera, hasGesture) {
                  if (camera.center != null) _currentCenter = camera.center!;
                  if (hasGesture && _selectingStep != 3) {
                    _geocodeDebounce?.cancel();
                    _geocodeDebounce = Timer(const Duration(milliseconds: 500), () {
                      _reverseGeocode(_currentCenter);
                    });
                  }
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: _getTileUrl(),
                  userAgentPackageName: 'com.asmaa.client',
                ),
                if (_routePoints.isNotEmpty)
                  PolylineLayer(
                    polylines: [
                      Polyline(points: _routePoints, strokeWidth: 5.0, color: Colors.blueAccent),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (_captainLatLng != null)
                      Marker(
                        point: _captainLatLng!,
                        width: 44,
                        height: 44,
                        child: const Icon(Icons.motorcycle, color: Colors.amber, size: 36),
                      ),
                    if (_firstDestination != null)
                      Marker(
                        point: _firstDestination!,
                        width: 48,
                        height: 48,
                        alignment: Alignment.topCenter,
                        child: const Icon(Icons.location_on, color: Colors.green, size: 46),
                      ),
                    if (_lastDestination != null)
                      Marker(
                        point: _lastDestination!,
                        width: 48,
                        height: 48,
                        alignment: Alignment.topCenter,
                        child: const Icon(Icons.location_on, color: Colors.red, size: 46),
                      ),
                  ],
                ),
              ],
            ),
            if (_selectingStep != 3)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 42),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8)),
                        child: Text(
                          _selectingStep == 1 ? 'حدد الوجهة الأولى' : 'حدد الوجهة الأخيرة',
                          style: const TextStyle(color: Colors.amber, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                      Icon(
                        Icons.location_pin,
                        color: _selectingStep == 1 ? Colors.green : Colors.redAccent,
                        size: 46,
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              top: 16,
              right: 16,
              child: FloatingActionButton.small(
                backgroundColor: const Color(0xFF1E1E1E),
                onPressed: _initUserLocation,
                child: const Icon(Icons.my_location, color: Colors.amber),
              ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: const BoxDecoration(
                  color: Color(0xFF1A1A1A),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() => _selectingStep = 1),
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: _selectingStep == 1 ? Colors.green.withOpacity(0.18) : Colors.black26,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: _selectingStep == 1 ? Colors.green : Colors.grey.shade800),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('1. الوجهة الأولى', style: TextStyle(color: Colors.greenAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                                  Text(_firstAddress, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11)),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() => _selectingStep = 2),
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: _selectingStep == 2 ? Colors.red.withOpacity(0.18) : Colors.black26,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: _selectingStep == 2 ? Colors.redAccent : Colors.grey.shade800),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('2. الوجهة الأخيرة', style: TextStyle(color: Colors.redAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                                  Text(_lastAddress, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(10)),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _isCalculating ? 'جاري حساب الطريق...' : 'المسافة الفعلية: $_totalDistanceKm كم',
                            style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          Text(
                            '${_estimatedPrice.toStringAsFixed(0)} ج.م',
                            style: const TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold, fontSize: 18),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (_selectingStep != 3)
                          Expanded(
                            
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.amber,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () {
                          ClientHelpers.playSound();
                          setState(() => _selectingStep = 3);
                        },
                        child: const Text(
                          'تأكيد النقطة والمتابعة',
                          style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                    ),
                  if (_selectingStep == 3)
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: _isCalculating
                            ? null
                            : () {
                                ClientHelpers.playSound();
                                                           Navigator.pop(context, {
                                  'pickupLat': _firstDestination?.latitude ?? _currentCenter.latitude,
                                  'pickupLng': _firstDestination?.longitude ?? _currentCenter.longitude,
                                  'pickupAddress': _firstAddress,
                                  'dropLat': _lastDestination?.latitude ?? _currentCenter.latitude,
                                  'dropLng': _lastDestination?.longitude ?? _currentCenter.longitude,
                                  'dropAddress': _lastAddress,
                                  'distanceKm': _totalDistanceKm,
                                  'estimatedPrice': _estimatedPrice,
                                });
                              },
                        child: const Text(
                          'اعتماد المسار والتسعيرة',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
              ),
        ],
        ),
        ),
        ),
        ),
        );
      }
            }
            
