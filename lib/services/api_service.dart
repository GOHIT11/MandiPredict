import 'dart:convert';

import 'package:http_parser/http_parser.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../models/prediction_response.dart';

class MandiApiService {
  // static const String baseUrl = 'http://10.0.2.2:8000';
  // static const String baseUrl = 'http://10.213.34.2:8000'; // Real Wi-Fi IP

  static String get baseUrl {
    const configuredUrl = String.fromEnvironment('API_BASE_URL');
    if (configuredUrl.isNotEmpty) return configuredUrl;
    if (kIsWeb) return 'http://127.0.0.1:8000';
    // accessing localhost from Android emulator
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  // ... (previous methods fetchOptions, fetchPrediction, optimizeProfile)

  Future<String> sendChat(String message, XFile? image,
      {String? audioPath}) async {
    final url = Uri.parse('$baseUrl/chat');
    try {
      final request = http.MultipartRequest('POST', url);
      request.fields['message'] = message;

      if (image != null) {
        request.files.add(
          http.MultipartFile.fromBytes(
            'image',
            await image.readAsBytes(),
            filename: image.name,
            contentType: MediaType('image', 'jpeg'), // Assuming jpeg/png
          ),
        );
      }

      if (audioPath != null) {
        request.files.add(
          await http.MultipartFile.fromPath(
            'audio',
            audioPath,
            contentType: MediaType('audio', 'm4a'),
          ),
        );
      }

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['response'];
      } else {
        throw Exception('Chat failed: ${response.statusCode} ${response.body}');
      }
    } catch (e) {
      debugPrint("Chat Error: $e");
      throw Exception('Failed to send message: $e');
    }
  }

  Future<Map<String, dynamic>> fetchOptions({
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final url = Uri.parse('$baseUrl/options');
    debugPrint('Fetching options from: $url');
    try {
      final response = await http.get(url).timeout(timeout);
      debugPrint('Response status: ${response.statusCode}');
      debugPrint('Response body: ${response.body}');

      if (response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('Failed to load options: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('Error fetching options: $e');
      throw Exception('Connection error: $e');
    }
  }

  Future<Map<String, dynamic>> fetchDistricts({
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final url = Uri.parse('$baseUrl/districts');
    debugPrint('Fetching districts from: $url');
    try {
      final response = await http.get(url).timeout(timeout);
      if (response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('Failed to load districts: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('Error fetching districts: $e');
      throw Exception('Connection error: $e');
    }
  }

  Future<PredictionResponse> fetchPrediction({
    required String mandi,
    required String commodity,
  }) async {
    final url = Uri.parse('$baseUrl/predict');
    debugPrint('Fetching prediction from: $url');
    try {
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: json.encode({'mandi': mandi, 'commodity': commodity}),
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        return PredictionResponse.fromJson(json.decode(response.body));
      } else {
        throw Exception('Failed to load prediction: ${response.body}');
      }
    } catch (e) {
      debugPrint('Error fetching prediction: $e');
      throw Exception('Connection error: $e');
    }
  }

  Future<Map<String, dynamic>> optimizeProfile({
    required List<String> mandis,
    required String commodity,
    required double quantityQuintal,
    required int storageDaysMax,
    required double storageCost,
    required double transportCost,
    required Map<String, double> distanceToMandi, // Mandi -> KM
  }) async {
    final url = Uri.parse('$baseUrl/optimize');
    debugPrint('Optimizing profile: $url');
    try {
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: json.encode({
              'mandis': mandis,
              'commodity': commodity,
              'quantity_quintal': quantityQuintal,
              'storage_days_max': storageDaysMax,
              'storage_cost_per_quintal_per_day': storageCost,
              'transport_cost_per_km_per_quintal': transportCost,
              'distance_to_mandi': distanceToMandi,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        throw Exception('Failed to optimize: ${response.body}');
      }
    } catch (e) {
      debugPrint('Error optimizing: $e');
      throw Exception('Optimization error: $e');
    }
  }
}
