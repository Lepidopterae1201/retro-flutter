import 'package:flutter/material.dart';

import '../data/database.dart';
import '../data/grouping.dart';
import '../ui/common.dart';
import '../ui/playlists.dart';
import 'logic.dart';

void _say(ScaffoldMessengerState messenger, String text) =>
    messenger.showSnackBar(SnackBar(content: Text(text)));

String date(int millis) {
  final t = DateTime.fromMillisecondsSinceEpoch(millis);
  String two(int n) => '$n'.padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year} '
      '${two(t.hour)}:${two(t.minute)}';
}

Future<bool> confirm(BuildContext context, String title, String detail) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    ) ==
    true;

/// A new or existing tag name.
Future<String?> askTag(BuildContext context, App app) async {
  final tags = await app.annotations.watchTags().first;
  if (!context.mounted) return null;
  // An empty answer asks to type a new one.
  final chosen = tags.isEmpty
      ? ''
      : await showDialog<String>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Ajouter un tag'),
            children: [
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, ''),
                child: const Text('Nouveau tag…'),
              ),
              for (final tag in tags)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, tag.name),
                  child: Text(tag.name),
                ),
            ],
          ),
        );
  if (chosen != '' || !context.mounted) return chosen;
  return askName(context, 'Nouveau tag');
}

Future<String?> askComment(BuildContext context, [String initial = '']) =>
    askName(context, 'Commentaire', initial, 'Texte', true);

/// Asks which signs separate the artists of [names] and shows the result
/// before applying it.
Future<void> editSeparators(
  BuildContext context,
  App app,
  List<String> names,
) async {
  if (names.isEmpty) return;
  var typed = app.artists.overrides[names.first] ?? app.artists.separators;
  final choice = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final result = {for (final n in names) ...split(n, typed)};
        return AlertDialog(
          title: const Text('Séparateurs d’artistes'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: typed,
                  decoration: const InputDecoration(
                    labelText: 'Séparés par des espaces, ex. & ,',
                    helperText: 'Vide : ne jamais séparer',
                  ),
                  onChanged: (v) => update(() => typed = v),
                ),
                const SizedBox(height: 16),
                Text(result.join('\n')),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Par défaut'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Appliquer'),
            ),
          ],
        );
      },
    ),
  );
  if (choice != null) app.artists.override(names, choice ? typed.trim() : null);
}

Future<void> tagSongs(BuildContext context, App app, List<Song> songs) async {
  final messenger = ScaffoldMessenger.of(context);
  final name = await askTag(context, app);
  if (name == null) return;
  await app.annotations.addTag(name, songs.map((s) => s.path));
  _say(messenger, 'Tag ajouté');
}

Future<void> untagSongs(BuildContext context, App app, List<Song> songs) async {
  final messenger = ScaffoldMessenger.of(context);
  final keys = {for (final s in songs) app.annotations.key(s.path)};
  final used = {
    for (final l in await app.annotations.watchLinks().first)
      if (keys.contains(l.path)) l.tag,
  };
  final tags = (await app.annotations.watchTags().first)
      .where((t) => used.contains(t.id))
      .toList();
  if (tags.isEmpty) return _say(messenger, 'Aucun tag à retirer');
  if (!context.mounted) return;
  final tag = await showDialog<Tag>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Retirer un tag'),
      children: [
        for (final tag in tags)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, tag),
            child: Text(tag.name),
          ),
      ],
    ),
  );
  if (tag != null) {
    await app.annotations.removeTag(tag.id, songs.map((s) => s.path));
  }
}

Future<void> commentSongs(
  BuildContext context,
  App app,
  List<Song> songs,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final body = await askComment(context);
  if (body == null) return;
  await app.annotations.addComment(songs.map((s) => s.path), body);
  _say(messenger, 'Commentaire ajouté');
}

/// Tags, comments, markers and artists of one song.
class SongNotesPage extends StatefulWidget {
  const SongNotesPage(
    this.app, {
    super.key,
    required this.path,
    required this.title,
    required this.artist,
  });

  final App app;
  final String path, title, artist;

  @override
  State<SongNotesPage> createState() => _SongNotesPageState();
}

class _SongNotesPageState extends State<SongNotesPage> {
  late final notes = widget.app.annotations;
  late final tags = notes.watchTags();
  late final links = notes.watchLinks();
  late final comments = notes.watchComments(widget.path);
  late final markers = notes.watchMarkers(widget.path);

  bool get _current => widget.app.handler.mediaItem.value?.id == widget.path;

  Widget _title(String text, VoidCallback? add) => ListTile(
    title: Text(text, style: Theme.of(context).textTheme.titleMedium),
    trailing: add == null
        ? null
        : IconButton(
            tooltip: 'Ajouter',
            onPressed: add,
            icon: const Icon(Icons.add),
          ),
  );

  Future<void> _editMarker(Marker marker) async {
    var label = marker.label, at = formatMarker(marker.position);
    final done = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Marqueur'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: label,
              decoration: const InputDecoration(labelText: 'Nom'),
              onChanged: (v) => label = v,
            ),
            TextFormField(
              initialValue: at,
              decoration: const InputDecoration(labelText: 'hh:mm:ss'),
              onChanged: (v) => at = v,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (done != true || !mounted) return;
    final position = parseMarker(at);
    if (position == null) {
      return _say(ScaffoldMessenger.of(context), 'Temps invalide');
    }
    await notes.editMarker(
      marker.copyWith(
        label: label.trim().isEmpty ? marker.label : label.trim(),
        position: position,
      ),
    );
  }

  Widget _row({
    required String title,
    String? subtitle,
    VoidCallback? onTap,
    required VoidCallback edit,
    required Future<void> Function() delete,
  }) => ListTile(
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    onTap: onTap,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Modifier',
          onPressed: edit,
          icon: const Icon(Icons.edit),
        ),
        IconButton(
          tooltip: 'Supprimer',
          onPressed: () async {
            if (await confirm(context, 'Supprimer ?', title)) await delete();
          },
          icon: const Icon(Icons.delete),
        ),
      ],
    ),
  );

  List<Widget> _tags(List<Tag> all, List<SongTag> linked) {
    final key = notes.key(widget.path);
    final ids = {
      for (final l in linked)
        if (l.path == key) l.tag,
    };
    return [
      _title('Tags', () async {
        final name = await askTag(context, widget.app);
        if (name != null) await notes.addTag(name, [widget.path]);
      }),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(
          spacing: 8,
          children: [
            for (final tag in all)
              if (ids.contains(tag.id))
                InputChip(
                  label: Text(tag.name),
                  onDeleted: () => notes.removeTag(tag.id, [widget.path]),
                ),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: ListView(
      children: [
        StreamBuilder(
          stream: tags,
          builder: (context, all) => StreamBuilder(
            stream: links,
            builder: (context, linked) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _tags(all.data ?? [], linked.data ?? []),
            ),
          ),
        ),
        _title('Commentaires', () async {
          final body = await askComment(context);
          if (body != null) await notes.addComment([widget.path], body);
        }),
        StreamBuilder(
          stream: comments,
          builder: (context, found) => Column(
            children: [
              for (final c in found.data ?? <Comment>[])
                _row(
                  title: c.body,
                  subtitle: date(c.createdAt),
                  edit: () async {
                    final body = await askComment(context, c.body);
                    if (body != null) await notes.editComment(c, body);
                  },
                  delete: () => notes.deleteComment(c),
                ),
            ],
          ),
        ),
        // A position only makes sense for the song being played.
        _title(
          'Marqueurs',
          _current
              ? () => notes.addMarker(
                  widget.path,
                  widget.app.handler.player.position.inMilliseconds,
                  'Marqueur',
                )
              : null,
        ),
        StreamBuilder(
          stream: markers,
          builder: (context, found) => Column(
            children: [
              for (final m in found.data ?? <Marker>[])
                _row(
                  title: '▶ ${formatMarker(m.position)}  ${m.label}',
                  onTap: () {
                    if (_current) {
                      widget.app.handler.seek(
                        Duration(milliseconds: m.position),
                      );
                    }
                  },
                  edit: () => _editMarker(m),
                  delete: () => notes.deleteMarker(m),
                ),
            ],
          ),
        ),
        _title('Artistes', null),
        ListenableBuilder(
          listenable: widget.app.artists,
          builder: (context, _) => Column(
            children: [
              for (final credit in credits(widget.artist, widget.title))
                ListTile(
                  title: Text(
                    split(
                      credit,
                      widget.app.artists.overrides[credit] ??
                          widget.app.artists.separators,
                    ).join(' • '),
                  ),
                  trailing: IconButton(
                    tooltip: 'Séparateurs',
                    icon: const Icon(Icons.edit),
                    onPressed: () =>
                        editSeparators(context, widget.app, [credit]),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// All tags: choose several to play the songs carrying all of them.
class TagsPage extends StatefulWidget {
  const TagsPage(this.app, this.songs, {super.key});

  final App app;
  final List<Song> songs;

  @override
  State<TagsPage> createState() => _TagsPageState();
}

class _TagsPageState extends State<TagsPage> {
  late final notes = widget.app.annotations;
  late final tags = notes.watchTags();
  late final links = notes.watchLinks();
  final chosen = <int>{};

  Future<void> _rename(Tag tag) async {
    final messenger = ScaffoldMessenger.of(context);
    final name = await askName(context, 'Renommer', tag.name);
    if (name != null && !await notes.renameTag(tag.id, name)) {
      _say(messenger, 'Ce tag existe déjà');
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: tags,
    builder: (context, all) => StreamBuilder(
      stream: links,
      builder: (context, linked) {
        final found = all.data ?? <Tag>[];
        final wanted = chosen.intersection({for (final t in found) t.id});
        final tagged = <String, Set<int>>{};
        for (final l in linked.data ?? <SongTag>[]) {
          tagged.putIfAbsent(notes.path(l.path), () => {}).add(l.tag);
        }
        final songs = wanted.isEmpty
            ? <Song>[]
            : widget.songs
                  .where((s) => tagged[s.path]?.containsAll(wanted) ?? false)
                  .toList();
        return Scaffold(
          appBar: AppBar(title: const Text('Mes tags')),
          body: Column(
            children: [
              if (found.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Aucun tag. Ajoutez-en avec le menu d’un titre.'),
                ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.3,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final tag in found)
                        GestureDetector(
                          onLongPress: () => _rename(tag),
                          child: InputChip(
                            label: Text(tag.name),
                            selected: wanted.contains(tag.id),
                            onSelected: (on) => setState(() {
                              on ? chosen.add(tag.id) : chosen.remove(tag.id);
                            }),
                            onDeleted: () async {
                              if (await confirm(
                                context,
                                'Supprimer le tag ?',
                                tag.name,
                              )) {
                                await notes.deleteTag(tag.id);
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (wanted.isNotEmpty && songs.isEmpty)
                Text('${count(0)} avec tous ces tags'),
              Expanded(child: SongList(widget.app, songs)),
            ],
          ),
        );
      },
    ),
  );
}
