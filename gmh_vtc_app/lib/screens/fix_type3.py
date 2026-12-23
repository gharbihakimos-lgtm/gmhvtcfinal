import re

with open('c:\\gmh_vtc_app\\gmh_vtc_app\\lib\\screens\\home_screen.dart', 'r', encoding='utf-8') as f:
    content = f.read()

# Fix the accidental replacement in _listenToRideStatus
old = """  void _listenToRideStatus(String rideId) {
    _rideStatusSub?.cancel();
    _groupStatusSub?.cancel();
    _groupStatusSub = FirebaseFirestore.instance.collection('rides').doc(rideId).snapshots().listen((doc) {"""

new = """  void _listenToRideStatus(String rideId) {
    _rideStatusSub?.cancel();
    _groupStatusSub?.cancel();
    _rideStatusSub = FirebaseFirestore.instance.collection('rides').doc(rideId).snapshots().listen((doc) {"""

content = content.replace(old, new)

with open('c:\\gmh_vtc_app\\gmh_vtc_app\\lib\\screens\\home_screen.dart', 'w', encoding='utf-8') as f:
    f.write(content)

print("Fixed the accidental replacement!")
