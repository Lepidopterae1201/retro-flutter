import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/library/library.dart';
import 'package:retro_phalene/network/server.dart';

/// An MP3 with a title and an artist, followed by silent frames.
Uint8List mp3(String title, String artist) {
  List<int> frame(String id, String text) {
    final body = [3, ...utf8.encode(text)];
    return [...ascii.encode(id), 0, 0, 0, body.length, 0, 0, ...body];
  }

  final tags = [...frame('TIT2', title), ...frame('TPE1', artist)];
  // MPEG1 layer III, 128 kb/s, 44.1 kHz: 417 bytes a frame.
  final audio = [0xff, 0xfb, 0x90, 0x00, ...List.filled(413, 0)];
  return Uint8List.fromList([
    ...ascii.encode('ID3'),
    4,
    0,
    0,
    0,
    0,
    0,
    tags.length,
    ...tags,
    for (var i = 0; i < 20; i++) ...audio,
  ]);
}

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('library'));
  tearDown(() => temp.deleteSync(recursive: true));

  test('importing the same name twice keeps both', () {
    final library = Library(temp);
    library.place('a.mp3').writeAsBytesSync(mp3('A', 'x'));
    library.place('a.mp3').writeAsBytesSync(mp3('A', 'x'));
    expect(library.songs().length, 2);
  });

  test('a new title is written and read back, accents included', () {
    final file = File('${temp.path}/a.mp3')
      ..writeAsBytesSync(mp3('Avant', 'Quelqu’un'));
    Library.rename(file, 'Ni ange ni démon');
    expect(Library.title(file), 'Ni ange ni démon');
    expect(Library(temp).songs().length, 1);
  });

  test('a file without tags is shown under its name', () {
    final file = File('${temp.path}/Sans titre.mp3')
      ..writeAsBytesSync([1, 2, 3]);
    expect(Library.title(file), 'Sans titre');
  });

  test('the local server answers', () async {
    final server = LocalServer();
    await server.start(port: 0);
    final client = HttpClient();
    final response = await (await client.get(
      '127.0.0.1',
      server.port,
      '/',
    )).close();
    expect(await response.transform(utf8.decoder).join(), contains('Phalène'));
    client.close();
    await server.stop();
  });
}
