import 'dart:convert';
import 'package:http/http.dart' as http;

class YandexDiskException implements Exception {
  final String message;
  final int? status;
  YandexDiskException(this.message, [this.status]);
  @override
  String toString() => 'YandexDiskException($status): $message';
}

class YandexDiskApi {
  YandexDiskApi({
    required this.accessToken,
    http.Client? client,
    this.baseUrl = 'https://cloud-api.yandex.net/v1/disk',
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client();

  final String accessToken;
  final String baseUrl;
  final Duration timeout;
  final http.Client _client;

  Map<String, String> get _headers => {
        'Authorization': 'OAuth $accessToken',
        'Accept': 'application/json',
      };

  Future<String?> downloadText(String path) async {
    final meta = await _getResource(path);
    final href = meta?['file'] as String?;
    if (href == null) return null;
    final r = await _client.get(Uri.parse(href)).timeout(timeout);
    if (r.statusCode != 200) {
      throw YandexDiskException('download failed', r.statusCode);
    }
    return utf8.decode(r.bodyBytes);
  }

  Future<void> uploadText(String path, String content) async {
    final url = Uri.parse(
        '$baseUrl/resources/upload?path=${Uri.encodeComponent(path)}&overwrite=true');
    final r = await _client.get(url, headers: _headers).timeout(timeout);
    if (r.statusCode != 200) {
      throw YandexDiskException('upload-url failed', r.statusCode);
    }
    final href = jsonDecode(r.body)['href'] as String?;
    if (href == null) throw YandexDiskException('no upload href');
    final put = await _client
        .put(Uri.parse(href),
            headers: {'Content-Type': 'text/plain; charset=utf-8'},
            body: utf8.encode(content))
        .timeout(timeout);
    if (put.statusCode < 200 || put.statusCode >= 300) {
      throw YandexDiskException('upload failed', put.statusCode);
    }
  }

  Future<Map<String, dynamic>?> _getResource(String path) async {
    final url =
        Uri.parse('$baseUrl/resources?path=${Uri.encodeComponent(path)}');
    final r = await _client.get(url, headers: _headers).timeout(timeout);
    if (r.statusCode == 404) return null;
    if (r.statusCode != 200) {
      throw YandexDiskException('resource failed', r.statusCode);
    }
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  void close() => _client.close();
}