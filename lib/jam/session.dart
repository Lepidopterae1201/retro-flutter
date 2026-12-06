// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// The rules of a Jam, as in the Android application.
library;

import '../i18n.dart';
import 'dart:convert';
import 'dart:math';

class JamTrack {
  const JamTrack(this.id, this.title, this.artist, this.duration, this.addedBy);

  final int id;
  final String title;
  final String artist;

  /// In milliseconds.
  final int duration;
  final String addedBy;
}

/// What guests may do to the music; chosen by the host.
enum JamControl {
  none('Aucun'),
  vote('Par vote'),
  free('Libre');

  const JamControl(this._label);

  final String _label;
  String get label => tr(_label);
}

/// A change decided by the guests, to be applied to the player.
sealed class JamAction {
  const JamAction();
}

class Skip extends JamAction {
  const Skip(this.currentId);
  final int currentId;
}

class Previous extends JamAction {
  const Previous(this.currentId);
  final int currentId;
}

class SetPlaying extends JamAction {
  const SetPlaying(this.playing);
  final bool playing;
}

class PlayNow extends JamAction {
  const PlayNow(this.id);
  final int id;
}

class PlayNext extends JamAction {
  const PlayNext(this.id);
  final int id;
}

int _clock() => DateTime.now().millisecondsSinceEpoch;

/// Turns guests' requests into actions: at once when control is free, once most
/// of the guests present agree when it goes by vote.
class JamVotes {
  JamVotes([this.now = _clock]);

  final int Function() now;

  static const _presence = 30000, _skipPause = 3000;

  JamControl _control = JamControl.vote;
  JamControl get control => _control;
  set control(JamControl value) {
    _control = value;
    _skip.clear();
    _next.clear();
    _previous.clear();
    _toggle.clear();
  }

  final _seen = <String, int>{};
  final _skip = <String>{};
  final _next = <int, Set<String>>{};
  final _previous = <String>{};

  /// Votes to pause or to resume, whichever the player is not doing.
  final _toggle = <String>{};
  int? _current;
  bool _playing = false;
  int _lastSkip = -1 << 40;

  /// Guests whose page asked for news lately: the others do not count.
  Set<String> get _present => {
    for (final e in _seen.entries)
      if (now() - e.value < _presence) e.key,
  };

  void saw(String guest) => _seen[guest] = now();

  /// Votes needed: more than half of the guests present.
  int get needed => _present.length ~/ 2 + 1;

  int _count(Set<String>? votes) =>
      votes == null ? 0 : votes.intersection(_present).length;

  int get skipVotes => _count(_skip);
  int get previousVotes => _count(_previous);
  int get toggleVotes => _count(_toggle);
  int nextVotes(int id) => _count(_next[id]);
  bool votedSkip(String guest) => _skip.contains(guest);
  bool votedPrevious(String guest) => _previous.contains(guest);
  bool votedToggle(String guest) => _toggle.contains(guest);
  bool votedNext(String guest, int id) => _next[id]?.contains(guest) ?? false;
  Iterable<int> get chosen => _next.keys;

  void onCurrentSong(int? id) {
    if (id == _current) return;
    _current = id;
    _skip.clear();
    _previous.clear();
    _toggle.clear();
    _next.remove(id);
  }

  void onPlaying(bool playing) {
    if (playing != _playing) _toggle.clear();
    _playing = playing;
  }

  bool _agreed(Set<String> votes, String guest) {
    votes.add(guest);
    if (_count(votes) < needed) return false;
    votes.clear();
    return true;
  }

  /// [id] is the song the guest saw playing, so that a late tap does not skip
  /// the next one.
  JamAction? _move(String guest, int id, Set<String> votes, JamAction action) {
    saw(guest);
    if (control == JamControl.none || id != _current) return null;
    if (control == JamControl.free) {
      // Two people tapping together must not skip two songs.
      if (now() - _lastSkip < _skipPause) return null;
    } else if (!_agreed(votes, guest)) {
      return null;
    }
    _lastSkip = now();
    return action;
  }

  JamAction? requestSkip(String guest, int id) =>
      _move(guest, id, _skip, Skip(id));

  JamAction? requestPrevious(String guest, int id) =>
      _move(guest, id, _previous, Previous(id));

  /// Nothing happens if the player already does what is asked.
  JamAction? requestPlaying(String guest, bool play) {
    saw(guest);
    if (control == JamControl.none || play == _playing) return null;
    if (control == JamControl.vote && !_agreed(_toggle, guest)) return null;
    return SetPlaying(play);
  }

  /// Free control plays the song now; a vote only moves it right after the
  /// current one.
  JamAction? requestSong(String guest, int id) {
    saw(guest);
    if (control == JamControl.none || id == _current) return null;
    if (control == JamControl.free) return PlayNow(id);
    if (!_agreed(_next.putIfAbsent(id, () => {}), guest)) return null;
    _next.remove(id);
    return PlayNext(id);
  }
}

class JamMessage {
  const JamMessage(this.number, this.name, this.text, this.reaction);

  final int number;
  final String name;
  final String text;

  /// Made of emojis only: it also floats across the screens.
  final bool reaction;
}

String _clean(String text) =>
    text.replaceAll(RegExp(r'[\x00-\x20\x7f-\x9f\s]+'), ' ').trim();

String _cut(String text, int length) {
  if (text.length <= length) return text;
  // Never in the middle of an emoji.
  final end = (text.codeUnitAt(length - 1) & 0xFC00) == 0xD800
      ? length - 1
      : length;
  return text.substring(0, end).trim();
}

class JamChat {
  JamChat([this.now = _clock]);

  final int Function() now;
  static const _kept = 200, _pause = 400;

  final messages = <JamMessage>[];
  final _lastBy = <String, int>{};
  var _count = 0;

  /// False for an empty message or one sent too soon after the previous one.
  bool say(String name, String text) {
    final clean = _cut(_clean(text), 300);
    if (clean.isEmpty) return false;
    final time = now();
    if (time - (_lastBy[name] ?? time - _pause) < _pause) return false;
    _lastBy[name] = time;
    messages.add(JamMessage(++_count, name, clean, isEmojiOnly(clean)));
    if (messages.length > _kept) messages.removeAt(0);
    return true;
  }

  /// Messages that came after the one numbered [number].
  List<JamMessage> since(int number) => [
    for (final m in messages)
      if (m.number > number) m,
  ];

  static bool isEmojiOnly(String text) =>
      text.length <= 16 &&
      text.runes.any((c) => c >= 0x2190) &&
      text.runes.every(
        // Symbols and pictographs, plus the invisible parts of composed emojis.
        (c) =>
            c == 0x20 ||
            c == 0x200D ||
            c == 0xFE0F ||
            (c >= 0x2190 && c <= 0x2BFF) ||
            (c >= 0x1F000 && c <= 0x1FAFF) ||
            (c >= 0xE0020 && c <= 0xE007F),
      );
}

/// State of one Jam.
class JamSession {
  JamSession(this.hostName) : code = _random(6);

  static const maxName = 20, maxGuests = 30, maxSongsPerGuest = 30;

  // No 0/O or 1/I, so that the code can be read aloud.
  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final _secure = Random.secure();
  static String _random(int length) =>
      [for (var i = 0; i < length; i++) _alphabet[_secure.nextInt(32)]].join();

  final String hostName;

  /// Secret carried by the invitation link; nothing is served without it.
  final String code;

  final _guests = <String, String>{};
  List<String> get guests => _guests.values.toList();
  String? guestName(String token) => _guests[token];

  /// The new guest's token; null if the name is empty or the Jam is full.
  String? join(String name) {
    final clean = _cut(_clean(name), maxName);
    if (clean.isEmpty || _guests.length >= maxGuests) return null;
    // Two guests with the same name must stay distinguishable.
    final taken = {..._guests.values, hostName};
    var unique = clean;
    for (var i = 2; taken.contains(unique); i++) {
      unique = '$clean $i';
    }
    final token = _random(24);
    _guests[token] = unique;
    return token;
  }

  final _ids = <String, int>{};

  /// The number by which guests know a file.
  int idOf(String path) => _ids.putIfAbsent(path, () => _ids.length + 1);

  /// Copy of the player queue, which is the Jam playlist.
  List<JamTrack> _tracks = const [];
  List<JamTrack> get tracks => _tracks;
  set tracks(List<JamTrack> value) {
    _tracks = value;
    queueVersion++;
  }

  /// Tells pages when to fetch the playlist again.
  int queueVersion = 0;
  int currentIndex = -1;
  int? get currentId => currentIndex >= 0 && currentIndex < _tracks.length
      ? _tracks[currentIndex].id
      : null;
  bool playing = false;

  /// Position in the current song, as read at [positionAt].
  int position = 0, positionAt = 0;

  /// The playlists of the host which guests may pick from, by name.
  List<(String, List<JamTrack>)> lists = const [];

  /// Every song of these, once.
  List<JamTrack> catalogue = const [];
  int catalogueVersion = 0;
  String get catalogueName => lists.map((l) => l.$1).join(', ');

  void offer(List<(String, List<JamTrack>)> offered) {
    lists = offered;
    catalogue = {
      for (final (_, tracks) in offered)
        for (final t in tracks) t.id: t,
    }.values.toList();
    catalogueVersion++;
  }

  /// Songs picked but not yet in the queue, so that a double tap adds one.
  final picking = <int>{};

  /// What was played, in order, for the summary at the end.
  final played = <JamTrack>[];
  void record(JamTrack track) {
    if (played.isEmpty || played.last.id != track.id) played.add(track);
  }

  final chat = JamChat();
  final votes = JamVotes();

  /// Songs moved up by a vote: later voted songs queue after them.
  final promoted = <int>{};

  /// Guest who sent each song.
  final owners = <int, String>{};

  /// Guests who do not want their songs downloaded by the others.
  final keptPrivate = <String>{};

  /// Whether guests may come through Tailscale.
  bool remote = false;

  /// Both are off until the host turns them on.
  bool listening = false, downloads = false;

  bool mayDownload(int id, String guest) {
    final owner = owners[id];
    return downloads &&
        (owner == null || owner == guest || !keptPrivate.contains(owner));
  }

  final _uploads = <String, int>{};

  /// Counts a song against the guest's allowance; false once it is used up.
  bool reserveUpload(String guest) {
    final count = _uploads[guest] ?? 0;
    if (count >= maxSongsPerGuest) return false;
    _uploads[guest] = count + 1;
    return true;
  }

  void cancelUpload(String guest) => _uploads[guest] = _uploads[guest]! - 1;
}

/// Where [from] moves so that a voted song plays soon: after the current one
/// and after the songs voted before it. The index counts once it is taken out.
int promotionTarget(List<int> ids, int current, int from, Set<int> promoted) {
  var after = current + 1;
  while (after < ids.length && after != from && promoted.contains(ids[after])) {
    after++;
  }
  return from < after ? after - 1 : after;
}

const _windows = {
  '€': 0x80, '‚': 0x82, 'ƒ': 0x83, '„': 0x84, '…': 0x85, '†': 0x86,
  '‡': 0x87, 'ˆ': 0x88, '‰': 0x89, 'Š': 0x8A, '‹': 0x8B, 'Œ': 0x8C,
  'Ž': 0x8E, '‘': 0x91, '’': 0x92, '“': 0x93, '”': 0x94, '•': 0x95,
  '–': 0x96, '—': 0x97, '˜': 0x98, '™': 0x99, 'š': 0x9A, '›': 0x9B,
  'œ': 0x9C, 'ž': 0x9E, 'Ÿ': 0x9F, //
};

/// Repairs UTF-8 text read as Windows-1252 ("rÃ©" for "ré"). A line which is
/// not entirely misread is left as it is.
String repairText(String text) => text
    .split('\n')
    .map((line) {
      final bytes = <int>[];
      for (final char in line.split('')) {
        final code = char.codeUnitAt(0);
        final byte = code <= 0xFF ? code : _windows[char];
        if (byte == null) return line;
        bytes.add(byte);
      }
      try {
        return utf8.decode(bytes);
      } on FormatException {
        return line;
      }
    })
    .join('\n');
