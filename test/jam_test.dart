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

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart' hide Skip;
import 'package:retro_phalene/jam/network.dart';
import 'package:retro_phalene/jam/server.dart';
import 'package:retro_phalene/jam/session.dart';
import 'package:retro_phalene/jam/ui.dart';

class Fake implements JamPort {
  final actions = <JamAction>[];
  final received = <String>[];
  File? song;

  @override
  void perform(JamAction action) => actions.add(action);
  @override
  JamAudio? audio(int id) => song == null ? null : JamAudio('é.mp3', song!);
  @override
  Future<Uint8List?> cover(int id) async => null;
  @override
  String? lyrics(int id) => null;
  @override
  void pick(int id, String guest) {}
  @override
  Future<bool> accept(File file, String name, String guest) async {
    final content = file.readAsStringSync();
    received.add('$guest:$name:$content');
    return content != 'bad';
  }
}

InternetAddress ip(String text) => InternetAddress(text);

void main() {
  group('rules', () {
    test('guest names are cleaned and unique, in a limited number', () {
      final session = JamSession('Sam');
      expect(session.guestName(session.join('  Sam \n ')!), 'Sam 2');
      expect(session.guestName(session.join('Sam')!), 'Sam 3');
      expect(session.join('   '), isNull);
      for (var i = 2; i < JamSession.maxGuests; i++) {
        session.join('guest');
      }
      expect(session.join('one too many'), isNull);
    });

    test('the majority of present guests decides', () {
      var time = 0;
      final votes = JamVotes(() => time)..onCurrentSong(1);
      for (final guest in ['a', 'b', 'c']) {
        votes.saw(guest);
      }
      expect(votes.requestSkip('a', 1), isNull);
      expect(votes.requestSkip('a', 1), isNull);
      expect(votes.requestSkip('b', 1), isA<Skip>());
      expect(votes.requestSong('a', 5), isNull);
      expect(votes.requestSong('c', 5), isA<PlayNext>());
      time += 60000;
      expect(votes.requestSkip('a', 1), isA<Skip>());
      votes.control = JamControl.none;
      expect(votes.requestSong('a', 5), isNull);
      votes.control = JamControl.free;
      expect(votes.requestSong('a', 5), isA<PlayNow>());
      time += 5000;
      expect(votes.requestSkip('a', 1), isA<Skip>());
      expect(votes.requestSkip('b', 1), isNull);
    });

    test('voted songs keep their turn', () {
      final ids = [1, 2, 3, 4, 5];
      final promoted = <int>{};
      void promote(int id) {
        final from = ids.indexOf(id);
        final to = promotionTarget(ids, ids.indexOf(2), from, promoted);
        ids.insert(to, ids.removeAt(from));
        promoted.add(id);
      }

      promote(4);
      promote(5);
      promote(1);
      expect(ids, [2, 4, 5, 1, 3]);
    });

    test('chat, ranges and misread accents', () {
      var time = 1000;
      final chat = JamChat(() => time);
      expect(chat.say('a', '  salut\n toi '), isTrue);
      expect(chat.say('a', 'trop vite'), isFalse);
      time += 1000;
      expect(chat.say('a', '🔥'), isTrue);
      expect(chat.messages.map((m) => m.text), ['salut toi', '🔥']);
      expect(chat.since(1).single.reaction, isTrue);
      expect(JamChat.isEmojiOnly('👨‍👩‍👧'), isTrue);
      expect(JamChat.isEmojiOnly('ok 👍'), isFalse);

      expect(byteRange('bytes=0-', 10), (0, 9));
      expect(byteRange('bytes=-3', 10), (7, 9));
      expect(byteRange('bytes=10-', 10), isNull);

      const line = 'Dans l’ombre du soir… résonne';
      final misread = repairText('rÃ©sonne');
      expect(misread, 'résonne');
      for (final fine in [line, 'Âme câline', 'NÃO', '日本語']) {
        expect(repairText(fine), fine);
      }
    });

    test('addresses given to guests', () {
      expect(
        pickLocal([
          ('rmnet0', ip('10.1.2.3')),
          ('eth0', ip('172.16.0.4')),
          ('wlan0', ip('192.168.0.91')),
        ]),
        ip('192.168.0.91'),
      );
      expect(pickLocal([('rmnet0', ip('10.1.2.3'))]), isNull);
      expect(isAllowed(ip('100.101.102.103'), false), isFalse);
      expect(isAllowed(ip('100.101.102.103'), true), isTrue);
      expect(isAllowed(ip('8.8.8.8'), true), isFalse);
      expect(pickTailscale([('rmnet0', ip('100.70.0.1'))]), isNull);
    });

    test('searching and sorting keep the places', () {
      const tracks = [
        JamTrack(1, 'Zèbre', 'Bob', 0, 'Ana'),
        JamTrack(2, 'Été indien', 'Joe', 0, 'Hôte'),
        JamTrack(3, 'abri', 'Éva', 0, 'Ana'),
      ];
      List<int> places(List<(int, JamTrack)> l) => [for (final e in l) e.$1];
      expect(places(jamLines(tracks, query: 'ete joe')), [1]);
      expect(places(jamLines(tracks, addedBy: 'Ana')), [0, 2]);
      expect(places(jamLines(tracks, sort: JamSort.title)), [2, 1, 0]);
    });
  });

  group('server', () {
    late JamSession session;
    late Fake fake;
    late Directory folder;
    late JamServer server;

    setUp(() async {
      session = JamSession('Hôte')
        ..tracks = [const JamTrack(1, 'Été <b>', 'Artiste', 65000, 'Hôte')]
        ..currentIndex = 0;
      fake = Fake();
      folder = Directory.systemTemp.createTempSync('jam');
      server = JamServer(
        session,
        '<p>page é</p>',
        fake,
        Directory('${folder.path}/inbox'),
      );
      await server.start(0);
    });

    tearDown(() async {
      await server.stop();
      folder.deleteSync(recursive: true);
    });

    Future<(int, List<int>, HttpHeaders)> call(
      String path, {
      String? form,
      String? range,
    }) async {
      final client = HttpClient();
      final url = Uri.parse('http://127.0.0.1:${server.listeningPort}$path');
      final request = await (form == null
          ? client.getUrl(url)
          : client.postUrl(url));
      if (range != null) request.headers.set('range', range);
      if (form != null) {
        final body = utf8.encode(form);
        request.contentLength = body.length;
        request.add(body);
      }
      final response = await request.close();
      final bytes = await response.expand((c) => c).toList();
      client.close();
      return (response.statusCode, bytes, response.headers);
    }

    Future<Map<String, dynamic>> read(String path, {String? form}) async =>
        jsonDecode(utf8.decode((await call(path, form: form)).$2));

    Future<String> join(String name) async =>
        (await read(
              '/api/join',
              form: 'code=${session.code.toLowerCase()}&name=$name',
            ))['token']
            as String;

    test('a guest joins, sees the playlist, chats and skips', () async {
      expect(utf8.decode((await call('/')).$2), '<p>page é</p>');
      final token = await join(Uri.encodeQueryComponent('Zoé & co'));
      final query = 'code=${session.code}&token=$token';
      await call('/api/say', form: '$query&text=coucou');
      final state = await read('/api/state?$query&since=0');
      expect(state['you'], 'Zoé & co');
      expect(state['control'], 'VOTE');
      expect(state['messages'][0]['text'], 'coucou');
      final list = await read('/api/queue?$query');
      expect(list['version'], state['version']);
      expect(list['tracks'][0]['title'], 'Été <b>');
      await call('/api/skip', form: '$query&id=1');
      expect(fake.actions.single, isA<Skip>());
    });

    test('nothing is given without the code and a token', () async {
      expect((await call('/api/state?code=nope&token=x')).$1, 403);
      expect((await call('/api/state?code=${session.code}&token=x')).$1, 401);
      expect((await call('/api/other?code=${session.code}')).$1, 404);
      expect(
        (await call(
          '/api/join',
          form: 'code=${session.code}&name=${'a' * 10000}',
        )).$1,
        400,
      );
      expect(session.guests, isEmpty);
    });

    test('each open playlist keeps its own songs', () async {
      session.offer([
        ('A', const [JamTrack(2, 'a', '', 0, ''), JamTrack(3, 'b', '', 0, '')]),
        ('B', const [JamTrack(3, 'b', '', 0, '')]),
      ]);
      final token = await join('Zoe');
      final answer = await read(
        '/api/catalogue?code=${session.code}&token=$token',
      );
      expect(answer['tracks'].length, 2);
      expect(
        [for (final l in answer['lists']) l['ids']],
        [
          ['2', '3'],
          ['3'],
        ],
      );
    });

    test('a guest sends a song', () async {
      final token = await join('Zoe');
      Future<Object?> send(String name, String content) async => (await read(
        '/api/upload?code=${session.code}&token=$token&name=$name',
        form: content,
      ))['result'];
      expect(await send('a.mp3', 'music'), 'ADDED');
      expect(await send('a.exe', 'music'), 'NOT_AUDIO');
      expect(await send('b.mp3', 'bad'), 'NOT_AUDIO');
      expect(fake.received, ['Zoe:a.mp3:music', 'Zoe:b.mp3:bad']);
      expect(server.inbox.listSync().length, 1);
    });

    test('listening and downloading need the host', () async {
      fake.song = File('${folder.path}/s.mp3')..writeAsStringSync('0123456789');
      final token = await join('Zoe');
      final query = 'code=${session.code}&token=$token&id=1';
      for (final path in ['audio', 'download', 'zip']) {
        expect((await call('/api/$path?$query')).$1, 403);
      }
      session.listening = true;
      final part = await call('/api/audio?$query', range: 'bytes=2-5');
      expect(part.$1, 206);
      expect(part.$3.value('content-range'), 'bytes 2-5/10');
      expect(utf8.decode(part.$2), '2345');
      session.downloads = true;
      final file = await call('/api/download?$query');
      expect(utf8.decode(file.$2), '0123456789');
      expect(file.$3.value('content-disposition'), endsWith('%C3%A9.mp3'));
      final zip = ZipDecoder().decodeBytes(
        (await call('/api/zip?$query')).$2,
        verify: true,
      );
      expect(zip.files.single.name, '01 - é.mp3');
      expect(utf8.decode(zip.files.single.content), '0123456789');
      // A guest who refuses keeps their song to themselves.
      session.owners[1] = 'Ana';
      session.keptPrivate.add('Ana');
      expect((await call('/api/download?$query')).$1, 403);
    });
  });
}
