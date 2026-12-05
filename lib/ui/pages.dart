import 'package:file_picker/file_picker.dart';
import 'dart:io';

import 'package:flutter/material.dart' hide Action;
import 'package:path/path.dart' as p;

import '../data/database.dart';
import '../data/grouping.dart';
import 'common.dart';
import 'filters_page.dart';
import 'navigation.dart';
import 'playlists.dart';
import 'selection.dart';
import 'theme.dart';

/// Copies chosen files into the application and reads them.
Future<void> importFiles(BuildContext context, App app) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final picked = await FilePicker.pickFiles(type: FileType.audio);
    for (final file in picked) {
      final path = file.path;
      if (path != null) {
        await File(path).copy(app.library.place(file.name).path);
      }
    }
    if (picked.isNotEmpty) await app.library.rescan();
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
  }
}

class SongsPage extends StatelessWidget {
  const SongsPage(this.app, this.songs, {super.key});

  final App app;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: app.library.rescan,
    child: songs.isEmpty
        ? ListView(
            children: [
              const SizedBox(height: 120),
              const Center(child: Text('Aucun titre pour l’instant.')),
              Center(
                child: TextButton.icon(
                  onPressed: () => importFiles(context, app),
                  icon: const Icon(Icons.add),
                  label: const Text('Importer des fichiers'),
                ),
              ),
            ],
          )
        : SongList(app, songs),
  );
}

/// Albums as a grid of covers, artists and folders as a list.
class GroupsPage extends StatelessWidget {
  const GroupsPage(
    this.app,
    this.groups, {
    super.key,
    required this.icon,
    this.grid = false,
  });

  final App app;
  final List<Group> groups;
  final IconData icon;
  final bool grid;

  void _open(BuildContext context, Group group) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => GroupPage(app, group)),
  );

  List<Action<String>> _actions(BuildContext context) {
    // A group is known by its first song: no song is in two groups.
    List<Group> of(List<String> chosen) {
      final byKey = {for (final g in groups) g.songs.first.path: g};
      return [for (final key in chosen) ?byKey[key]];
    }

    void folders(List<String> chosen, void Function(String) to) {
      for (final path in chosen) {
        to(p.dirname(path));
      }
    }

    return [
      ...songActions<String>(
        context,
        app,
        (chosen) => [for (final g in of(chosen)) ...g.songs],
      ),
      if (icon == Icons.folder) ...[
        Action(
          'Exclure (liste noire)',
          (chosen) => folders(chosen, app.filters.exclude),
        ),
        Action(
          'Ajouter à la liste blanche',
          (chosen) => folders(chosen, app.filters.allow),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) {
      return const Center(child: Text('Rien à afficher.'));
    }
    final keys = [for (final g in groups) g.songs.first.path];
    return Selectable<String>(
      items: keys,
      actions: _actions(context),
      builder: (context, chosen, toggle) {
        VoidCallback tap(int i) => chosen.isEmpty
            ? () => _open(context, groups[i])
            : () => toggle(keys[i]);
        if (!grid) {
          return ListView.builder(
            itemCount: groups.length,
            itemBuilder: (context, i) => ListTile(
              selected: chosen.contains(keys[i]),
              leading: CircleAvatar(
                child: Icon(chosen.contains(keys[i]) ? Icons.check : icon),
              ),
              title: Text(groups[i].title),
              subtitle: Text(groups[i].subtitle),
              trailing: icon == Icons.folder && chosen.isEmpty
                  ? FolderMenu(app, groups[i])
                  : null,
              onTap: tap(i),
              onLongPress: () => toggle(keys[i]),
            ),
          );
        }
        return LayoutBuilder(
          builder: (context, box) {
            final columns = (box.maxWidth / 180).floor().clamp(2, 8);
            final width = (box.maxWidth - 12 * (columns + 1)) / columns;
            return GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                mainAxisExtent:
                    width + MediaQuery.textScalerOf(context).scale(44),
              ),
              itemCount: groups.length,
              itemBuilder: (context, i) => InkWell(
                onTap: tap(i),
                onLongPress: () => toggle(keys[i]),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        Cover(groups[i].songs.first.path, size: width),
                        if (chosen.contains(keys[i]))
                          Positioned.fill(
                            child: ColoredBox(
                              color: Colors.black54,
                              child: Icon(
                                Icons.check_circle,
                                size: width / 3,
                                color: Colors.white,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      groups[i].title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      groups[i].subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Puts a folder in one of the two lists.
class FolderMenu extends StatelessWidget {
  const FolderMenu(this.app, this.group, {super.key});

  final App app;
  final Group group;

  @override
  Widget build(BuildContext context) {
    final folder = p.dirname(group.songs.first.path);
    return PopupMenuButton<void Function(String)>(
      onSelected: (action) => action(folder),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: app.filters.exclude,
          child: const Text('Exclure (liste noire)'),
        ),
        PopupMenuItem(
          value: app.filters.allow,
          child: const Text('Ajouter à la liste blanche'),
        ),
      ],
    );
  }
}

class GroupPage extends StatelessWidget {
  const GroupPage(this.app, this.group, {super.key});

  final App app;
  final Group group;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(group.title),
      actions: [
        Builder(
          builder: (context) => IconButton(
            tooltip: 'Tout ajouter à une playlist',
            icon: const Icon(Icons.playlist_add),
            onPressed: () => addToPlaylist(context, app, group.songs),
          ),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: app.filters,
      builder: (context, _) => SongList(app, app.filters.apply(group.songs)),
    ),
  );
}

class SearchPage extends StatefulWidget {
  const SearchPage(this.app, this.songs, {super.key});

  final App app;
  final List<Song> songs;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final field = TextEditingController();

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void _remember() => widget.app.history.add(field.text);

  /// Recent searches, offered while the field is empty.
  Widget _history() {
    final history = widget.app.history;
    final past = history.all;
    return ListView(
      children: [
        for (final query in past)
          ListTile(
            leading: const Icon(Icons.history),
            title: Text(query),
            trailing: IconButton(
              tooltip: 'Oublier',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => history.remove(query)),
            ),
            onTap: () => setState(() => field.text = query),
          ),
        if (past.isNotEmpty)
          TextButton(
            onPressed: () => setState(history.clear),
            child: const Text('Effacer l’historique'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final found = search(widget.songs, field.text);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SearchBar(
            controller: field,
            hintText: 'Titre, artiste, album',
            leading: const Icon(Icons.search),
            trailing: [
              if (field.text.isNotEmpty)
                IconButton(
                  tooltip: 'Effacer',
                  onPressed: () => setState(field.clear),
                  icon: const Icon(Icons.close),
                ),
            ],
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _remember(),
          ),
        ),
        Expanded(
          child: field.text.isEmpty
              ? _history()
              : found.isEmpty
              ? const Center(child: Text('Aucun résultat'))
              : SongList(widget.app, found, onPlay: _remember),
        ),
      ],
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.app, {super.key, required this.trials});

  final App app;
  final WidgetBuilder trials;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([app.navigation, app.theme, app.theme.mode]),
      builder: (context, _) => ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('Importer des fichiers'),
            onTap: () => importFiles(context, app),
          ),
          ListTile(
            leading: const Icon(Icons.refresh),
            title: const Text('Actualiser la bibliothèque'),
            onTap: app.library.rescan,
          ),
          ListTile(
            leading: const Icon(Icons.visibility_off),
            title: const Text('Titres exclus'),
            subtitle: const Text('Listes noire et blanche, durée minimale'),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => FiltersPage(app)),
            ),
          ),
          const ListTile(title: Text('Thème')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('Système')),
                ButtonSegment(value: ThemeMode.light, label: Text('Clair')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Sombre')),
              ],
              selected: {app.theme.mode.value},
              onSelectionChanged: (s) => app.theme.chooseMode(s.single),
            ),
          ),
          const ListTile(title: Text('Couleur d’accent')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final color in Accent.choices)
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: color,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => app.theme.choose(color),
                    icon: Icon(
                      app.theme.value == color ? Icons.check : Icons.circle,
                      color: app.theme.value == color ? null : color,
                    ),
                  ),
              ],
            ),
          ),
          const ListTile(
            title: Text('Barre du bas'),
            subtitle: Text('Maintenir la poignée pour changer l’ordre.'),
          ),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorder: (from, to) =>
                app.navigation.move(from, to > from ? to - 1 : to),
            children: [
              for (final (i, d) in app.navigation.order.indexed)
                SwitchListTile(
                  key: ValueKey(d),
                  secondary: ReorderableDragStartListener(
                    index: i,
                    child: const Icon(Icons.drag_handle),
                  ),
                  title: Text(d.label),
                  value: app.navigation.visible.contains(d),
                  onChanged: d == Destination.settings
                      ? null
                      : (_) => app.navigation.toggle(d),
                ),
            ],
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.science),
            title: const Text('Essais de faisabilité'),
            subtitle: const Text('Serveur local et écriture d’un titre'),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: trials),
            ),
          ),
        ],
      ),
    );
  }
}
