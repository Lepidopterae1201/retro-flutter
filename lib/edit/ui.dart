// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../data/covers.dart';
import '../data/database.dart';
import '../data/grouping.dart';
import '../online/musicbrainz.dart';
import '../online/web.dart';
import '../tags/ui.dart';
import '../ui/common.dart';
import 'device.dart';
import 'tags.dart';
import 'writer.dart';

/// Changes the tags written in one or several files.
void editTags(BuildContext context, App app, List<Song> songs) {
  final editable = songs.where((s) => canEdit(s.path)).toList();
  if (editable.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Seuls les MP3 et M4A sont modifiables'))),
    );
    return;
  }
  Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => TagEditorPage(app, editable)),
  );
}

class TagEditorPage extends StatefulWidget {
  const TagEditorPage(this.app, this.songs, {super.key});

  final App app;
  final List<Song> songs;

  @override
  State<TagEditorPage> createState() => _TagEditorPageState();
}

class _TagEditorPageState extends State<TagEditorPage> {
  /// Title and track belong to one song.
  late final shown = single
      ? Field.values
      : Field.values.where((f) => f != Field.title && f != Field.track);

  late final text = {for (final f in shown) f: TextEditingController()};

  /// What the files held: only what differs is written.
  final before = <Field, String>{};

  /// Fields whose value differs between the chosen songs.
  final mixed = <Field>{};

  Uint8List? cover;
  bool removeCover = false;
  bool loading = true;
  bool writing = false;
  String? error;

  bool get single => widget.songs.length == 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in text.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final all = <Map<Field, String>>[];
    for (final song in widget.songs) {
      try {
        all.add(readFields(song.path));
      } catch (e) {
        error = tr('{0} : {1}', [p.basename(song.path), e]);
      }
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;
    }
    for (final field in shown) {
      final values = {for (final tags in all) tags[field]!};
      if (values.length > 1) mixed.add(field);
      before[field] = values.length == 1 ? values.first : '';
      text[field]!.text = before[field]!;
    }
    setState(() => loading = false);
  }

  Edit get edit => Edit(
    {
      for (final field in shown)
        if (text[field]!.text.trim() != before[field])
          field: text[field]!.text.trim(),
    },
    cover: cover,
    removeCover: removeCover,
  );

  void _say(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _save() async {
    final change = edit;
    if (change.isEmpty) return Navigator.pop(context);
    if (!single &&
        !await confirm(
          context,
          tr('Écrire dans {0} fichiers ?', [widget.songs.length]),
          tr('Écrire'),
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => writing = true);
    final app = widget.app;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final shared = [
      for (final s in widget.songs)
        if (Platform.isAndroid && s.path.startsWith('/storage/')) s.path,
    ];
    try {
      if (!await allowWrite(shared)) {
        if (mounted) setState(() => writing = false);
        return;
      }
    } catch (e) {
      if (mounted) setState(() => writing = false);
      messenger.showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    var done = 0;
    String? failure;
    for (final song in widget.songs) {
      try {
        await writeFile(
          song.path,
          change,
          keep: shared.contains(song.path)
              ? p.join(app.documents, '.edit_backup')
              : null,
        );
        done++;
        Covers.forget(song.path);
        app.lyrics.renamed(
          song.title,
          song.artist,
          change.fields[Field.title] ?? song.title,
          change.fields[Field.artist] ?? song.artist,
        );
      } catch (e) {
        failure = tr('{0} : {1}', [p.basename(song.path), e]);
      }
    }
    await app.library.rescan();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          failure == null
              ? tr('Fichiers modifiés : {0}', [done])
              : tr('Modifiés : {0} sur {1}. {2}', [
                  done,
                  widget.songs.length,
                  failure,
                ]),
        ),
      ),
    );
    navigator.pop();
  }

  Future<void> _pickCover() async {
    final picked = await FilePicker.pickFiles(type: FileType.image);
    if (picked.isEmpty) return;
    _setCover(await picked.first.readAsBytes());
  }

  void _setCover(Uint8List bytes) {
    final png = bytes.length > 4 && bytes[0] == 0x89 && bytes[1] == 0x50;
    final jpeg = bytes.length > 4 && bytes[0] == 0xff && bytes[1] == 0xd8;
    if (!png && !jpeg) return _say(tr('Image JPEG ou PNG attendue'));
    if (!mounted) return;
    setState(() {
      cover = bytes;
      removeCover = false;
    });
  }

  /// What is typed, or what the library knows when the field is empty.
  String _known(Field field, String fallback) {
    final typed = text[field]?.text.trim() ?? '';
    return typed.isEmpty ? fallback : typed;
  }

  Future<T?> _choose<T>(
    String title,
    Future<List<T>> found,
    Widget Function(BuildContext, T) tile,
  ) => showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => FutureBuilder(
      future: found,
      builder: (context, result) {
        if (result.connectionState != ConnectionState.done) {
          return const SizedBox(
            height: 200,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final list = result.data ?? [];
        if (list.isEmpty) {
          return SizedBox(
            height: 200,
            child: Center(
              child: Text(
                result.hasError ? '${result.error}' : tr('Rien trouvé'),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(title)),
            for (final item in list) tile(context, item),
          ],
        );
      },
    ),
  );

  Future<void> _searchTags() async {
    final song = widget.songs.first;
    final chosen = await _choose(
      'MusicBrainz',
      searchTracks(
        _known(Field.title, song.title),
        _known(Field.artist, song.artist),
        song.durationMs,
      ),
      (context, Map<Field, String> info) => ListTile(
        title: Text('${info[Field.title]} · ${info[Field.artist]}'),
        subtitle: Text(
          [
            info[Field.album],
            info[Field.year],
          ].where((v) => v!.isNotEmpty).join(' · '),
        ),
        onTap: () => Navigator.pop(context, info),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      for (final MapEntry(:key, :value) in chosen.entries) {
        if (value.isNotEmpty) text[key]?.text = value;
      }
    });
  }

  Future<void> _searchCover() async {
    final song = widget.songs.first;
    final chosen = await _choose(
      tr('Pochettes (Cover Art Archive)'),
      searchCovers(
        _known(Field.album, song.album),
        single ? _known(Field.title, song.title) : '',
        _known(Field.artist, song.artist),
      ),
      (context, CoverResult result) => ListTile(
        leading: SizedBox.square(
          dimension: 56,
          child: Image.network(
            '${result.thumbnail}',
            errorBuilder: (_, _, _) => const Icon(Icons.hide_image),
          ),
        ),
        title: Text(result.title),
        subtitle: Text('${result.artist} ${result.year}'.trim()),
        onTap: () => Navigator.pop(context, result),
      ),
    );
    if (chosen == null) return;
    try {
      _setCover(await download(chosen.image));
    } catch (e) {
      if (mounted) _say(tr('Pochette indisponible'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = cover != null
        ? Image.memory(cover!, width: 112, height: 112, fit: BoxFit.cover)
        : removeCover
        ? const SizedBox.square(dimension: 112, child: Icon(Icons.hide_image))
        : Cover(widget.songs.first.path, size: 112);
    return PopScope(
      canPop: !writing,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            single ? tr('Modifier les tags') : count(widget.songs.length),
          ),
          actions: [
            IconButton(
              tooltip: tr('Enregistrer dans le fichier'),
              icon: const Icon(Icons.save),
              onPressed: loading || writing || error != null ? null : _save,
            ),
          ],
        ),
        body: SafeArea(
          child: loading || writing
              ? const Center(child: CircularProgressIndicator())
              : error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(error!, textAlign: TextAlign.center),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(
                      children: [
                        preview,
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextButton(
                                onPressed: _pickCover,
                                child: Text(tr('Choisir une image')),
                              ),
                              TextButton(
                                onPressed: _searchCover,
                                child: Text(tr('Chercher en ligne')),
                              ),
                              TextButton(
                                onPressed: () => setState(() {
                                  cover = null;
                                  removeCover = true;
                                }),
                                child: Text(tr('Retirer la pochette')),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (single)
                      OutlinedButton.icon(
                        onPressed: _searchTags,
                        icon: const Icon(Icons.travel_explore),
                        label: Text(tr('Compléter avec MusicBrainz')),
                      ),
                    for (final field in shown)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: TextField(
                          controller: text[field],
                          decoration: InputDecoration(
                            labelText: field.label,
                            hintText: mixed.contains(field)
                                ? tr('Valeurs différentes : inchangées')
                                : null,
                            floatingLabelBehavior: mixed.contains(field)
                                ? FloatingLabelBehavior.always
                                : null,
                            border: const OutlineInputBorder(),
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
