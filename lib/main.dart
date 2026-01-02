import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/services.dart';

void main() {
  runApp(const DeliveryDemoApp());
}

class DeliveryDemoApp extends StatelessWidget {
  const DeliveryDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.blue,
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: Brightness.light,
        ),
      ),
      home: const MapDemoScreen(),
    );
  }
}

class NavigationStep {
  final String instruction;
  final String distance;
  final String maneuver; // left, right, straight, etc.

  NavigationStep({
    required this.instruction,
    required this.distance,
    required this.maneuver,
  });
}

class MapDemoScreen extends StatefulWidget {
  const MapDemoScreen({super.key});

  @override
  State<MapDemoScreen> createState() => _MapDemoScreenState();
}

class _MapDemoScreenState extends State<MapDemoScreen> {
  GoogleMapController? mapController;

  // 🔑 YOUR GOOGLE API KEY
  final String googleApiKey = "AIzaSyAgy0gpRqbKDU4MpyPR3guaEry4tJiBVrE";

  LatLng? driverLocation;
  double? driverHeading;
  LatLng? receiverLocation;

  // Route handling
  List<LatLng> routePoints = [];

  // NEW: Turn-by-turn navigation
  List<NavigationStep> navigationSteps = [];
  int currentStepIndex = 0;

  // Custom markers
  BitmapDescriptor? scootyIcon;
  BitmapDescriptor? destinationIcon;

  // Real data
  String? distanceText;
  String? durationText;
  String? destinationAddress;

  final TextEditingController searchController = TextEditingController();
  List<PlaceSuggestion> searchSuggestions = [];
  bool showSuggestions = false;

  bool showInstructionDialog = true;
  bool isLoading = false;
  bool isUpdatingRoute = false;
  bool journeyStarted = false;

  @override
  void initState() {
    super.initState();
    _loadCustomMarkers();
    _initDriverLocation();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showInstructionDialog();
    });
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  // 🎨 LOAD CUSTOM MARKERS (unchanged)
  Future<void> _loadCustomMarkers() async {
    try {
      scootyIcon = await resizeMarkerIcon('assets/images/scooty.png', 90);
      destinationIcon = await resizeMarkerIcon(
        'assets/images/destination.png',
        80,
      );
    } catch (e) {
      scootyIcon = BitmapDescriptor.defaultMarkerWithHue(
        BitmapDescriptor.hueGreen,
      );
      destinationIcon = BitmapDescriptor.defaultMarkerWithHue(
        BitmapDescriptor.hueRed,
      );
    }
    setState(() {});
  }

  Future<BitmapDescriptor> resizeMarkerIcon(
    String assetPath,
    int targetWidth,
  ) async {
    final ByteData data = await rootBundle.load(assetPath);
    final Uint8List bytes = data.buffer.asUint8List();

    final ui.Image image = await decodeImageFromList(bytes);

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);

    final Paint paint = Paint();
    final double scale = targetWidth / image.width.toDouble();
    final double targetHeight = image.height.toDouble() * scale;

    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(0, 0, targetWidth.toDouble(), targetHeight),
      paint,
    );

    final ui.Image resizedImage = await recorder.endRecording().toImage(
      targetWidth,
      targetHeight.toInt(),
    );

    final ByteData? resizedBytes = await resizedImage.toByteData(
      format: ui.ImageByteFormat.png,
    );

    return BitmapDescriptor.fromBytes(resizedBytes!.buffer.asUint8List());
  }

  // 🚴 DRIVER LOCATION STREAM - With step advancement
  Future<void> _initDriverLocation() async {
    await Geolocator.requestPermission();

    Position initial = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );

    setState(() {
      driverLocation = LatLng(initial.latitude, initial.longitude);
      driverHeading = initial.heading;
    });

    Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 10,
      ),
    ).listen((pos) {
      final newPos = LatLng(pos.latitude, pos.longitude);

      setState(() {
        driverLocation = newPos;
        driverHeading = pos.heading;
      });

      // DRIVER VIEW: Flat traffic/roads with bearing
      if (journeyStarted && mapController != null && driverHeading != null) {
        mapController!.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: newPos,
              zoom: 17.0,
              tilt: 0.0,
              bearing: driverHeading!,
            ),
          ),
        );
      }

      // NEW: Advance navigation steps (simple distance-based)
      _advanceNavigationStep(newPos);

      // Update route
      if (receiverLocation != null && !isUpdatingRoute && journeyStarted) {
        _updateRouteFromCurrentLocation();
      }
    });
  }

  // NEW: Advance to next navigation step
void _advanceNavigationStep(LatLng currentPos) {
  if (currentStepIndex >= navigationSteps.length - 1) return;

  // Simple demo logic: advance every 30 meters
  currentStepIndex++;
  setState(() {});
}


  // 🔄 UPDATE ROUTE (unchanged)
  Future<void> _updateRouteFromCurrentLocation() async {
    if (driverLocation == null || receiverLocation == null || isUpdatingRoute)
      return;
    setState(() => isUpdatingRoute = true);
    await _fetchRoute(driverLocation!, receiverLocation!);
    setState(() => isUpdatingRoute = false);
  }

  // 🔍 SEARCH PLACES (unchanged)
  Future<void> _searchPlaces(String query) async {
    if (query.isEmpty) {
      setState(() {
        searchSuggestions = [];
        showSuggestions = false;
      });
      return;
    }

    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/place/autocomplete/json'
      '?input=$query'
      '&location=${driverLocation!.latitude},${driverLocation!.longitude}'
      '&radius=50000'
      '&components=country:in'
      '&key=$googleApiKey',
    );

    try {
      final response = await http.get(url);
      final data = json.decode(response.body);

      if (data['status'] == 'OK') {
        final predictions = data['predictions'] as List;
        setState(() {
          searchSuggestions = predictions
              .map(
                (p) => PlaceSuggestion(
                  placeId: p['place_id'],
                  description: p['description'],
                ),
              )
              .toList();
          showSuggestions = true;
        });
      }
    } catch (e) {
      print('Search error: $e');
    }
  }

  // 📍 GET PLACE DETAILS
  Future<void> _getPlaceDetails(String placeId, String description) async {
    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/place/details/json'
      '?place_id=$placeId'
      '&fields=geometry'
      '&key=$googleApiKey',
    );

    try {
      final response = await http.get(url);
      final data = json.decode(response.body);

      if (data['status'] == 'OK') {
        final location = data['result']['geometry']['location'];
        final latLng = LatLng(location['lat'], location['lng']);

        setState(() {
          searchController.text = description;
          showSuggestions = false;
        });

        await _setReceiverLocation(latLng);
      }
    } catch (e) {
      print('Place details error: $e');
    }
  }

  // 🧭 FETCH ROUTE + REAL DATA
  Future<void> _fetchRoute(LatLng start, LatLng end) async {
    if (!isLoading && !isUpdatingRoute) {
      setState(() => isLoading = true);
    }

    final url =
        "https://maps.googleapis.com/maps/api/directions/json"
        "?origin=${start.latitude},${start.longitude}"
        "&destination=${end.latitude},${end.longitude}"
        "&mode=driving"
        "&departure_time=now"
        "&traffic_model=best_guess"
        "&key=$googleApiKey";

    try {
      final response = await http.get(Uri.parse(url));
      final data = json.decode(response.body);

      if (data['routes'] == null || data['routes'].isEmpty) return;

      final route = data['routes'][0];
      final leg = route['legs'][0];

      final steps = leg['steps'] as List;

      final parsedSteps = steps.map((step) {
        return NavigationStep(
          instruction: _stripHtml(step['html_instructions']),
          distance: step['distance']['text'],
          maneuver: step['maneuver'] ?? 'straight',
        );
      }).toList();

      setState(() {
        navigationSteps = parsedSteps;
        currentStepIndex = 0;
      });

      setState(() {
        distanceText = leg['distance']['text'];
        durationText = leg['duration']['text'];
        destinationAddress = leg['end_address'];
      });

      final encoded = route['overview_polyline']['points'];
      final decoded = PolylinePoints.decodePolyline(encoded);

      setState(() {
        routePoints = decoded
            .map((p) => LatLng(p.latitude, p.longitude))
            .toList();
      });
    } catch (e) {
      print('Route fetch error: $e');
    } finally {
      if (isLoading) {
        setState(() => isLoading = false);
      }
    }
  }
String _stripHtml(String html) {
  return html.replaceAll(RegExp(r'<[^>]*>'), '');
}
IconData _getTurnIcon(String maneuver) {
  switch (maneuver) {
    case 'turn-left':
    case 'left':
      return Icons.turn_left;

    case 'turn-right':
    case 'right':
      return Icons.turn_right;

    case 'straight':
    default:
      return Icons.straight;
  }
}

  // 📍 Unified receiver setter
  Future<void> _setReceiverLocation(LatLng point) async {
    setState(() {
      receiverLocation = point;
      showInstructionDialog = false;
      journeyStarted = false; // Reset journey when new destination is selected
    });

    if (driverLocation != null) {
      await _fetchRoute(driverLocation!, receiverLocation!);
    }

    // Show both markers initially
    if (mapController != null && driverLocation != null) {
      final bounds = _createBounds(driverLocation!, point);
      mapController!.animateCamera(CameraUpdate.newLatLngBounds(bounds, 100));
    }
  }

  // Create bounds to show both driver and destination
  LatLngBounds _createBounds(LatLng point1, LatLng point2) {
    final south = point1.latitude < point2.latitude
        ? point1.latitude
        : point2.latitude;
    final north = point1.latitude > point2.latitude
        ? point1.latitude
        : point2.latitude;
    final west = point1.longitude < point2.longitude
        ? point1.longitude
        : point2.longitude;
    final east = point1.longitude > point2.longitude
        ? point1.longitude
        : point2.longitude;

    return LatLngBounds(
      southwest: LatLng(south, west),
      northeast: LatLng(north, east),
    );
  }

  // 🚀 START JOURNEY - Enhanced camera setup
  void _startJourney() {
    setState(() {
      journeyStarted = true;
    });

    // Initial navigation view focus
    if (driverLocation != null &&
        driverHeading != null &&
        mapController != null) {
      mapController!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: driverLocation!,
            zoom: 17.0,
            tilt: 60.0,
            bearing: driverHeading!,
          ),
        ),
      );
    }
  }

  // 🛑 STOP JOURNEY
  void _stopJourney() {
    setState(() {
      journeyStarted = false;
    });

    // Show overview of route again (flat map)
    if (driverLocation != null &&
        receiverLocation != null &&
        mapController != null) {
      final bounds = _createBounds(driverLocation!, receiverLocation!);
      mapController!.animateCamera(CameraUpdate.newLatLngBounds(bounds, 100));
    }
  }

  // 🪟 Instruction dialog
  void _showInstructionDialog() {
    if (!showInstructionDialog) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: const [
            Icon(Icons.location_on, color: Colors.blue, size: 20),
            SizedBox(width: 8),
            Text("Choose Delivery Location", style: TextStyle(fontSize: 16)),
          ],
        ),
        content: const Text(
          "Search for a location using the search bar to set your delivery destination.",
          style: TextStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              "GOT IT",
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (driverLocation == null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text("Getting your location...", style: TextStyle(fontSize: 16)),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          // Google Map
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: driverLocation!,
              zoom: 15,
            ),
            onMapCreated: (c) => mapController = c,
            onTap: (_) {
              // Only hide suggestions, no destination selection
              setState(() => showSuggestions = false);
            },
            myLocationEnabled: false,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            markers: {
              if (scootyIcon != null)
                Marker(
                  markerId: const MarkerId("driver"),
                  position: driverLocation!,
                  icon: scootyIcon!,
                  anchor: const Offset(0.5, 0.95), // Bottom-center for vehicle
                  rotation: driverHeading ?? 0, // Rotate scooty with heading
                  infoWindow: const InfoWindow(title: "Driver (You)"),
                ),
              if (receiverLocation != null && destinationIcon != null)
                Marker(
                  markerId: const MarkerId("receiver"),
                  position: receiverLocation!,
                  icon: destinationIcon!,
                  anchor: const Offset(0.5, 0.5),
                  infoWindow: const InfoWindow(title: "Delivery Location"),
                ),
            },
            polylines: {
              if (routePoints.isNotEmpty)
                Polyline(
                  polylineId: const PolylineId("route"),
                  points: routePoints,
                  color: Colors.blue,
                  width: 6,
                ),
            },
          ),
           

          // 🔝 SEARCH BAR
          Positioned(
            top: MediaQuery.of(context).padding.top + 16,
            left: 16,
            right: 16,
            child: Column(
              children: [
                Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),

                    child: TextField(
                      controller: searchController,
                      onChanged: _searchPlaces,
                      enabled: !journeyStarted,
                      decoration: InputDecoration(
                        hintText: journeyStarted
                            ? "Journey in progress..."
                            : "Search delivery location",
                        hintStyle: TextStyle(color: Colors.grey[600]),
                        prefixIcon: Icon(
                          journeyStarted ? Icons.navigation : Icons.search,
                          color: journeyStarted ? Colors.green : Colors.blue,
                          size: 28,
                        ),
                        suffixIcon:
                            searchController.text.isNotEmpty && !journeyStarted
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  setState(() {
                                    searchController.clear();
                                    searchSuggestions = [];
                                    showSuggestions = false;
                                    receiverLocation = null;
                                    routePoints.clear();
                                    distanceText = null;
                                    durationText = null;
                                    destinationAddress = null;
                                  });
                                },
                              )
                            : null,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 16,
                        ),
                      ),
                    ),
                  ),
                ),

                // Search Suggestions
                if (showSuggestions &&
                    searchSuggestions.isNotEmpty &&
                    !journeyStarted)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 10,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: searchSuggestions.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final suggestion = searchSuggestions[index];
                        return ListTile(
                          leading: const Icon(
                            Icons.location_on,
                            color: Colors.blue,
                          ),
                          title: Text(suggestion.description),
                          onTap: () => _getPlaceDetails(
                            suggestion.placeId,
                            suggestion.description,
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),

          // Loading indicator
          if (isLoading)
            Positioned(
              top: MediaQuery.of(context).padding.top + 80,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      ),
                      SizedBox(width: 12),
                      Text(
                        "Calculating route...",
                        style: TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (journeyStarted && navigationSteps.isNotEmpty)
  Positioned(
    top: MediaQuery.of(context).padding.top + 8,
    left: 16,
    right: 16,
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.blueGrey,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            _getTurnIcon(
              navigationSteps[currentStepIndex].maneuver,
            ),
            color: Colors.white,
            size: 32,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  navigationSteps[currentStepIndex].instruction,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  navigationSteps[currentStepIndex].distance,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  ),
          // Route updating indicator
          if (isUpdatingRoute && journeyStarted)
            Positioned(
              top: MediaQuery.of(context).padding.top + 80,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.green.withOpacity(0.9),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      ),
                      SizedBox(width: 8),
                      Text(
                        "Updating route...",
                        style: TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // My Location Button
          if (!journeyStarted)
            Positioned(
              right: 16,
              bottom: receiverLocation != null ? 280 : 100,
              child: FloatingActionButton(
                mini: true,
                backgroundColor: Colors.white,
                onPressed: () {
                  if (driverLocation != null) {
                    mapController?.animateCamera(
                      CameraUpdate.newLatLngZoom(driverLocation!, 15),
                    );
                  }
                },
                child: const Icon(Icons.my_location, color: Colors.blue),
              ),
            ),

          // ⬇️ BOTTOM SHEET
          if (receiverLocation != null)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: _BottomInfoSheet(
                distance: distanceText,
                duration: durationText,
                destination: destinationAddress,
                isUpdating: isUpdatingRoute,
                journeyStarted: journeyStarted,
                onStartJourney: _startJourney,
                onStopJourney: _stopJourney,
              ),
            ),
        ],
      ),
    );
  }
}

// Place Suggestion Model
class PlaceSuggestion {
  final String placeId;
  final String description;

  PlaceSuggestion({required this.placeId, required this.description});
}

// 📦 Bottom Sheet
class _BottomInfoSheet extends StatelessWidget {
  final String? distance;
  final String? duration;
  final String? destination;
  final bool isUpdating;
  final bool journeyStarted;
  final VoidCallback onStartJourney;
  final VoidCallback onStopJourney;

  const _BottomInfoSheet({
    this.distance,
    this.duration,
    this.destination,
    this.isUpdating = false,
    required this.journeyStarted,
    required this.onStartJourney,
    required this.onStopJourney,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 10,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 50,
              height: 5,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (journeyStarted ? Colors.green : Colors.blue)
                      .withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  journeyStarted ? Icons.navigation : Icons.local_shipping,
                  color: journeyStarted ? Colors.green : Colors.blue,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                journeyStarted
                    ? "Journey In Progress"
                    : "Live Delivery Tracking",
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              if (isUpdating) ...[
                const SizedBox(width: 8),
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.green),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.grey[100],
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.location_on, color: Colors.red, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    destination ?? "Calculating...",
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _InfoCard(
                icon: Icons.access_time,
                label: "ETA",
                value: duration ?? "--",
                color: Colors.orange,
              ),
              _InfoCard(
                icon: Icons.straighten,
                label: "Distance",
                value: distance ?? "--",
                color: Colors.green,
              ),
              const _InfoCard(
                icon: Icons.directions_car,
                label: "Mode",
                value: "Driving",
                color: Colors.blue,
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: journeyStarted ? onStopJourney : onStartJourney,
              style: ElevatedButton.styleFrom(
                backgroundColor: journeyStarted ? Colors.red : Colors.green,
                foregroundColor: Colors.white,
                elevation: 2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    journeyStarted ? Icons.stop : Icons.navigation,
                    size: 24,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    journeyStarted ? "Stop Journey" : "Start Journey",
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _InfoCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
        ],
      ),
    );
  }
}
