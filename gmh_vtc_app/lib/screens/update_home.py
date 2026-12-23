import re

with open('home_screen.dart', 'r', encoding='utf-8') as f:
    content = f.read()

# 1. Add group tracking variables
vars_to_add = """
  int _groupPassengers = 7;
  String? _currentGroupId;
  List<Map<String, dynamic>> _activeRides = [];
  final PageController _carouselController = PageController(viewportFraction: 0.92);
"""
content = content.replace("String? _currentRideId;", "String? _currentRideId;\n" + vars_to_add)

# 2. Add fleet calculation
fleet_calc = """
  List<VehicleOption> _calculateGroupFleet(int passengers) {
    List<VehicleOption> fleet = [];
    final van = PricingService.vehicleOptions.firstWhere((v) => v.id == 'van');
    final eco = PricingService.vehicleOptions.firstWhere((v) => v.id == 'eco');

    int remaining = passengers;
    while (remaining > 0) {
      if (remaining > 4) {
        fleet.add(van);
        remaining -= 6;
      } else {
        fleet.add(eco);
        remaining -= 4;
      }
    }
    return fleet;
  }

  String _getFleetDescription(int passengers) {
    final fleet = _calculateGroupFleet(passengers);
    int vans = fleet.where((v) => v.id == 'van').length;
    int ecos = fleet.where((v) => v.id == 'eco').length;
    List<String> parts = [];
    if (vans > 0) parts.add('$vans Van${vans > 1 ? "s" : ""}');
    if (ecos > 0) parts.add('$ecos Berline${ecos > 1 ? "s" : ""}');
    return parts.join(' + ');
  }
"""
content = content.replace("Future<void> _loadDefaultPayment() async {", fleet_calc + "\n  Future<void> _loadDefaultPayment() async {")

# 3. Update dispose
content = content.replace("super.dispose();", "_carouselController.dispose();\n    super.dispose();")

# 4. Update requestRide
old_request = """    try {
      final rideData = {
        'userId': user!.uid,
        'status': 'searching',
        'pickupAddress': _pickup!.address,
        'pickupLat': _pickup!.lat,
        'pickupLng': _pickup!.lng,
        'destinationAddress': _destination!.address,
        'destinationLat': _destination!.lat,
        'destinationLng': _destination!.lng,
        'vehicleType': _selectedVehicle.name,
        'price': price,
        'distanceKm': _routeInfo!.distanceKm,
        'durationMins': _routeInfo!.durationMinutes,
        'paymentMethod': _paymentMethod,
        'createdAt': FieldValue.serverTimestamp(),
      };

      final rideId = await DatabaseService().createRide(rideData);
      _currentRideId = rideId;
      
      _listenToRideStatus(rideId);
      
      // Simulate driver
      // Driver Simulation removed - wait for real driver to accept

    }"""

new_request = """    try {
      if (_selectedVehicle.id == 'group') {
        final fleet = _calculateGroupFleet(_groupPassengers);
        final groupId = FirebaseFirestore.instance.collection('rides').doc().id;
        _currentGroupId = groupId;
        
        for (var i = 0; i < fleet.length; i++) {
          final v = fleet[i];
          final vPrice = PricingService.calculatePrice(v, _routeInfo!);
          final rideData = {
            'groupId': groupId,
            'groupIndex': i,
            'groupTotal': fleet.length,
            'userId': user!.uid,
            'status': 'searching',
            'pickupAddress': _pickup!.address,
            'pickupLat': _pickup!.lat,
            'pickupLng': _pickup!.lng,
            'destinationAddress': _destination!.address,
            'destinationLat': _destination!.lat,
            'destinationLng': _destination!.lng,
            'vehicleType': v.name,
            'price': vPrice,
            'distanceKm': _routeInfo!.distanceKm,
            'durationMins': _routeInfo!.durationMinutes,
            'paymentMethod': _paymentMethod,
            'createdAt': FieldValue.serverTimestamp(),
          };
          await FirebaseFirestore.instance.collection('rides').add(rideData);
        }
        _listenToGroupStatus(groupId);
      } else {
        final rideData = {
          'userId': user!.uid,
          'status': 'searching',
          'pickupAddress': _pickup!.address,
          'pickupLat': _pickup!.lat,
          'pickupLng': _pickup!.lng,
          'destinationAddress': _destination!.address,
          'destinationLat': _destination!.lat,
          'destinationLng': _destination!.lng,
          'vehicleType': _selectedVehicle.name,
          'price': price,
          'distanceKm': _routeInfo!.distanceKm,
          'durationMins': _routeInfo!.durationMinutes,
          'paymentMethod': _paymentMethod,
          'createdAt': FieldValue.serverTimestamp(),
        };

        final rideId = await DatabaseService().createRide(rideData);
        _currentRideId = rideId;
        _listenToRideStatus(rideId);
      }
    }"""
content = content.replace(old_request, new_request)

# 5. Add listenToGroupStatus
listen_group = """
  void _listenToGroupStatus(String groupId) {
    _rideStatusSub?.cancel();
    _rideStatusSub = FirebaseFirestore.instance.collection('rides')
      .where('groupId', isEqualTo: groupId)
      .snapshots()
      .listen((snapshot) {
        if (!mounted) return;
        
        final rides = snapshot.docs.map((d) => {'id': d.id, ...d.data()}).toList();
        if (rides.isEmpty) return;
        
        RideState newState = RideState.searching;
        if (rides.every((r) => r['status'] == 'completed' || r['status'] == 'cancelled')) {
          newState = RideState.completed;
          _cleanupRide();
        } else if (rides.any((r) => r['status'] == 'in_progress')) {
          newState = RideState.in_progress;
        } else if (rides.any((r) => r['status'] == 'accepted')) {
          newState = RideState.accepted;
        }
        
        setState(() {
          _activeRides = rides;
          _rideState = newState;
        });
    });
  }
"""
content = content.replace("void _listenToRideStatus(String rideId) {", listen_group + "\n  void _listenToRideStatus(String rideId) {")

# 6. Update cleanup
old_cleanup = """    setState(() {
      _pickup = null;
      _destination = null;
      _stops = [];
      _routeInfo = null;
      _driverLat = null;
      _driverLng = null;
      _currentRideId = null;
      _rideState = RideState.initial;
    });"""
new_cleanup = """    setState(() {
      _pickup = null;
      _destination = null;
      _stops = [];
      _routeInfo = null;
      _driverLat = null;
      _driverLng = null;
      _currentRideId = null;
      _currentGroupId = null;
      _activeRides = [];
      _rideState = RideState.initial;
    });"""
content = content.replace(old_cleanup, new_cleanup)

# 7. Cancel logic
old_cancel = """  void _cancelRide() async {
    if (_currentRideId != null) {
      await FirebaseFirestore.instance.collection('rides').doc(_currentRideId).update({'status': 'cancelled'});
      _cleanupRide();
    }
  }"""
new_cancel = """  void _cancelRide() async {
    if (_currentRideId != null) {
      await FirebaseFirestore.instance.collection('rides').doc(_currentRideId).update({'status': 'cancelled'});
    } else if (_currentGroupId != null) {
      final snap = await FirebaseFirestore.instance.collection('rides').where('groupId', isEqualTo: _currentGroupId).get();
      for (var doc in snap.docs) {
        await doc.reference.update({'status': 'cancelled'});
      }
    }
    _cleanupRide();
  }

  void _cancelSpecificRide(String rideId) async {
    await FirebaseFirestore.instance.collection('rides').doc(rideId).update({'status': 'cancelled'});
    // If all are cancelled, it will trigger the group cleanup in listenToGroupStatus
  }"""
content = content.replace(old_cancel, new_cancel)

# 8. Bottom Sheet Logic for Carousel
old_build_bottom_sheet_start = """  Widget _buildBottomSheet() {
    if (_rideState == RideState.accepted || _rideState == RideState.in_progress) {
      if (_currentRideId == null) return const SizedBox.shrink();
      
      final activeState = _rideState == RideState.accepted 
          ? bottom_sheet.RideState.driverArriving 
          : bottom_sheet.RideState.inTransit;
          
      return Align(
        alignment: Alignment.bottomCenter,
        child: bottom_sheet.ActiveRideBottomSheet(
          state: activeState,
          vehicle: _selectedVehicle,
          progress: 0.5,
          onCancel: _cancelRide,
        ),
      );
    }"""

new_build_bottom_sheet_start = """  Widget _buildBottomSheet() {
    if (_rideState == RideState.accepted || _rideState == RideState.in_progress) {
      if (_currentGroupId != null && _activeRides.isNotEmpty) {
        return Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            height: 380, // Allow enough height for ActiveRideBottomSheet
            child: PageView.builder(
              controller: _carouselController,
              itemCount: _activeRides.length,
              itemBuilder: (context, index) {
                final ride = _activeRides[index];
                if (ride['status'] == 'completed' || ride['status'] == 'cancelled') return const SizedBox.shrink();
                
                final rState = ride['status'] == 'accepted' 
                    ? bottom_sheet.RideState.driverArriving 
                    : bottom_sheet.RideState.inTransit;
                    
                final vehicleOpt = PricingService.vehicleOptions.firstWhere((v) => v.name == ride['vehicleType'], orElse: () => PricingService.vehicleOptions.first);

                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  child: bottom_sheet.ActiveRideBottomSheet(
                    state: rState,
                    vehicle: vehicleOpt,
                    progress: 0.5,
                    onCancel: () => _cancelSpecificRide(ride['id']),
                    driverId: ride['driverId'],
                    driverName: ride['driverName'] ?? 'Chauffeur ${index + 1}',
                  ),
                );
              },
            ),
          ),
        );
      }
      if (_currentRideId == null) return const SizedBox.shrink();
      
      final activeState = _rideState == RideState.accepted 
          ? bottom_sheet.RideState.driverArriving 
          : bottom_sheet.RideState.inTransit;
          
      return Align(
        alignment: Alignment.bottomCenter,
        child: bottom_sheet.ActiveRideBottomSheet(
          state: activeState,
          vehicle: _selectedVehicle,
          progress: 0.5,
          onCancel: _cancelRide,
        ),
      );
    }"""
content = content.replace(old_build_bottom_sheet_start, new_build_bottom_sheet_start)

# 9. Vehicle selection & Passengers UI
old_vehicles_ui = """            ] else if (_rideState == RideState.route_calculated) ...[
              Text('Choisissez votre véhicule', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: context.textPrimary)),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: PricingService.vehicleOptions.take(2).map((v) => _buildVehicleOption(v, _routeInfo!)).toList(),
              ),"""

new_vehicles_ui = """            ] else if (_rideState == RideState.route_calculated) ...[
              Text('Choisissez votre véhicule', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: context.textPrimary)),
              const SizedBox(height: 16),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: PricingService.vehicleOptions.map((v) => Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: _buildVehicleOption(v, _routeInfo!),
                  )).toList(),
                ),
              ),
              if (_selectedVehicle.id == 'group') ...[
                const SizedBox(height: 16),
                Text('Nombre de passagers', style: TextStyle(fontWeight: FontWeight.bold, color: context.textPrimary)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () { if (_groupPassengers > 7) setState(() => _groupPassengers--); }),
                    Text('$_groupPassengers', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: context.textPrimary)),
                    IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () { setState(() => _groupPassengers++); }),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: context.primary.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, color: context.primary, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('Flotte prévue: ${_getFleetDescription(_groupPassengers)}', style: TextStyle(color: context.primary, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                )
              ],"""
content = content.replace(old_vehicles_ui, new_vehicles_ui)

with open('home_screen.dart', 'w', encoding='utf-8') as f:
    f.write(content)
print("Updated successfully")