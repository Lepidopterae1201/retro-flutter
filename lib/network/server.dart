import 'dart:io';

/// Smallest possible local server, to learn what each system allows (Jam).
class LocalServer {
  HttpServer? _server;

  bool get running => _server != null;
  int get port => _server?.port ?? 0;

  Future<void> start({int port = 8080}) async {
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server = server;
    server.listen((request) async {
      request.response.headers.contentType = ContentType.html;
      request.response.write(
        '<meta charset="utf-8"><h1>Retro Phalène répond</h1>'
        '<p>${DateTime.now().toIso8601String()}</p>',
      );
      await request.response.close();
    });
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  static Future<List<String>> addresses() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    return [for (final i in interfaces) ...i.addresses.map((a) => a.address)];
  }
}
