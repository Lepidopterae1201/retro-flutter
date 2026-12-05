import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A GET request. Throws when the site cannot be reached or refuses.
Future<Uint8List> download(Uri url, {String agent = 'PhaleneMusic/1.0'}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final request = await client.getUrl(url);
    request.headers.set(HttpHeaders.userAgentHeader, agent);
    final response = await request.close();
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}', uri: url);
    }
    final bytes = BytesBuilder();
    await response.timeout(const Duration(seconds: 30)).forEach(bytes.add);
    return bytes.takeBytes();
  } finally {
    client.close();
  }
}

Future<String> downloadText(
  Uri url, {
  String agent = 'PhaleneMusic/1.0',
}) async => utf8.decode(await download(url, agent: agent));
