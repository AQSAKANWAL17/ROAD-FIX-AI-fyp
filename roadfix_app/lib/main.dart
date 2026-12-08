import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: RoadFixPage(),
  ));
}

class RoadFixPage extends StatefulWidget {
  const RoadFixPage({super.key});
  @override
  State<RoadFixPage> createState() => _RoadFixPageState();
}

class _RoadFixPageState extends State<RoadFixPage> {
  final String baseUrl = "http://127.0.0.1:8000";
  Uint8List? _imageBytes;
  String? _imageName;
  String _result = "Abhi koi photo nahi li";
  bool _loading = false;
  Position? _currentPosition;
  bool _locationPermissionsGranted = false;
  String _locationText = "Location not obtained yet";

  @override
  void initState() {
    super.initState();
    _initLocation();
  }

  Future<void> _initLocation() async {
    LocationPermission permission;
    permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.deniedForever) {
      setState(() {
        _locationText = "Location permissions permanently denied, cannot get location.";
      });
      return;
    }

    if (permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always) {
      setState(() {
        _locationPermissionsGranted = true;
        _getCurrentLocation();
      });
    }
  }

  Future<void> _getCurrentLocation() async {
    try {
      Position position = await Geolocator.getCurrentPosition(
        // desiredAccuracy parameter is deprecated in newer geolocator versions;
      );
      setState(() {
        _currentPosition = position;
        _locationText =
            "Lat: ${position.latitude.toStringAsFixed(5)}\nLon: ${position.longitude.toStringAsFixed(5)}";
      });
    } catch (e) {
      setState(() {
        _locationText = "Error getting location: $e";
      });
    }
  }

  Future<void> _takePhoto() async {
    // Show dialog to choose between camera and gallery, and await the result
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Image Source"),
        content: const Text("Select image from:"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'gallery'),
            child: const Text("Gallery"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'camera'),
            child: const Text("Camera"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel"),
          ),
        ],
      ),
    );

    // If dialog was dismissed without a button press, return
    if (choice == null) return;

    final picker = ImagePicker();
    XFile? file;

    if (choice == 'camera') {
      file = await picker.pickImage(source: ImageSource.camera);
    } else if (choice == 'gallery') {
      file = await picker.pickImage(source: ImageSource.gallery);
    } else {
      return; // Cancel or unexpected choice
    }

    // Handle cancellation / no image selected
    if (file == null) return;

    // Read image bytes and update state (file is non-null after the check above)
    final bytes = await file!.readAsBytes();
    setState(() {
      _imageBytes = bytes;
      _imageName = file!.name;
      _result = "Photo mil gayi, ab check karen dabayen";
    });
  }

  Future<void> _checkRoad() async {
    if (_imageBytes == null) {
      setState(() {
        _result = "Pehle photo len";
      });
      return;
    }

    if (!_locationPermissionsGranted || _currentPosition == null) {
      setState(() {
        _result = "Location permission not granted or unavailable. Please get location first.";
      });
      return;
    }

    setState(() {
      _loading = true;
      _result = "Check ho raha hai...";
    });

    try {
      var request = http.MultipartRequest('POST', Uri.parse('$baseUrl/api/report'));
      request.files.add(http.MultipartFile.fromBytes(
        'file',
        _imageBytes!,
        filename: _imageName ?? 'road.jpg',
      ));
      request.fields['lat'] = _currentPosition!.latitude.toString();
      request.fields['lon'] = _currentPosition!.longitude.toString();
      request.fields['accel_spike'] = "0.0";

      var response = await request.send();
      var resBody = await response.stream.bytesToString();
      var data = jsonDecode(resBody);

      setState(() {
        _loading = false;
      });

      if (data['damage_found'] == true) {
        String damageType = data['damage'] ?? 'Unknown';
        String confidence = data['confidence'] ?? '0%';
        String severity = data['severity'] ?? 'Unknown';
        String authority = data['authority'] ?? 'Unassigned';
        String estRepairDays = "Unknown";

        if (severity == "High") {
          estRepairDays = "3 days";
        } else if (severity == "Medium") {
          estRepairDays = "7 days";
        } else if (severity == "Low") {
          estRepairDays = "14 days";
        }

        setState(() {
          _result = "Damage: $damageType\n"
              "Confidence: $confidence\n"
              "Severity: $severity\n"
              "Authority: $authority\n"
              "Est. Repair: $estRepairDays\n"
              "Status: Pending";
        });
      } else {
        setState(() {
          _result = "No damage detected in this photo.\n" + (data['message'] ?? '');
        });
      }
    } catch (e) {
      setState(() {
        _loading = false;
        _result = "Error connecting to backend: $e";
      });
    }
  }

  Future<void> _refreshLocation() async {
    setState(() {
      _locationText = "Getting current location...";
    });
    await _getCurrentLocation();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Road Fix - Sadak Check Karen"),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (_imageBytes != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(_imageBytes!, height: 250, fit: BoxFit.cover),
              )
            else
              Container(
                height: 250,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.photo, size: 80, color: Colors.grey),
              ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _takePhoto,
              icon: const Icon(Icons.camera_alt),
              label: const Text("Photo Uploadi"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.location_on, color: Colors.teal, size: 20),
                        const SizedBox(width: 8),
                        const Text(
                          "Current Location:",
                          style:
                              TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _locationText,
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                      softWrap: true,
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      onPressed: _refreshLocation,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text("Get Location"),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.teal.shade100,
                        foregroundColor: Colors.teal,
                        minimumSize: const Size(double.infinity, 30),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _loading ? null : _checkRoad,
              icon: _loading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search),
              label: Text(_loading ? "Check ho raha hai..." : "Sadak Check Karen"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.teal.shade200),
              ),
              child: Text(
                _result,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              kIsWeb ? "Web Mode - Chrome" : "Mobile Mode",
              style: const TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

