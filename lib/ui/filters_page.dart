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
import 'package:path/path.dart' as p;

import '../data/database.dart';
import 'common.dart';

/// Everything that is left out of the library, in one place.
class FiltersPage extends StatefulWidget {
  const FiltersPage(this.app, {super.key});

  final App app;

  @override
  State<FiltersPage> createState() => _FiltersPageState();
}

class _FiltersPageState extends State<FiltersPage> {
  late final songs = widget.app.library.watchSongs();
  double? dragged;

  /// Chooses among the folders that hold music, hidden or not.
  Future<void> add(List<Song> all, void Function(String) to) async {
    final found = {for (final s in all) p.dirname(s.path)}.toList()..sort();
    final folder = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(tr('Choisir un dossier')),
        children: [
          for (final folder in found)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, folder),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(p.basename(folder)),
                subtitle: Text(folder),
              ),
            ),
        ],
      ),
    );
    if (folder != null) to(folder);
  }

  List<Widget> folderList(
    String title,
    String empty,
    Set<String> folders,
    List<Song> all,
    void Function(String) to,
  ) => [
    ListTile(
      title: Text(title),
      subtitle: folders.isEmpty ? Text(empty) : null,
      trailing: IconButton(
        tooltip: tr('Ajouter un dossier'),
        onPressed: () => add(all, to),
        icon: const Icon(Icons.add),
      ),
    ),
    for (final folder in folders)
      ListTile(
        leading: const Icon(Icons.folder),
        title: Text(p.basename(folder)),
        subtitle: Text(folder),
        trailing: IconButton(
          tooltip: tr('Retirer'),
          onPressed: () => widget.app.filters.forget(folder),
          icon: const Icon(Icons.close),
        ),
      ),
    const Divider(),
  ];

  @override
  Widget build(BuildContext context) {
    final filters = widget.app.filters;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Titres exclus'))),
      body: StreamBuilder(
        stream: songs,
        builder: (context, found) => ListenableBuilder(
          listenable: filters,
          builder: (context, _) {
            final all = found.data ?? <Song>[];
            final seconds = dragged?.round() ?? filters.minimumSeconds;
            final left = all.length - filters.apply(all).length;
            return ListView(
              children: [
                ListTile(
                  title: Text(tr('Durée minimale')),
                  subtitle: Text(
                    seconds == 0
                        ? tr('Aucune')
                        : tr('Les titres de moins de {0} sont masqués', [
                            time(Duration(seconds: seconds)),
                          ]),
                  ),
                ),
                Slider(
                  value: seconds.toDouble().clamp(0, 300),
                  max: 300,
                  divisions: 60,
                  semanticFormatterCallback: (v) =>
                      time(Duration(seconds: v.round())),
                  label: time(Duration(seconds: seconds)),
                  onChanged: (v) => setState(() => dragged = v),
                  onChangeEnd: (v) {
                    filters.minimum(v.round());
                    setState(() => dragged = null);
                  },
                ),
                ListTile(
                  title: Text(
                    tr('{0} titre(s) exclu(s) sur {1}', [left, all.length]),
                  ),
                ),
                const Divider(),
                ...folderList(
                  tr('Liste noire'),
                  tr('Aucun dossier exclu'),
                  filters.excluded,
                  all,
                  filters.exclude,
                ),
                ...folderList(
                  tr('Liste blanche'),
                  tr('Vide : tous les dossiers comptent'),
                  filters.allowed,
                  all,
                  filters.allow,
                ),
                ListTile(
                  title: Text(tr('Titres en liste noire')),
                  subtitle: filters.hidden.isEmpty ? Text(tr('Aucun')) : null,
                ),
                for (final path in filters.hidden)
                  ListTile(
                    title: Text(p.basenameWithoutExtension(path)),
                    trailing: IconButton(
                      tooltip: tr('Retirer de la liste noire'),
                      onPressed: () => filters.show(path),
                      icon: const Icon(Icons.visibility),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
