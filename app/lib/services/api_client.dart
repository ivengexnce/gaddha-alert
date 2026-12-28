import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/navigation.dart';
import '../models/pothole.dart';
import '../models/queued_report.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;
  const ApiException(this.statusCode, this.message);

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// Sole network boundary for the Flutter app. Never talks directly to the DB.
class ApiClient {
  final String baseUrl;
  final String? bearerToken;
  final http.Client _http;

  ApiClient({
    required this.baseUrl,
    this.bearerToken,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  Map<String, String> get headers => {
        'Content-Type': 'application/json',
        if (bearerToken != null && bearerToken!.isNotEmpty)
          'Authorization': 'Bearer $bearerToken',
      };

  Map<String, String> get authOnlyHeaders => {
        if (bearerToken != null && bearerToken!.isNotEmpty)
          'Authorization': 'Bearer $bearerToken',
      };

  String resolveUrl(String pathOrUrl) {
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      return pathOrUrl;
    }
    final normalized = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return '$normalized$pathOrUrl';
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final normalized = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$normalized/api/v1$path').replace(queryParameters: query);
  }

  Future<List<PotholeItem>> fetchPotholes({String? bbox, String? roadClass}) async {
    final query = <String, String>{};
    if (bbox != null) query['bbox'] = bbox;
    if (roadClass != null && roadClass != 'all') query['road_class'] = roadClass;
    final res = await _http
        .get(_uri('/potholes', query.isEmpty ? null : query), headers: headers)
        .timeout(const Duration(seconds: 10));

    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, _extractError(res.body));
    }

    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final items = (body['items'] as List<dynamic>? ?? []);
    return items
        .map((e) => PotholeItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<PlaceSuggestion>> geocode(String query) async {
    final res = await _http
        .get(_uri('/geocode', {'q': query, 'limit': '5'}), headers: headers)
        .timeout(const Duration(seconds: 8));
    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, _extractError(res.body));
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final items = body['items'] as List<dynamic>? ?? [];
    return items
        .map((e) => PlaceSuggestion.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<NavRoute> fetchRoute({
    required double startLat,
    required double startLon,
    required double endLat,
    required double endLon,
    required String destinationLabel,
    required bool isCarProfile,
  }) async {
    final res = await _http
        .get(
          _uri('/route', {
            'start_lat': startLat.toStringAsFixed(6),
            'start_lon': startLon.toStringAsFixed(6),
            'end_lat': endLat.toStringAsFixed(6),
            'end_lon': endLon.toStringAsFixed(6),
            'profile': isCarProfile ? 'driving' : 'cycling',
          }),
          headers: headers,
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, _extractError(res.body));
    }
    return NavRoute.fromJson(
      jsonDecode(res.body) as Map<String, dynamic>,
      destinationLabel,
    );
  }

  Future<({String token, String email, String role})> login(
    String email,
    String password,
  ) async {
    final res = await _http
        .post(
          _uri('/auth/login'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email.trim(), 'password': password}),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, _extractError(res.body));
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final user = body['user'] as Map<String, dynamic>;
    return (
      token: body['access_token'] as String,
      email: user['email'] as String,
      role: user['role'] as String,
    );
  }

  Future<({String deviceId, String deviceToken})> registerPhoneDevice({
    required String userJwt,
    String label = 'Flutter Prototype Phone',
  }) async {
    final res = await _http
        .post(
          _uri('/auth/register-device'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $userJwt',
          },
          body: jsonEncode({'label': label, 'kind': 'phone_prototype'}),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, _extractError(res.body));
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return (
      deviceId: body['device_id'] as String,
      deviceToken: body['device_token'] as String,
    );
  }

  Future<Map<String, dynamic>> submitReport(QueuedReport report) async {
    final res = await _http
        .post(
          _uri('/reports'),
          headers: headers,
          body: jsonEncode(report.toApiJson()),
        )
        .timeout(const Duration(seconds: 12));

    if (res.statusCode != 200 && res.statusCode != 201) {
      throw ApiException(res.statusCode, _extractError(res.body));
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> uploadReportImage({
    required String reportId,
    required String filePath,
    String blurStatus = 'pending',
  }) async {
    final req = http.MultipartRequest(
      'POST',
      _uri('/reports/$reportId/image'),
    );
    req.headers.addAll(authOnlyHeaders);
    req.fields['blur_status'] = blurStatus;
    req.files.add(await http.MultipartFile.fromPath('file', filePath));

    final streamed = await req.send().timeout(const Duration(seconds: 20));
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode != 200 && streamed.statusCode != 201) {
      throw ApiException(streamed.statusCode, _extractError(body));
    }
    return jsonDecode(body) as Map<String, dynamic>;
  }

  Future<void> requestDataDeletion() async {
    final res = await _http
        .post(_uri('/me/data-deletion'),
            headers: headers, body: jsonEncode({'scope': 'account_and_devices'}))
        .timeout(const Duration(seconds: 10));

    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, _extractError(res.body));
    }
  }

  String _extractError(String body) {
    try {
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final err = decoded['error'] as Map<String, dynamic>?;
      return err?['message'] as String? ?? 'Request failed';
    } catch (_) {
      return 'Request failed';
    }
  }
}
