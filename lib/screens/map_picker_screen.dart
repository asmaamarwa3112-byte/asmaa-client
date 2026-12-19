import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../utils/client_helpers.dart';

class MapPickerScreen extends StatefulWidget {
  final LatLng? initialStart;
  final LatLng? initialEnd;
  final LatLng? initialStop;
  final bool isSinglePointMode;
  final String singlePointTitle;
  final String serviceType;

  const MapPickerScreen({
    super.key,
    this.initialStart,
    this.initialEnd,
    this.initialStop,
    this.isSinglePointMode = false,
    this.singlePointTitle = 'تحديد الموقع على الخريطة',
    this.serviceType = 'normal',
  });

  @override
  State<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends State<MapPickerScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _searchCtrl = TextEditingController();

  LatLng _center = const LatLng(30.0444, 31.2357);
  LatLng? _startPoint;
  LatLng? _endPoint;
  LatLng? _stopPoint;

  String _startAddress = 'جاري تحديد عنوان الانطلاق...';
  String _endAddress = 'حرك الخريطة لتحديد نقطة الوصول';
  String _stopAddress = '';

  List<LatLng> _routePoints = [];
  double _distanceKm = 0.0;
  int _durationMin = 0;
  double _estimatedPrice = 0.0;
  bool _isLoadingRoute = false;
  bool _selectingStart = true;

  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearching = false;
  Timer? _debounce;

  static const Color kPrimary = Color(0xFF880E4F);

  @override
  void initState() {
    super.initState();
    _initMap();
  }

  Future<void> _initMap() async {
    if (widget.initialStart != null) {
      _startPoint = widget.initialStart;
      _center = widget.initialStart!;
      _selectingStart = false;
    } else {
      final pos = await ClientHelpers.getCurrentPositionSafe();
      if (pos != null && mounted) {
        _center = LatLng(pos.latitude, pos.longitude);
        _startPoint = _center;
      } else {
        _startPoint = _center;
      }
    }

    if (widget.initialEnd != null) _endPoint = widget.initialEnd;
    if (widget.initialStop != null) _stopPoint = widget.initialStop;

    if (mounted) {
      setState(() {});
      try {
        _mapController.move(_center, 15.5);
      } catch (_) {}
    }

    if (_startPoint != null) {
      _startAddress = await ClientHelpers.getAddressFromLatLng(
        _startPoint!.latitude,
        _startPoint!.longitude,
      );
      if (widget.isSinglePointMode) {
        _stopAddress = _startAddress;
      }
    }
    if (_endPoint != null) {
      _endAddress = await ClientHelpers.getAddressFromLatLng(
        _endPoint!.latitude,
        _endPoint!.longitude,
      );
    }
    if (_stopPoint != null) {
      _stopAddress = await ClientHelpers.getAddressFromLatLng(
        _stopPoint!.latitude,
        _stopPoint!.longitude,
      );
    }
    if (_startPoint != null && _endPoint != null && !widget.isSinglePointMode) {
      await _recalculateRoute();
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<double> _calculatePriceFromAdminConfig(double km, int mins) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('master')
          .get();
      final cfg = doc.data() ?? {};

      if (widget.serviceType == 'ride' || widget.serviceType == 'banota') {
        final double base = ((cfg['rideBaseFare'] ?? cfg['baseFare'] ?? 15) as num).toDouble();
        final double perKm = ((cfg['ridePerKm'] ?? cfg['perKmRate'] ?? 5) as num).toDouble();
        final double perMin = ((cfg['ridePerMin'] ?? 1) as num).toDouble();
        final double minFare = ((cfg['rideMinFare'] ?? 25) as num).toDouble();
        final calc = base + (km * perKm) + (mins * perMin);
        return (calc < minFare ? minFare : calc).ceilToDouble();
      } else if (widget.serviceType == 'shipping') {
        final double base = ((cfg['shippingBaseFare'] ?? cfg['baseFare'] ?? 25) as num).toDouble();
        final double perKm = ((cfg['shippingPerKm'] ?? cfg['perKmRate'] ?? 5) as num).toDouble();
        return (base + (km * perKm)).ceilToDouble();
      } else {
        final double base = ((cfg['normalBaseFare'] ?? cfg['baseFare'] ?? 20) as num).toDouble();
        final double freeKm = ((cfg['normalFreeKm'] ?? 3) as num).toDouble();
        final double perKm = ((cfg['normalPerKm'] ?? cfg['perKmRate'] ?? 3) as num).toDouble();
        final extraKm = km > freeKm ? (km - freeKm) : 0.0;
        return (base + (extraKm * perKm)).ceilToDouble();
      }
    } catch (_) {
      return 0.0;
    }
  }

  Future<void> _recalculateRoute() async {
    if (_startPoint == null || _endPoint == null) return;
    setState(() => _isLoadingRoute = true);

    final res = await ClientHelpers.calculateFullTripRoute(
      start: _startPoint!,
      end: _endPoint!,
      stop: _stopPoint,
    );

    final double dist = (res['distanceKm'] ?? 0.0).toDouble();
    final int mins = (res['durationMinutes'] ?? 1) as int;
    final List<LatLng> pts = List<LatLng>.from(res['routePoints'] ?? []);
    final double price = await _calculatePriceFromAdminConfig(dist, mins);

    if (mounted) {
      setState(() {
        _distanceKm = dist;
        _durationMin = mins;
        _routePoints = pts;
        _estimatedPrice = price;
        _isLoadingRoute = false;
      });
    }
  }
  void _onSearchChanged(String query) {
    _debounce?.cancel();
    if (query.trim().length < 2) {
      setState(() => _searchResults = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      setState(() => _isSearching = true);
      try {
                final uri = Uri.parse(
          'https://openstreetmap.org{Uri.encodeComponent(query)}&format=json&countrycodes=eg&accept-language=ar&limit=6',
        );
        
          
        
        final res = await http.get(
          uri,
          headers: {'User-Agent': 'AsmaaAlMustafaClientApp/2.0'},
        ).timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final List data = jsonDecode(res.body);
          if (mounted) {
            setState(() {
              _searchResults = data
                  .map((e) => {
                        'name': e['display_name'] ?? '',
                        'lat': double.tryParse(e['lat'].toString()) ?? 30.0444,
                        'lon': double.tryParse(e['lon'].toString()) ?? 31.2357,
                      })
                  .toList();
            });
          }
        }
      } catch (_) {}
      if (mounted) setState(() => _isSearching = false);
    });
  }

  Future<void> _setPinAtCenter() async {
    await ClientHelpers.playClick();
    final pt = _center;
    final addr = await ClientHelpers.getAddressFromLatLng(pt.latitude, pt.longitude);

    if (widget.isSinglePointMode) {
      setState(() {
        _stopPoint = pt;
        _stopAddress = addr;
      });
      return;
    }

    if (_selectingStart) {
      setState(() {
        _startPoint = pt;
        _startAddress = addr;
        _selectingStart = false;
      });
    } else {
      setState(() {
        _endPoint = pt;
        _endAddress = addr;
      });
    }

    if (_startPoint != null && _endPoint != null) {
      await _recalculateRoute();
    }
  }

  void _confirmSelection() {
    ClientHelpers.playClick();
    if (widget.isSinglePointMode) {
      final chosen = _stopPoint ?? _center;
      Navigator.pop(context, {
        'lat': chosen.latitude,
        'lng': chosen.longitude,
        'address': _stopAddress.isNotEmpty ? _stopAddress : _startAddress,
      });
      return;
    }

    if (_startPoint == null || _endPoint == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى تحديد نقطة الانطلاق ونقطة الوصول أولاً')),
      );
      return;
    }

    Navigator.pop(context, {
      'startLat': _startPoint!.latitude,
      'startLng': _startPoint!.longitude,
      'startAddress': _startAddress,
      'endLat': _endPoint!.latitude,
      'endLng': _endPoint!.longitude,
      'endAddress': _endAddress,
      'stopLat': _stopPoint?.latitude,
      'stopLng': _stopPoint?.longitude,
      'stopAddress': _stopAddress,
      'distanceKm': _distanceKm,
      'durationMinutes': _durationMin,
      'estimatedPrice': _estimatedPrice,
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: kPrimary,
          foregroundColor: Colors.white,
          title: Text(
            widget.isSinglePointMode
                ? widget.singlePointTitle
                : 'تحديد المسار على الخريطة',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        body: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _center,
                initialZoom: 15.5,
                onPositionChanged: (pos, hasGesture) {
                  if (pos.center != null) {
                    _center = pos.center!;
                  }
                },
              ),
              children: [
                TileLayer(
                urlTemplate: 'https://'
              'server.arcgisonline'
              '.com/ArcGIS/rest/services/'
              'World_Street_Map/MapServer/'
              'tile/{z}/{y}/{x}',
                  userAgentPackageName: 'com.asmaa.client',
                ),

                if (_routePoints.isNotEmpty && !widget.isSinglePointMode)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _routePoints,
                        strokeWidth: 5.5,
                        color: kPrimary,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (_startPoint != null && !widget.isSinglePointMode)
                      Marker(
                        point: _startPoint!,
                        width: 44,
                        height: 44,
                        child: const Icon(Icons.my_location, color: Colors.green, size: 36),
                      ),
                    if (_stopPoint != null)
                      Marker(
                        point: _stopPoint!,
                        width: 44,
                        height: 44,
                        child: const Icon(Icons.pause_circle_filled, color: Colors.orange, size: 36),
                      ),
                    if (_endPoint != null && !widget.isSinglePointMode)
                      Marker(
                        point: _endPoint!,
                        width: 44,
                        height: 44,
                        child: const Icon(Icons.location_on, color: Colors.red, size: 40),
                      ),
                  ],
                ),
              ],
            ),
            const Center(
              child: Padding(
                padding: EdgeInsets.only(bottom: 36),
                child: Icon(Icons.location_pin, size: 48, color: kPrimary),
              ),
            ),
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: Column(
                children: [
                  Material(
                    elevation: 4,
                    borderRadius: BorderRadius.circular(12),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: _onSearchChanged,
                      decoration: InputDecoration(
                        hintText: 'ابحث عن شارع، منطقة، أو معلم في مصر...',
                        prefixIcon: const Icon(Icons.search, color: kPrimary),
                        suffixIcon: _isSearching
                            ? const Padding(
                                padding: EdgeInsets.all(12),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                              )
                            : IconButton(
                                icon: const Icon(Icons.gps_fixed, color: kPrimary),
                                onPressed: () async {
                                  final p = await ClientHelpers.getCurrentPositionSafe();
                                  if (p != null) {
                                    final ll = LatLng(p.latitude, p.longitude);
                                    _mapController.move(ll, 16);
                                    _center = ll;
                                    await _setPinAtCenter();
                                  }
                                },
                              ),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  if (_searchResults.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _searchResults.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (ctx, i) {
                          final item = _searchResults[i];
                          return ListTile(
                            dense: true,
                            leading: const Icon(Icons.place, color: kPrimary),
                            title: Text(
                              item['name'],
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                            onTap: () async {
                              final ll = LatLng(item['lat'], item['lon']);
                              setState(() {
                                _searchResults = [];
                                _searchCtrl.clear();
                              });
                              _mapController.move(ll, 16);
                              _center = ll;
                              await _setPinAtCenter();
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                  boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 10)],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!widget.isSinglePointMode) ...[
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              label: const Text('1. نقطة الانطلاق'),
                              selected: _selectingStart,
                              selectedColor: Colors.green.shade100,
                              onSelected: (_) => setState(() => _selectingStart = true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              label: const Text('2. نقطة الوصول'),
                              selected: !_selectingStart,
                              selectedColor: Colors.red.shade100,
                              onSelected: (_) => setState(() => _selectingStart = false),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(Icons.circle, color: Colors.green, size: 12),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _startAddress,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(Icons.location_on, color: Colors.red, size: 14),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _endAddress,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      if (_distanceKm > 0) ...[
                        const Divider(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            Text(
                              'المسافة: $_distanceKm كم',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              'الوقت: $_durationMin د',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              'التكلفة: ${_estimatedPrice.toInt()} ج',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: kPrimary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ] else ...[
                      Text(
                        _stopAddress.isNotEmpty ? _stopAddress : _startAddress,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _setPinAtCenter,
                            icon: const Icon(Icons.push_pin, color: kPrimary),
                            label: Text(
                              widget.isSinglePointMode
                                  ? 'تثبيت الدبوس هنا'
                                  : (_selectingStart ? 'تثبيت الانطلاق' : 'تثبيت الوصول'),
                              style: const TextStyle(color: kPrimary, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kPrimary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: _isLoadingRoute ? null : _confirmSelection,
                            child: _isLoadingRoute
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  )
                                : const Text(
                                    'اعتماد المسار',
                                    style: TextStyle(fontWeight: FontWeight.bold),
                                  ),
                          ),
                        ),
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
