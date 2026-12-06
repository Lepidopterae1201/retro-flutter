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

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/data/artist_images.dart';
import 'package:shared_preferences/shared_preferences.dart';

String answer(String name, [String url = 'https://x/images/artist/a/1.jpg']) =>
    jsonEncode({
      'data': [
        {'name': name, 'picture_big': url},
      ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late List<Uri> asked;
  var wifi = true;

  Future<ArtistImages> images() async {
    SharedPreferences.setMockInitialValues({});
    return ArtistImages(
      Directory('${folder.path}/i'),
      await SharedPreferences.getInstance(),
      onWifi: () async => wifi,
      fetch: (address) async {
        asked.add(address);
        return address.host == 'x' ? [9] : utf8.encode(answer('Éloïse'));
      },
    );
  }

  setUp(() {
    folder = Directory.systemTemp.createTempSync('images');
    asked = [];
    wifi = true;
  });
  tearDown(() => folder.deleteSync(recursive: true));

  test('a picture follows the name, whatever its capitals', () async {
    final store = await images();
    await store.set('Éloïse / 東京', [1]);
    expect(store.of('éloïse / 東京')!.readAsBytesSync(), [1]);
    expect(store.of('Autre'), isNull);
    await store.remove('ÉLOÏSE / 東京');
    expect(store.of('Éloïse / 東京'), isNull);
  });

  test('nothing is asked unless allowed, and on the right network', () async {
    final store = await images();
    await store.want('Éloïse');
    wifi = false;
    store.allow(Download.wifi);
    await store.want('Éloïse');
    expect(asked, isEmpty);
    wifi = true;
    await store.want('Éloïse');
    expect(asked.first.queryParameters['q'], 'Éloïse');
    expect(store.of('éloïse')!.readAsBytesSync(), [9]);
  });

  test('a chosen picture wins, a removed one does not come back', () async {
    final store = await images();
    store.allow(Download.always);
    await store.want('Éloïse');
    expect(store.chosen('Éloïse'), isNull);
    await store.set('Éloïse', [1]);
    expect(store.of('Éloïse')!.readAsBytesSync(), [1]);
    await store.remove('Éloïse');
    store.allow(Download.always);
    await store.want('Éloïse');
    expect(store.of('Éloïse'), isNull);
    expect(asked, hasLength(2));
  });

  test('only the artist of the same name, with a real picture', () {
    expect(deezerPicture(answer('eloise'), 'Éloïse'), isNotNull);
    expect(deezerPicture(answer('Eloise Band'), 'Éloïse'), isNull);
    expect(
      deezerPicture(answer('Éloïse', 'https://x/images/artist//1'), 'Éloïse'),
      isNull,
    );
  });

  test('names of the Android pictures', () {
    expect(
      androidArtist('artistImages/custom_artist_images/#77#Bob_Lennon.jpeg'),
      androidName('Bob Lennon'),
    );
    expect(androidArtist('artistImages/prefs/custom_artist_image.xml'), isNull);
  });
}
