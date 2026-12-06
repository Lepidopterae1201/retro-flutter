// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/podcasts/feed.dart';
import 'package:retro_phalene/podcasts/podcasts.dart';

const rss = '''<?xml version="1.0"?>
<rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd" version="2.0">
 <channel>
  <title>Le Podcast</title>
  <itunes:image href="https://x.test/cover.jpg"/>
  <item>
   <title>Ancien</title>
   <guid>old</guid>
   <pubDate>Wed, 02 Oct 2024 10:00:00 +0200</pubDate>
   <enclosure url="https://x.test/old.mp3?x=1" type="audio/mpeg"/>
  </item>
  <item>
   <title>Récent : l'épisode / 2</title>
   <guid>new</guid>
   <pubDate>Fri, 15 Nov 2024 06:30:00 GMT</pubDate>
   <enclosure url="https://x.test/new" type="audio/mp4"/>
  </item>
  <item><title>Sans audio</title></item>
 </channel>
</rss>''';

void main() {
  test('a feed gives its title, picture and episodes, newest first', () {
    final feed = parseFeed(rss, 'https://x.test/feed');
    expect(feed.title, 'Le Podcast');
    expect(feed.image, 'https://x.test/cover.jpg');
    expect(feed.episodes.map((e) => e.guid), ['new', 'old']);
  });

  test('dates are read with their time zone', () {
    expect(
      parseRssDate('Wed, 02 Oct 2024 10:00:00 +0200'),
      DateTime.utc(2024, 10, 2, 8),
    );
    expect(
      parseRssDate('Fri, 15 Nov 2024 06:30:00 GMT'),
      DateTime.utc(2024, 11, 15, 6, 30),
    );
    expect(parseRssDate('not a date'), isNull);
  });

  test('file names are safe and carry the date and the extension', () {
    final feed = parseFeed(rss, 'u');
    expect(
      fileNameOf(feed.episodes[0]),
      '2024-11-15 Récent _ l\'épisode _ 2.m4a',
    );
    expect(fileNameOf(feed.episodes[1]), '2024-10-02 Ancien.mp3');
    expect(safeName('../..').startsWith('.'), isFalse);
    expect(safeName('   '), '_');
  });

  test('only new episodes among the latest ones are fetched', () {
    final feed = parseFeed(rss, 'u');
    expect(
      toFetch(
        feed.episodes,
        2,
        seen: {'old'},
        have: (_) => false,
      ).map((e) => e.guid),
      ['new'],
    );
    expect(
      toFetch(feed.episodes, 1, seen: {}, have: (e) => e.guid == 'new'),
      isEmpty,
    );
  });

  test('search answers keep only podcasts with a feed', () {
    final hits = parseHits(
      '{"results":[{"collectionName":"A","artistName":"B","feedUrl":"https://f/a"},'
      '{"collectionName":"No feed"}]}',
    );
    expect(hits.length, 1);
    expect((hits.single.title, hits.single.feed), ('A', 'https://f/a'));
  });
}
