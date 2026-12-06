// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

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

/// Saves what [url] gives into [target], following redirects, and tells how far
/// it went (0 to 1, or null when the size is unknown). The file only appears
/// once complete.
Future<void> downloadTo(
  Uri url,
  File target, {
  void Function(double? done)? onProgress,
  String agent = 'PhaleneMusic/1.1',
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  final part = File('${target.path}.part');
  try {
    final request = await client.getUrl(url);
    request.followRedirects = true;
    request.maxRedirects = 10;
    request.headers.set(HttpHeaders.userAgentHeader, agent);
    final response = await request.close();
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}', uri: url);
    }
    await target.parent.create(recursive: true);
    final sink = part.openWrite();
    var got = 0;
    final total = response.contentLength;
    try {
      await for (final chunk in response.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        got += chunk.length;
        onProgress?.call(total > 0 ? got / total : null);
      }
    } finally {
      await sink.close();
    }
    await part.rename(target.path);
  } catch (_) {
    if (part.existsSync()) part.deleteSync();
    rethrow;
  } finally {
    client.close();
  }
}
