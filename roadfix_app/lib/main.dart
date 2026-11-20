import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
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

  Future<void> _takePhoto() async {
    final picker = ImagePicker();
    final XFile? file = await picker.pickImage(source: ImageSource.gallery);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    setState(() {
      _imageBytes = bytes;
      _imageName = file.name;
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
    setState(() {
      _loading = true;
      _result = "Check ho raha hai...";
    });
    try {
      var request = http.MultipartRequest('POST', Uri.parse('$baseUrl/predict'));
      request.files.add(http.MultipartFile.fromBytes(
        'file',
        _imageBytes!,
        filename: _imageName ?? 'road.jpg',
      ));
      var response = await request.send();
      var resBody = await response.stream.bytesToString();
      var data = jsonDecode(resBody);
      setState(() {
        _result = "Nateeja: ${data['prediction'] ?? data}";
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _result = "Error: Backend chal raha hai? $e";
        _loading = false;
      });
    }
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
              icon: const Icon(Icons.photo_library),
              label: const Text("Photo Len"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _loading ? null : _checkRoad,
              icon: const Icon(Icons.search),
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
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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

