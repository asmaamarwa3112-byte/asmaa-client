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
  final LatLng? captainLocation;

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
  LatLng _currentCenter = const LatLng(30.0561, 31.3301);

  LatLng? _captainLatLng;
  LatLng? _firstDestination;
  LatLng? _lastDestination;

  String _firstAddress = 'حرّك الخريطة لتحديد الوجهة الأولى (الاستلام)';
  String _lastAddress = 'لم يتم تحديد الوجهة الأخيرة (التسليم) بعد';
  String _livePinAddress = 'جاري تحديد المنطقة والشارع...';

  int _selectingStep = 1;
  double _captainToFirstKm = 0.0;
  double _firstToLastKm = 0.0;
  double _totalDistanceKm = 0.0;
  double _estimatedPrice = 0.0;
  List<LatLng> _routePoints = [];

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

  Future<void> _loadPricingAndNearestCaptain() async {
    try {
      final settingsDoc = await FirebaseFirestore.instance
          .collection('settings')
          .doc('pricing')
          .get();

      if (settingsDoc.exists && settingsDoc.data() != null && mounted) {
        final data = settingsDoc.data()!;
        setState(() {
          _baseFare = (data['baseFare'] as num?)?.toDouble() ?? 20.0;
          _pricePerKm = (data['pricePerKm'] as num?)?.toDouble() ?? 5.0;
        });
      }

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

  Future<void> _reverseGeocode(LatLng point) async {
    try {
      final url = Uri.parse(
        'https://openstreetmap.org{point.latitude}&lon=${point.longitude}&accept-language=ar',
      );
      final res = await http.get(url, headers: {'User-Agent': 'AsmaaClientApp/1.0'}).timeout(const Duration(seconds: 5));

      if (res.statusCode == 200 && mounted) {
        final data = json.decode(res.body);
        final addr = data['address'] as Map<String, dynamic>?;
        String readable = data['display_name'] ?? 'موقع محدد على الخريطة';

        if (addr != null) {
          final road = addr['road'] ?? addr['pedestrian'] ?? addr['residential'] ?? '';
          final suburb = addr['suburb'] ?? addr['neighbourhood'] ?? addr['city_district'] ?? '';
          final city = addr['city'] ?? addr['town'] ?? addr['state'] ?? '';
          final parts = [road, suburb, city].where((e) => e.toString().trim().isNotEmpty).toList();
          if (parts.isNotEmpty) readable = parts.join(' - ');
        }
        setState(() => _livePinAddress = readable);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _livePinAddress = '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
        });
      }
    }
  }

  Future<void> _confirmCurrentPin() async {
    await ClientHelpers.playNotificationSound();
    if (_selectingStep == 1) {
      setState(() {
        _firstDestination = _currentCenter;
        _firstAddress = _livePinAddress;
        _selectingStep = 2;
      });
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
    final String tileUrl = _isDarkMap
        ? 'https://{s}://{z}/{x}/{y}{r}.png'
        : 'https://openstreetmap.org{z}/{x}/{y}.png';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF121212),
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E1E1E),
          title: const Text('تحديد المسار والمسافة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          actions: [
            IconButton(
              icon: Icon(_isDarkMap ? Icons.light_mode : Icons.dark_mode, color: Colors.amber),
              onPressed: () => setState(() => _isDarkMap = !_isDarkMap),
            ),
            IconButton(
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
                initialZoom: 15.0,
                onPositionChanged: (camera, hasGesture) {
                  _currentCenter = camera.center;
                  if (hasGesture) {
                    _geocodeDebounce?.cancel();
                    _geocodeDebounce = Timer(const Duration(milliseconds: 550), () => _reverseGeocode(_currentCenter));
                  }
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: tileUrl,
                  subdomains: const ['a', 'b', 'c', 'd'],
                  userAgentPackageName: 'com.asmaa.client',
                ),
                if (_routePoints.isNotEmpty)
                  PolylineLayer(
                    polylines: [Polyline(points: _routePoints, strokeWidth: 5.0, color: Colors.amberAccent)],
                  ),
                MarkerLayer(
                  markers: [
                    if (_captainLatLng != null)
                      Marker(
                        point: _captainLatLng!,
                        width: 45,
                        height: 45,
                        child: const Icon(Icons.delivery_dining, color: Colors.cyanAccent, size: 30),
                      ),
                    if (_firstDestination != null)
                      Marker(
                      Marker(
                        point: _firstDestination!,
                        width: 45,
                        height: 45,
                        child: const Icon(Icons.location_on, color: Colors.greenAccent, size: 32),
                      ),
                    if (_lastDestination != null)
                      Marker(
                        point: _lastDestination!,
                        width: 45,
                        height: 45,
                        child: const Icon(Icons.flag, color: Colors.redAccent, size: 32),
                      ),
                  ],
                ),
              ],
            ),
            IgnorePointer(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8)),
                      child: Text(_livePinAddress, style: const TextStyle(color: Colors.white, fontSize: 11), maxLines: 2, textAlign: TextAlign.center),
                    ),
                    Icon(Icons.location_pin, size: 46, color: _selectingStep == 1 ? Colors.greenAccent : Colors.redAccent),
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 16,
              left: 16,
              child: FloatingActionButton.small(
                backgroundColor: const Color(0xFF1E1E1E),
                onPressed: _initUserLocation,
                child: const Icon(Icons.my_location, color: Colors.amber),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: const BoxDecoration(
                  color: Color(0xFF1E1E1E),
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
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: _selectingStep == 1 ? Colors.green.withOpacity(0.2) : Colors.black26,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: _selectingStep == 1 ? Colors.greenAccent : Colors.grey.shade800),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('1. الوجهة الأولى', style: TextStyle(color: Colors.greenAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                                  Text(_firstAddress, style: const TextStyle(color: Colors.white, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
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
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: _selectingStep == 2 ? Colors.red.withOpacity(0.2) : Colors.black26,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: _selectingStep == 2 ? Colors.redAccent : Colors.grey.shade800),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('2. الوجهة الأخيرة', style: TextStyle(color: Colors.redAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                                  Text(_lastAddress, style: const TextStyle(color: Colors.white, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_totalDistanceKm > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(10)),
                        child: _isCalculating
                            ? const Center(child: SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.amber)))
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('المسافة الكلية: $_totalDistanceKm كم', style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 13)),
                                  Text('${_estimatedPrice.toInt()} ج.م', style: const TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold, fontSize: 18)),
                                ],
                              ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: _selectingStep == 1 ? Colors.teal : Colors.deepOrange),
                            onPressed: _confirmCurrentPin,
                            icon: const Icon(Icons.pin_drop, color: Colors.white, size: 18),
                            label: Text(_selectingStep == 1 ? 'تثبيت الأولى' : 'تثبيت الأخيرة', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          ),
                        ),
                        if (_firstDestination != null && _lastDestination != null) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.amber),
                              onPressed: () {
                                Navigator.pop(context, {
                                  'pickupLat': _firstDestination!.latitude,
                                  'pickupLng': _firstDestination!.longitude,
                                  'pickupAddress': _firstAddress,
                                  'dropoffLat': _lastDestination!.latitude,
                                  'dropoffLng': _lastDestination!.longitude,
                                  'dropoffAddress': _lastAddress,
                                  'captainLat': _captainLatLng?.latitude,
                                  'captainLng': _captainLatLng?.longitude,
                                  'captainToFirstKm': _captainToFirstKm,
                                  'firstToLastKm': _firstToLastKm,
                                  'distance': _totalDistanceKm,
                                  'price': _estimatedPrice,
                                });
                              },
                              icon: const Icon(Icons.check_circle, color: Colors.black, size: 18),
                              label: const Text('اعتماد المسار', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
