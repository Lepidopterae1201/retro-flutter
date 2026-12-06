// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'package:flutter/material.dart';

import '../data/database.dart';
import '../data/smart.dart';
import '../data/sorting.dart';
import '../tags/annotations.dart';
import 'common.dart';
import 'playlists.dart' show smartKeys, ruleKey;
import 'player.dart';

/// The songs a rule gives now.
class SmartPage extends StatefulWidget {
  const SmartPage(this.app, this.rule, this.every, {super.key});

  final App app;
  final SmartRule rule;

  /// Every song of the library.
  final List<Song> every;

  @override
  State<SmartPage> createState() => _SmartPageState();
}

class _SmartPageState extends State<SmartPage> {
  late final Future<List<Song>> songs = _compute();

  Future<List<Song>> _compute() async {
    final app = widget.app;
    final facts = await app.annotations.facts();
    final shown = [
      for (final s in app.filters.apply(widget.every))
        if (!app.spoken.isSpoken(s.path)) s,
    ];
    return widget.rule.apply(shown, facts);
  }

  /// A copy that no longer follows the rule.
  Future<void> _keep(List<Song> found) async {
    final id = await widget.app.playlists.create(widget.rule.name);
    await widget.app.playlists.add(id, found.map((s) => s.path));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Playlist créée : {0}', [widget.rule.name]))),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: songs,
    builder: (context, found) {
      final list = found.data;
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.rule.name),
          actions: [
            SortButton(widget.app, 'smart_${widget.rule.id}', smartKeys),
            if (list != null && list.isNotEmpty)
              IconButton(
                tooltip: tr('Enregistrer comme playlist'),
                icon: const Icon(Icons.save_alt),
                onPressed: () => _keep(list),
              ),
          ],
        ),
        body: list == null
            ? const Center(child: CircularProgressIndicator())
            : list.isEmpty
            ? Center(child: Text(tr('Aucun titre ne correspond.')))
            : ListenableBuilder(
                listenable: widget.app.sorting,
                builder: (context, _) {
                  final (key, up) = widget.app.sorting.of(
                    'smart_${widget.rule.id}',
                    smartKeys,
                  );
                  return SongList(
                    widget.app,
                    key == ruleKey ? list : sortSongs(list, key, up),
                    canHide: false,
                  );
                },
              ),
        bottomNavigationBar: SafeArea(child: MiniPlayer(widget.app)),
      );
    },
  );
}

/// Makes or changes a rule.
class SmartEditor extends StatefulWidget {
  const SmartEditor(this.app, {super.key, this.rule});

  final App app;
  final SmartRule? rule;

  @override
  State<SmartEditor> createState() => _SmartEditorState();
}

class _SmartEditorState extends State<SmartEditor> {
  late final SmartRule? start = widget.rule;
  late final name = TextEditingController(text: start?.name ?? '');
  late final tags = TextEditingController(text: start?.tags.join(', ') ?? '');
  late final artist = TextEditingController(text: start?.artist ?? '');
  late final genre = TextEditingController(text: start?.genre ?? '');
  late final from = _number(start?.yearFrom);
  late final to = _number(start?.yearTo);
  late final least = _number(start?.minPlays);
  late final most = _number(start?.maxPlays);
  late final days = _number(start?.addedDays);
  late final limit = _number(start?.limit);
  late SmartOrder order = start?.order ?? SmartOrder.title;

  TextEditingController _number(int? value) =>
      TextEditingController(text: value?.toString() ?? '');

  int? _int(TextEditingController c) => int.tryParse(c.text.trim());

  @override
  void dispose() {
    for (final c in [
      name,
      tags,
      artist,
      genre,
      from,
      to,
      least,
      most,
      days,
      limit,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool number = false,
    String? hint,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextField(
      controller: controller,
      keyboardType: number ? TextInputType.number : null,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  String _orderLabel(SmartOrder o) => switch (o) {
    SmartOrder.title => tr('Titre'),
    SmartOrder.added => tr('Date d’ajout'),
    SmartOrder.plays => tr('Nombre d’écoutes'),
    SmartOrder.lastPlayed => tr('Dernière écoute'),
    SmartOrder.random => tr('Au hasard'),
  };

  void _done() {
    final typed = name.text.trim();
    if (typed.isEmpty) return;
    widget.app.smart.save(
      SmartRule(
        id: start?.id ?? widget.app.smart.newId(),
        name: typed,
        tags: [
          for (final t in tags.text.split(','))
            if (t.trim().isNotEmpty) t.trim(),
        ],
        artist: artist.text.trim(),
        genre: genre.text.trim(),
        yearFrom: _int(from),
        yearTo: _int(to),
        minPlays: _int(least),
        maxPlays: _int(most),
        addedDays: _int(days),
        order: order,
        limit: _int(limit),
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        start == null ? tr('Playlist intelligente') : tr('Modifier la règle'),
      ),
      actions: [TextButton(onPressed: _done, child: Text(tr('Enregistrer')))],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _field(name, tr('Nom')),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(tr('Les titres doivent remplir toutes ces conditions.')),
        ),
        _field(tags, tr('Tags'), hint: tr('Séparés par des virgules')),
        _field(artist, tr('Artiste contient')),
        _field(genre, tr('Genre contient')),
        Row(
          children: [
            Expanded(child: _field(from, tr('Année de'), number: true)),
            const SizedBox(width: 12),
            Expanded(child: _field(to, tr('à'), number: true)),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: _field(least, tr('Écoutes au moins'), number: true),
            ),
            const SizedBox(width: 12),
            Expanded(child: _field(most, tr('au plus'), number: true)),
          ],
        ),
        _field(days, tr('Ajoutés ces derniers jours'), number: true),
        _field(limit, tr('Nombre maximum de titres'), number: true),
        const SizedBox(height: 8),
        DropdownButtonFormField<SmartOrder>(
          initialValue: order,
          decoration: InputDecoration(
            labelText: tr('Ordre'),
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final o in SmartOrder.values)
              DropdownMenuItem(value: o, child: Text(_orderLabel(o))),
          ],
          onChanged: (o) => setState(() => order = o ?? order),
        ),
      ],
    ),
  );
}
