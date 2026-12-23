import re

with open('c:\\gmh_vtc_app\\gmh_vtc_app\\lib\\screens\\home_screen.dart', 'r', encoding='utf-8') as f:
    content = f.read()

# 1. Add dart:math import if missing
if "import 'dart:math'" not in content:
    content = content.replace("import 'package:flutter/material.dart';", "import 'package:flutter/material.dart';\nimport 'dart:math' as math;")

# 2. Update Pulse Radar Animation
old_pulse = """            return AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 60 * _pulseController.value,
                      height: 60 * _pulseController.value,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: context.primary.withOpacity(1 - _pulseController.value),
                      ),
                    ),
                    const Icon(Icons.person_pin_circle, color: Colors.black, size: 30),
                  ],
                );
              },
            );"""

new_pulse = """            return AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                final v1 = _pulseController.value;
                final v2 = (v1 - 0.33) % 1.0;
                final v3 = (v1 - 0.66) % 1.0;
                
                Widget buildRing(double v) {
                  if (v < 0) v += 1.0;
                  return Container(
                    width: 100 * v,
                    height: 100 * v,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: context.primary.withValues(alpha: 1 - v),
                    ),
                  );
                }

                return Stack(
                  alignment: Alignment.center,
                  children: [
                    buildRing(v1),
                    buildRing(v2),
                    buildRing(v3),
                    const Icon(Icons.person_pin_circle, color: Colors.black, size: 30),
                  ],
                );
              },
            );"""
content = content.replace(old_pulse, new_pulse)

# 3. Add _calculateBearing
bearing_func = """  double _calculateBearing(LatLng start, LatLng end) {
    double lat1 = start.latitude * math.pi / 180.0;
    double lng1 = start.longitude * math.pi / 180.0;
    double lat2 = end.latitude * math.pi / 180.0;
    double lng2 = end.longitude * math.pi / 180.0;

    double dLon = (lng2 - lng1);

    double y = math.sin(dLon) * math.cos(lat2);
    double x = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(dLon);

    double brng = math.atan2(y, x);
    return brng;
  }
"""
content = content.replace("List<Marker> _buildMarkers() {", bearing_func + "\n  List<Marker> _buildMarkers() {")

# 4. Update Driver Car Marker
old_marker = """      if (_oldDriverPos != null && _newDriverPos != null && _driverMoveController != null) {
        final t = _driverMoveController!.value;
        final lat = _oldDriverPos!.latitude + (_newDriverPos!.latitude - _oldDriverPos!.latitude) * t;
        final lng = _oldDriverPos!.longitude + (_newDriverPos!.longitude - _oldDriverPos!.longitude) * t;
        driverPos = LatLng(lat, lng);
      }
      
      markers.add(Marker(
        point: driverPos,
        width: 40,
        height: 40,
        child: Container(
          decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: context.primary, width: 2)),
          child: const Icon(Icons.directions_car, color: Colors.black, size: 20),
        ),
      ));"""

new_marker = """      double angle = 0;
      if (_oldDriverPos != null && _newDriverPos != null && _driverMoveController != null) {
        final t = _driverMoveController!.value;
        final lat = _oldDriverPos!.latitude + (_newDriverPos!.latitude - _oldDriverPos!.latitude) * t;
        final lng = _oldDriverPos!.longitude + (_newDriverPos!.longitude - _oldDriverPos!.longitude) * t;
        driverPos = LatLng(lat, lng);
        angle = _calculateBearing(_oldDriverPos!, _newDriverPos!);
      }
      
      markers.add(Marker(
        point: driverPos,
        width: 40,
        height: 40,
        child: Transform.rotate(
          angle: angle,
          child: Container(
            decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: context.primary, width: 2)),
            child: const Icon(Icons.navigation, color: Colors.black, size: 20),
          ),
        ),
      ));"""
content = content.replace(old_marker, new_marker)

# 5. Add Payment Simulation in _requestRide
old_request_start = """  void _requestRide() async {
    if (_pickup == null || _destination == null || _routeInfo == null) return;

    try {"""

new_request_start = """  void _requestRide() async {
    if (_pickup == null || _destination == null || _routeInfo == null) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text('Autorisation bancaire en cours...', style: TextStyle(color: context.textPrimary, fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
      ),
    );

    await Future.delayed(const Duration(seconds: 2));
    if (mounted) Navigator.pop(context);

    try {"""
content = content.replace(old_request_start, new_request_start)

# We also replace old instances of .withOpacity to .withValues(alpha: ...) to clear the analyze warning from before
content = content.replace(".withOpacity(", ".withValues(alpha: ")

with open('c:\\gmh_vtc_app\\gmh_vtc_app\\lib\\screens\\home_screen.dart', 'w', encoding='utf-8') as f:
    f.write(content)

print("Phase 2 and 3 applied!")
