// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:xml/xml.dart';

/// One episode of a podcast.
class Episode {
  const Episode({
    required this.guid,
    required this.title,
    required this.url,
    this.published,
    this.mime = '',
  });

  /// Tells episodes apart; the address when the feed gives nothing better.
  final String guid;
  final String title, url, mime;
  final DateTime? published;
}

class Feed {
  const Feed(this.url, this.title, this.image, this.episodes);

  final String url, title;
  final String? image;

  /// Newest first.
  final List<Episode> episodes;
}

const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
  'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
];

/// A date as RSS writes it: `Wed, 02 Oct 2024 10:00:00 +0200`, or `GMT`.
DateTime? parseRssDate(String? text) {
  if (text == null) return null;
  final m = RegExp(
    r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{4})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?\s*([+-]\d{4}|[A-Z]{1,3})?',
  ).firstMatch(text);
  if (m == null) return DateTime.tryParse(text.trim());
  final month = _months.indexOf(m[2]!.toLowerCase()) + 1;
  if (month == 0) return null;
  var date = DateTime.utc(
    int.parse(m[3]!),
    month,
    int.parse(m[1]!),
    int.tryParse(m[4] ?? '') ?? 0,
    int.tryParse(m[5] ?? '') ?? 0,
    int.tryParse(m[6] ?? '') ?? 0,
  );
  final zone = m[7];
  if (zone != null && RegExp(r'^[+-]\d{4}$').hasMatch(zone)) {
    final sign = zone.startsWith('-') ? -1 : 1;
    final offset = Duration(
      hours: int.parse(zone.substring(1, 3)),
      minutes: int.parse(zone.substring(3)),
    );
    date = sign > 0 ? date.subtract(offset) : date.add(offset);
  }
  return date;
}

/// Reads an RSS feed. Throws when it is not one.
Feed parseFeed(String source, String url) {
  final channel = XmlDocument.parse(source).findAllElements('channel').first;
  String? text(XmlElement e, String name) {
    for (final child in e.childElements) {
      if (child.name.local == name && child.innerText.trim().isNotEmpty) {
        return child.innerText.trim();
      }
    }
    return null;
  }

  String? image;
  for (final e in channel.childElements) {
    if (e.name.local == 'image') {
      image = e.getAttribute('href') ?? text(e, 'url') ?? image;
    }
  }
  final episodes = <Episode>[];
  for (final item in channel.findElements('item')) {
    final enclosure = item.findElements('enclosure').firstOrNull;
    final audio = enclosure?.getAttribute('url');
    if (audio == null || audio.isEmpty) continue;
    episodes.add(
      Episode(
        guid: text(item, 'guid') ?? audio,
        title: text(item, 'title') ?? audio,
        url: audio,
        mime: enclosure?.getAttribute('type') ?? '',
        published: parseRssDate(text(item, 'pubDate')),
      ),
    );
  }
  // Without a date, the feed's own order, which is newest first, is kept.
  final dated = episodes.every((e) => e.published != null);
  if (dated) episodes.sort((a, b) => b.published!.compareTo(a.published!));
  return Feed(url, text(channel, 'title') ?? url, image, episodes);
}

/// A name that any file system accepts.
String safeName(String text, [int max = 80]) {
  final clean = text
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f\x7f]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final cut = clean.length > max ? clean.substring(0, max).trim() : clean;
  return cut.isEmpty ? '_' : cut.replaceAll(RegExp(r'^\.+'), '_');
}

/// The extension of the audio file of an episode.
String extensionOf(Episode e) {
  final path = Uri.tryParse(e.url)?.path.toLowerCase() ?? '';
  for (final ext in ['mp3', 'm4a', 'aac', 'ogg', 'opus', 'flac', 'wav']) {
    if (path.endsWith('.$ext')) return ext;
  }
  final mime = e.mime.toLowerCase();
  if (mime.contains('mp4') || mime.contains('m4a')) return 'm4a';
  if (mime.contains('ogg')) return 'ogg';
  return 'mp3';
}

/// The file name of an episode: its date, then its title.
String fileNameOf(Episode e) {
  final d = e.published;
  final day = d == null
      ? ''
      : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ';
  return '${safeName('$day${e.title}', 120)}.${extensionOf(e)}';
}

/// The newest [count] episodes not seen before and not already on the phone.
List<Episode> toFetch(
  List<Episode> episodes,
  int count, {
  required Set<String> seen,
  required bool Function(Episode) have,
}) => [
  for (final e in episodes.take(count))
    if (!seen.contains(e.guid) && !have(e)) e,
];
