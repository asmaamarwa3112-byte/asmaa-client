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
        setState(() => _locating = false);
        return;
      }

      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.deniedForever) {
        await Geolocator.openAppSettings();
        setState(() => _locating = false);
        return;
      }

      Position pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      if (!mounted) return;
      setState(() {
        _currentPin = LatLng(pos.latitude, pos.longitude);
      });
      _mapController.move(_currentPin, 16.0);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تحديد الموقع: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    double distanceKm = 1.0;
    if (_pickupPin != null && _dropoffPin != null) {
      distanceKm = ClientHelpers.calculateDistanceKm(
        _pickupPin!.latitude,
        _pickupPin!.longitude,
        _dropoffPin!.latitude,
        _dropoffPin!.longitude,
      );
    }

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
                  setState(() => _currentPin = cam.center);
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
                      child: const Icon(Icons.store_mall_directory,
                          color: Colors.green, size: 40),
                    ),
                  if (_dropoffPin != null)
                    Marker(
                      point: _dropoffPin!,
                      width: 45,
                      height: 45,
                      child: const Icon(Icons.person_pin_circle,
                          color: Colors.blue, size: 40),
                    ),
                ],
              ),
            ],
          ),

          // الدبوس المتحرك في منتصف الشاشة
          const IgnorePointer(
            child: Padding(
              padding: EdgeInsets.only(bottom: 36),
              child: Icon(Icons.location_pin, size: 50, color: Color(0xFFE65100)),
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
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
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
                            icon: const Icon(Icons.push_pin, color: Colors.green),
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
                            icon: const Icon(Icons.flag, color: Colors.blue),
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
                      'المسافة المحسوبة: ${distanceKm.toStringAsFixed(2)} كم (تُحسب ${distanceKm.ceil()} كم)',
                      style: const TextStyle(color: Color(0xFFFFB300), fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () {
                          ClientHelpers.playSound(isSuccess: true);
                          Navigator.pop(context, {
                            'pickup': _pickupPin ?? _currentPin,
                            'dropoff': _dropoffPin ?? _currentPin,
                            'distanceKm': distanceKm,
                          });
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE65100),
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('تأكيد المواقع والعودة للطلب',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
