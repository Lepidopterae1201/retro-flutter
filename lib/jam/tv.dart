// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../cast/keep.dart';
import '../data/covers.dart';
import '../lyrics/store.dart';
import '../ui/common.dart';
import 'session.dart';
import 'ui.dart';

/// The Jam in large and in landscape, made to be mirrored on a television.
class TvPage extends StatefulWidget {
  const TvPage(this.app, {super.key});

  final App app;

  @override
  State<TvPage> createState() => _TvPageState();
}

class _TvPageState extends State<TvPage> {
  final floating = <(Key, String, double)>[];
  late var floated = _newest;
  String? loaded;
  List<Line> lines = [];
  String? plain;

  JamSession? get session => widget.app.jam.session;
  int get _newest => session?.chat.messages.lastOrNull?.number ?? 0;

  @override
  void initState() {
    super.initState();
    Awake.screenOn(true);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    widget.app.jam.addListener(_changed);
  }

  @override
  void dispose() {
    widget.app.jam.removeListener(_changed);
    Awake.screenOn(false);
    SystemChrome.setPreferredOrientations([]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// Called twice a second by the Jam.
  void _changed() {
    if (!mounted || session == null) return;
    for (final m in session!.chat.since(floated).where((m) => m.reaction)) {
      if (floating.length < 40) {
        floating.add((UniqueKey(), m.text, Random().nextDouble()));
      }
    }
    floated = _newest;
    setState(() {});
  }

  void _readLyrics(MediaItem? item) {
    if (item?.id == loaded) return;
    loaded = item?.id;
    final id = item == null ? null : session?.idOf(item.id);
    final text = id == null ? null : widget.app.jam.lyrics(id);
    lines = text == null ? [] : parseLrc(text);
    plain = lines.isEmpty ? text : null;
  }

  Widget _lyrics() {
    if (lines.isEmpty) {
      return Text(
        plain ?? '',
        textAlign: TextAlign.center,
        overflow: TextOverflow.fade,
        style: const TextStyle(color: Colors.white70, fontSize: 18),
      );
    }
    final position = widget.app.handler.player.position;
    final now = lines.lastIndexWhere((l) => l.at <= position);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = now - 2; i <= now + 3; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              i >= 0 && i < lines.length ? lines[i].text : '',
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                color: i == now ? Colors.white : Colors.white38,
                fontSize: i == now ? 26 : 18,
                fontWeight: i == now ? FontWeight.bold : null,
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final jam = widget.app.jam;
    final current = session;
    final handler = widget.app.handler;
    final index = current?.currentIndex ?? -1;
    final queue = handler.queue.value;
    final item = index >= 0 && index < queue.length ? queue[index] : null;
    _readLyrics(item);
    final next = index >= 0 && index + 1 < queue.length
        ? queue[index + 1]
        : null;
    final link = jam.link;
    const grey = TextStyle(color: Colors.white70);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Semantics(
        onTapHint: tr('Fermer l’écran télé'),
        onTap: () => Navigator.pop(context),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.pop(context),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: FutureBuilder(
                                key: ValueKey(item?.id),
                                future: item == null
                                    ? null
                                    : Covers.of(item.id),
                                builder: (context, found) => found.data == null
                                    ? const Icon(
                                        Icons.music_note,
                                        size: 120,
                                        color: Colors.white24,
                                      )
                                    : Image.memory(found.data!),
                              ),
                            ),
                          ),
                          Text(
                            item?.title ?? tr('La playlist est vide'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(item?.artist ?? '', maxLines: 1, style: grey),
                          if (next != null)
                            Text(
                              tr('Ensuite : {0}', [next.title]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: grey,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(child: _lyrics()),
                    const SizedBox(width: 24),
                    SizedBox(
                      width: 160,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          for (final m
                              in current?.chat.messages.reversed
                                      .take(4)
                                      .toList()
                                      .reversed ??
                                  const Iterable<JamMessage>.empty())
                            Text(
                              tr('{0} : {1}', [m.name, m.text]),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: grey,
                            ),
                          const SizedBox(height: 16),
                          if (link != null) ...[
                            QrPicture(link, size: 140),
                            Text(tr('Code {0}', [current?.code]), style: grey),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              for (final (key, emoji, x) in floating)
                Positioned.fill(
                  key: key,
                  child: IgnorePointer(
                    child: Ghost(
                      emoji,
                      x,
                      () => floating.removeWhere((f) => f.$1 == key),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
