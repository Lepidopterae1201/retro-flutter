// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import '../online/lrclib.dart';
import '../ui/common.dart';
import '../ui/playlists.dart';
import 'store.dart';

/// The lyrics of a song, following the music when they are timed.
class LyricsPage extends StatefulWidget {
  const LyricsPage(this.app, this.song, {super.key});

  final App app;
  final MediaItem song;

  @override
  State<LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends State<LyricsPage> {
  String? text;
  List<Line> lines = [];
  final keys = <GlobalKey>[];
  int current = -1;

  /// Milliseconds added to the times of the lines, chosen for this song.
  int offset = 0;

  String get title => widget.song.title;

  String get artist => widget.song.artist ?? '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    text = widget.app.lyrics.of(widget.song.id, title, artist);
    lines = text == null ? [] : parseLrc(text!);
    keys
      ..clear()
      ..addAll([for (final _ in lines) GlobalKey()]);
    current = -1;
    offset = widget.app.lyrics.offset(title, artist);
  }

  Duration _when(Line line) {
    final at = line.at + Duration(milliseconds: offset);
    return at < Duration.zero ? Duration.zero : at;
  }

  String _shown(int millis) {
    final text = (millis / 1000).toStringAsFixed(1);
    final signed = millis > 0 ? '+$text' : text;
    return english ? signed : signed.replaceAll('.', ',');
  }

  void _shift(int millis, [void Function(void Function())? sheet]) {
    offset = millis == 0 ? 0 : (offset + millis).clamp(-30000, 30000);
    widget.app.lyrics.setOffset(title, artist, offset);
    setState(() {});
    sheet?.call(() {});
  }

  void _adjust() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr('Décalage : {0} s', [_shown(offset)]),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              tr('+ retarde les paroles, − les avance.'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final step in [-1000, -100, 100, 1000])
                  OutlinedButton(
                    onPressed: () => _shift(step, sheet),
                    child: Text(_shown(step)),
                  ),
              ],
            ),
            TextButton(
              onPressed: offset == 0 ? null : () => _shift(0, sheet),
              child: Text(tr('Réinitialiser')),
            ),
          ],
        ),
      ),
    ),
  );

  void _save(String value) {
    widget.app.lyrics.save(title, artist, value);
    setState(_load);
  }

  Future<void> _search() async {
    final found = searchLyrics(
      title,
      artist,
      widget.song.duration?.inMilliseconds ?? 0,
    );
    final chosen = await showModalBottomSheet<LyricsResult>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => FutureBuilder(
        future: found,
        builder: (context, result) {
          final list = result.data ?? [];
          if (list.isEmpty) {
            return SizedBox(
              height: 200,
              child: Center(
                child: result.connectionState != ConnectionState.done
                    ? const CircularProgressIndicator()
                    : Text(
                        result.hasError ? '${result.error}' : tr('Rien trouvé'),
                      ),
              ),
            );
          }
          return ListView(
            shrinkWrap: true,
            children: [
              for (final r in list)
                ListTile(
                  title: Text('${r.title} · ${r.artist}'),
                  subtitle: Text(
                    [
                      r.synced == null
                          ? tr('Texte simple')
                          : tr('Synchronisées'),
                      time(Duration(seconds: r.seconds)),
                      if (r.album.isNotEmpty) r.album,
                    ].join(' · '),
                  ),
                  onTap: () => Navigator.pop(context, r),
                ),
            ],
          );
        },
      ),
    );
    if (chosen != null && mounted) _save(chosen.synced ?? chosen.plain!);
  }

  Future<void> _write() async {
    final value = await askName(
      context,
      tr('Paroles'),
      text ?? '',
      tr('Texte ou LRC'),
      true,
    );
    if (value != null && mounted) _save(value);
  }

  /// Brings the line being sung to the middle.
  void _follow(int index) {
    if (index == current) return;
    current = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final line = index < 0 || index >= keys.length
          ? null
          : keys[index].currentContext;
      if (line != null && line.mounted) {
        Scrollable.ensureVisible(
          line,
          alignment: 0.4,
          duration: const Duration(milliseconds: 300),
        );
      }
    });
  }

  Widget _timed() {
    final handler = widget.app.handler;
    final theme = Theme.of(context);
    return StreamBuilder<Duration>(
      stream: handler.player.positionStream,
      builder: (context, position) {
        final playing = handler.mediaItem.value?.id == widget.song.id;
        final at = position.data ?? Duration.zero;
        final index = playing
            ? lines.lastIndexWhere((l) => _when(l) <= at)
            : -1;
        _follow(index);
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 120, horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < lines.length; i++)
                InkWell(
                  key: keys[i],
                  // A tap goes to the line.
                  onTap: playing ? () => handler.seek(_when(lines[i])) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      lines[i].text.isEmpty ? '♪' : lines[i].text,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: i == index
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        if (lines.isNotEmpty)
          IconButton(
            tooltip: tr('Décaler les paroles'),
            icon: const Icon(Icons.timer),
            onPressed: _adjust,
          ),
        IconButton(
          tooltip: tr('Chercher en ligne'),
          icon: const Icon(Icons.travel_explore),
          onPressed: _search,
        ),
        IconButton(
          tooltip: tr('Écrire ou coller'),
          icon: const Icon(Icons.edit),
          onPressed: _write,
        ),
        if (widget.app.lyrics.kept(title, artist))
          IconButton(
            tooltip: tr('Retirer les paroles ajoutées'),
            icon: const Icon(Icons.delete),
            onPressed: () {
              widget.app.lyrics.remove(title, artist);
              setState(_load);
            },
          ),
      ],
    ),
    body: text == null
        ? Center(
            child: FilledButton.icon(
              onPressed: _search,
              icon: const Icon(Icons.travel_explore),
              label: Text(tr('Chercher des paroles')),
            ),
          )
        : lines.isNotEmpty
        ? _timed()
        : SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: SizedBox(
              width: double.infinity,
              child: Text(text!, textAlign: TextAlign.center),
            ),
          ),
  );
}
