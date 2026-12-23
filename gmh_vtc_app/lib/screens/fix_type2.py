import re

with open('c:\\gmh_vtc_app\\gmh_vtc_app\\lib\\screens\\home_screen.dart', 'r', encoding='utf-8') as f:
    content = f.read()

# 1. Restore _rideStatusSub type
content = content.replace("StreamSubscription<dynamic>? _rideStatusSub;", "StreamSubscription<DocumentSnapshot>? _rideStatusSub;")
# 2. Add _groupStatusSub
content = content.replace("StreamSubscription<DocumentSnapshot>? _rideStatusSub;", "StreamSubscription<DocumentSnapshot>? _rideStatusSub;\n  StreamSubscription<QuerySnapshot>? _groupStatusSub;")

# 3. Update _listenToGroupStatus to use _groupStatusSub
content = content.replace("_rideStatusSub?.cancel();", "_rideStatusSub?.cancel();\n    _groupStatusSub?.cancel();")
content = content.replace("_rideStatusSub = FirebaseFirestore.instance.collection('rides')", "_groupStatusSub = FirebaseFirestore.instance.collection('rides')")

# We might accidentally replace _rideStatusSub?.cancel() multiple times if we run this carelessly, but let's just make it precise.
# Actually, wait, _rideStatusSub is declared once. _rideStatusSub?.cancel() is used in _listenToGroupStatus, _listenToRideStatus, and dispose.
# If we replace ALL `_rideStatusSub?.cancel();` with `_rideStatusSub?.cancel();\n    _groupStatusSub?.cancel();` it perfectly cancels both in all 3 places!

with open('c:\\gmh_vtc_app\\gmh_vtc_app\\lib\\screens\\home_screen.dart', 'w', encoding='utf-8') as f:
    f.write(content)

print("Type fixed with group sub!")
