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
  final String initialVehicleType;

  const MapPickerScreen({
    super.key,
    this.initialLocation,
    this.initialPickup,
    this.initialDropoff,
    this.captainLocation,
    this.isRideCategory = false,
    this.isRideService = false,
    this.initialVehicleType = 'bike',
  });

    static Future<void> playSound() => playClick();
  
  @override
  State<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends State<MapPickerScreen> {
  final MapController _mapController = MapController();
  LatLng _currentCenter = const LatLng(30.0561, 31.3301);

  LatLng? _captainLatLng;
  LatLng? _firstDestination;
  LatLng? _lastDestination;

  String _firstAddress = 'حرّك الخريطة ثم اضغط تثبيت نقطة الانطلاق';
  String _lastAddress = 'حرّك الخريطة ثم اضغط تثبيت نقطة الوصول';
  String _livePinAddress = 'جاري تحديد المنطقة والشارع...';

  int _selectingStep = 1;
  int _mapStyleIndex = 0;
  late String _selectedVehicleType;

  double _totalDistanceKm = 0.0;
  double _durationMinutes = 0.0;
  double _estimatedPrice = 0.0;
  List<LatLng> _routePoints = [];
  bool _isCalculating = false;
  Timer? _geocodeDebounce;
  final TextEditingController _searchCtrl = TextEditingController();
  
  bool get _isRide => widget.isRideCategory || widget.isRideService;

  @override
  void initState() {
    super.initState();
    _selectedVehicleType = widget.initialVehicleType;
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
      final snap = await FirebaseFirestore.instance
          .collection('captains')
          .where('isOnline', isEqualTo: true)
          .limit(30)
          .get();

      if (snap.docs.isNotEmpty) {
        double minKm = double.infinity;
        LatLng? nearest;
        for (final doc in snap.docs) {
          final d = doc.data();
          final debt = (d['debtBalance'] ?? d['debt'] ?? 0).toDouble();
          if (debt >= 100.0) continue;

          if (_isRide) {
            final vType = (d['vehicleType'] ?? 'bike').toString();
            if (vType != _selectedVehicleType) continue;
          }

          final lat = (d['lat'] ?? d['latitude']) as num?;
          final lng = (d['lng'] ?? d['longitude']) as num?;
          if (lat != null && lng != null) {
            final capLoc = LatLng(lat.toDouble(), lng.toDouble());
            final dist = ClientHelpers.calculateApproxRoadDistanceKm(capLoc, _currentCenter);
            if (_isRide && dist > 5.0) continue;
            if (dist < minKm) {
              minKm = dist;
              nearest = capLoc;
            }
          }
        }
        if (mounted) {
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
    final currentStep = _selectingStep;
    setState(() {
      _currentCenter = point;
      if (currentStep == 1) {
        _firstDestination = point;
        _firstAddress = _livePinAddress;
        _selectingStep = 2;
      } else {
        _lastDestination = point;
        _lastAddress = _livePinAddress;
        _selectingStep = 3;
      }
    });
    _reverseGeocode(point, target: currentStep == 1 ? 1 : 2);
    if (_firstDestination != null && _lastDestination != null) {
      await _recalculateTrip();
    }
  }

  Future<void> _recalculateTrip() async {
    if (_firstDestination == null || _lastDestination == null) return;
    setState(() => _isCalculating = true);

    final result = await ClientHelpers.calculateFullTripRoute(
      captainLocation: null,
      firstDestination: _firstDestination!,
      lastDestination: _lastDestination!,
    );

    final double firstToLast = (result['firstToLastKm'] ?? 0.0).toDouble();
    final double totalKm = firstToLast;
    final double mins = (result['durationMinutes'] ?? 0.0).toDouble();
    final List<LatLng> points = List<LatLng>.from(result['routePoints'] ?? []);
    final double price = ClientHelpers.calculateDeliveryFee(
      totalKm,
      isRide: _isRide,
      vehicleType: _selectedVehicleType,
      durationMinutes: mins,
    );

    if (mounted) {
      setState(() {
        _totalDistanceKm = totalKm;
        _durationMinutes = mins;
        _estimatedPrice = price;
        _routePoints = points;
        _isCalculating = false;
      });
    }
  }
  String _getTileUrl() {
    final carto = ['a', 'basemaps', 'cartocdn', 'com'].join('.');
    final arcgis = ['server', 'arcgisonline', 'com'].join('.');
    switch (_mapStyleIndex) {
      case 1:
        return 'https://$carto/rastertiles/voyager/{z}/{x}/{y}.png';
      case 2:
        return 'https://$arcgis/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
      default:
        return 'https://$arcgis/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}';
    }
  }
  Future<void> _searchAddressOnMap() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    try {
            final uri = Uri.https('nominatim.openstreetmap.org', '/search', {'format': 'json', 'countrycodes': 'eg', 'limit': '1', 'q': '$q مصر'});
      final res = await http.get(uri, headers: {'User-Agent': 'AsmaaClientApp/1.0'});
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        if (list.isNotEmpty) {
          final lat = double.parse(list[0]['lat'].toString());
          final lon = double.parse(list[0]['lon'].toString());
          final target = LatLng(lat, lon);
          setState(() => _currentCenter = target);
          _mapController.move(target, 16.0);
          _reverseGeocode(target);
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على العنوان، جرب كتابة اسم الحي أو الشارع بشكل أوضح')));
        }
      }
    } catch (_) {}
  }
  
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F7F9),
        appBar: AppBar(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black87,
          elevation: 1,
          title: Text(
            _isRide ? 'تحديد مسار وصلني مشوار' : 'تحديد مسار الطلب',
            style: const TextStyle(color: Colors.black87, fontSize: 16, fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              tooltip: 'تغيير شكل الخريطة',
              icon: const Icon(Icons.layers, color: Color(0xFF8E1C58)),
              onPressed: () => setState(() => _mapStyleIndex = (_mapStyleIndex + 1) % 3),
            ),
            IconButton(
              tooltip: 'إعادة التحديد',
              icon: const Icon(Icons.refresh, color: Colors.black54),
              onPressed: () {
                setState(() {
                  _firstDestination = null;
                  _lastDestination = null;
                  _routePoints = [];
                  _totalDistanceKm = 0.0;
                  _estimatedPrice = 0.0;
                  _selectingStep = 1;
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
                onTap: (_, latlng) => _setPinAt(latlng),
                onPositionChanged: (camera, hasGesture) {
                  _currentCenter = camera.center;
                  if (hasGesture && _selectingStep != 3) {
                    _geocodeDebounce?.cancel();
                    _geocodeDebounce = Timer(const Duration(milliseconds: 500), () {
                      _reverseGeocode(_currentCenter);
                    });
                  }
                },
              ),
              children: [
                TileLayer(urlTemplate: _getTileUrl()),
                if (_routePoints.isNotEmpty)
                  PolylineLayer(
                    polylines: [Polyline(points: _routePoints, strokeWidth: 5.0, color: const Color(0xFF8E1C58))],
                  ),
                MarkerLayer(
                  markers: [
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
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(10)),
                        child: Text(
                          _selectingStep == 1 ? 'حرّك الخريطة لتحديد نقطة الانطلاق / المطعم' : 'حرّك الخريطة لتحديد عنوانك',
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ),
                      Icon(Icons.location_pin, color: _selectingStep == 1 ? Colors.green : Colors.red, size: 46),
                    ],
                  ),
                ),
              ),
                          Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8)],
                      ),
                      child: TextField(
                        controller: _searchCtrl,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _searchAddressOnMap(),
                        decoration: InputDecoration(
                          hintText: 'اكتب اسم الشارع أو المنطقة (مثلاً: شارع 9 المقطم)...',
                          hintStyle: const TextStyle(fontSize: 12, color: Colors.black54),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.search, color: Color(0xFF8E1C58)),
                            onPressed: _searchAddressOnMap,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FloatingActionButton.small(
                      backgroundColor: Colors.white,
                      onPressed: _initUserLocation,
                      child: const Icon(Icons.my_location, color: Color(0xFF8E1C58)),
                    ),
                  ],
                ),
              ),
            
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                  boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 12, offset: Offset(0, -3))],
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_isRide) ...[
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _selectedVehicleType == 'bike' ? const Color(0xFF8E1C58) : const Color(0xFFF2F3F5),
                                  foregroundColor: _selectedVehicleType == 'bike' ? Colors.white : Colors.black87,
                                  elevation: 0,
                                ),
                                onPressed: () {
                                  setState(() => _selectedVehicleType = 'bike');
                                  _loadNearestCaptain();
                                  _recalculateTrip();
                                },
                                icon: const Icon(Icons.motorcycle),
                                label: const Text('موتوسيكل'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _selectedVehicleType == 'car' ? const Color(0xFF8E1C58) : const Color(0xFFF2F3F5),
                                  foregroundColor: _selectedVehicleType == 'car' ? Colors.white : Colors.black87,
                                  elevation: 0,
                                ),
                                onPressed: () {
                                  setState(() => _selectedVehicleType = 'car');
                                  _loadNearestCaptain();
                                  _recalculateTrip();
                                },
                                icon: const Icon(Icons.directions_car),
                                label: const Text('سيارة'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => setState(() => _selectingStep = 1),
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: _selectingStep == 1 ? Colors.green.withOpacity(0.1) : const Color(0xFFF6F7F9),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: _selectingStep == 1 ? Colors.green : Colors.grey.shade300),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('1. نقطة الانطلاق', style: TextStyle(color: Colors.green, fontSize: 11, fontWeight: FontWeight.bold)),
                                    Text(_firstAddress, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black87, fontSize: 12)),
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
                                  color: _selectingStep == 2 ? Colors.red.withOpacity(0.1) : const Color(0xFFF6F7F9),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: _selectingStep == 2 ? Colors.red : Colors.grey.shade300),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('2. نقطة الوصول', style: TextStyle(color: Colors.red, fontSize: 11, fontWeight: FontWeight.bold)),
                                    Text(_lastAddress, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black87, fontSize: 12)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(color: const Color(0xFFF6F7F9), borderRadius: BorderRadius.circular(10)),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _isCalculating ? 'جاري حساب المسافة...' : 'المسافة: $_totalDistanceKm كم',
                              style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              '${_estimatedPrice.toStringAsFixed(0)} ج.م',
                              style: const TextStyle(color: Color(0xFF8E1C58), fontWeight: FontWeight.bold, fontSize: 18),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: _selectingStep != 3
                            ? ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF8E1C58),
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                onPressed: () => _setPinAt(_currentCenter),
                                child: Text(
                                  _selectingStep == 1 ? 'تثبيت نقطة الانطلاق' : 'تثبيت نقطة الوصول',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                              )
                            : ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.green,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                onPressed: _isCalculating
                                    ? null
                                    : () {
                                        ClientHelpers.playSound();
                                        Navigator.pop(context, {
                                          'pickupLat': _firstDestination!.latitude,
                                          'pickupLng': _firstDestination!.longitude,
                                          'pickupAddress': _firstAddress,
                                          'dropLat': _lastDestination!.latitude,
                                          'dropLng': _lastDestination!.longitude,
                                          'dropAddress': _lastAddress,
                                          'distanceKm': _totalDistanceKm,
                                          'durationMinutes': _durationMinutes,
                                          'estimatedPrice': _estimatedPrice,
                                          'vehicleType': _selectedVehicleType,
                                        });
                                      },
                                child: const Text('اعتماد المسار والتسعيرة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
