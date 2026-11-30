import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import '../utils/client_helpers.dart';

class MapPickerScreen extends StatefulWidget {
  final LatLng initialCenter;
  final bool isRide;

  const MapPickerScreen({
    super.key,
    required this.initialCenter,
    this.isRide = false,
  });

  @override
  State<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends State<MapPickerScreen> {
  final MapController _mapController = MapController();
  late LatLng _currentPin;
  LatLng? _pickupPin;
  LatLng? _dropoffPin;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    _currentPin = widget.initialCenter;
  }

  // زر فتح اللوكيشن GPS وجلب الموقع الحالي
  Future<void> _openGpsAndLocate() async {
    await ClientHelpers.playSound();
    setState(() => _locating = true);

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        await Geolocator.openLocationSettings();
        if (mounted) setState(() => _locating = false);
        return;
      }

      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.deniedForever) {
        await Geolocator.openAppSettings();
        if (mounted) setState(() => _locating = false);
        return;
      }

      if (perm == LocationPermission.denied) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('يرجى السماح بصلاحية الموقع لتحديد مكانك'),
              backgroundColor: Colors.red,
            ),
          );
          setState(() => _locating = false);
        }
        return;
      }

      Position pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (!mounted) return;
      final newPos = LatLng(pos.latitude, pos.longitude);
      setState(() {
        _currentPin = newPos;
      });
      _mapController.move(newPos, 16.0);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تعذر تحديد الموقع: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  double _computeCurrentDistance() {
    final p1 = _pickupPin ?? _currentPin;
    final p2 = _dropoffPin ?? _currentPin;
    final dist = ClientHelpers.calculateDistanceKm(
      p1.latitude,
      p1.longitude,
      p2.latitude,
      p2.longitude,
    );
    return dist < 1.0 ? 1.0 : dist;
  }

  void _confirmAndReturn() {
    final finalPickup = _pickupPin ?? _currentPin;
    final finalDropoff = _dropoffPin ?? _currentPin;
    final finalDistance = _computeCurrentDistance();

    ClientHelpers.playSound(isSuccess: true);
    Navigator.pop(context, {
      'pickup': finalPickup,
      'dropoff': finalDropoff,
      'distanceKm': finalDistance,
    });
  }

  @override
  Widget build(BuildContext context) {
    final double distanceKm = _computeCurrentDistance();
    final farePreview = ClientHelpers.calculateFare(
      orderType: widget.isRide ? 'ride' : 'normal',
      distanceKm: distanceKm,
    );

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('تحديد الموقع على الخريطة'),
        backgroundColor: const Color(0xFF1E1E1E),
        foregroundColor: const Color(0xFFFFB300),
      ),
      body: Stack(
        alignment: Alignment.center,
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _currentPin,
              initialZoom: 15.0,
              onPositionChanged: (cam, hasGesture) {
                if (hasGesture) {
                  _currentPin = cam.center;
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate:
                    'https://cartocdn.com{z}/{x}/{y}{r}.png',
                userAgentPackageName: 'com.asmaa.client',
              ),
              MarkerLayer(
                markers: [
                  if (_pickupPin != null)
                    Marker(
                      point: _pickupPin!,
                      width: 45,
                      height: 45,
                      child: const Icon(
                        Icons.store_mall_directory,
                        color: Colors.green,
                        size: 40,
                      ),
                    ),
                  if (_dropoffPin != null)
                    Marker(
                      point: _dropoffPin!,
                      width: 45,
                      height: 45,
                      child: const Icon(
                        Icons.person_pin_circle,
                        color: Colors.blue,
                        size: 40,
                      ),
                    ),
                ],
              ),
            ],
          ),

          // الدبوس المتحرك في منتصف الشاشة
          const IgnorePointer(
            child: Padding(
              padding: EdgeInsets.only(bottom: 36),
              child: Icon(
                Icons.location_pin,
                size: 50,
                color: Color(0xFFE65100),
              ),
            ),
          ),

          // زر فتح اللوكيشن GPS في الأعلى
          Positioned(
            top: 14,
            right: 14,
            child: ElevatedButton.icon(
              onPressed: _locating ? null : _openGpsAndLocate,
              icon: _locating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.gps_fixed),
              label: const Text('تحديد موقعي (GPS)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE65100),
                foregroundColor: Colors.white,
              ),
            ),
          ),

          // أزرار تثبيت النقاط والتأكيد في الأسفل
          Positioned(
            bottom: 16,
            left: 14,
            right: 14,
            child: Card(
              color: const Color(0xFF1E1E1E),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: Colors.grey.shade800),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              ClientHelpers.playSound();
                              setState(() => _pickupPin = _currentPin);
                            },
                            icon: Icon(
                              _pickupPin != null
                                  ? Icons.check_circle
                                  : Icons.push_pin,
                              color: Colors.green,
                            ),
                            label: Text(
                              widget.isRide ? '1. نقطة الانطلاق' : '1. موقع المتجر',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              ClientHelpers.playSound();
                              setState(() => _dropoffPin = _currentPin);
                            },
                            icon: Icon(
                              _dropoffPin != null
                                  ? Icons.check_circle
                                  : Icons.flag,
                              color: Colors.blue,
                            ),
                            label: Text(
                              widget.isRide ? '2. الوجهة' : '2. موقع التسليم',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'المسافة: ${distanceKm.toStringAsFixed(1)} كم (${distanceKm.ceil()} كم) • التوصيل المبدئي: ${farePreview['basePrice'].toInt()} ج.م',
                      style: const TextStyle(
                        color: Color(0xFFFFB300),
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton(
                        onPressed: _confirmAndReturn,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE65100),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text(
                          'تأكيد المواقع والعودة للطلب',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
// END_OF_FILE
