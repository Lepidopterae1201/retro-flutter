// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:qr/qr.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../cast/ui.dart';
import '../data/database.dart';
import '../data/grouping.dart';
import '../ui/common.dart';
import 'session.dart';
import 'tv.dart';

const _nameKey = 'jam_name';
const _reactions = ['❤️', '🔥', '😂', '👏', '🎉', '😍', '😭', '👻'];

enum JamSort {
  queue('Ordre de lecture'),
  title('Titre'),
  artist('Artiste'),
  addedBy('Ajouté par');

  const JamSort(this._label);

  final String _label;
  String get label => tr(_label);
}

/// What is shown of the playlist, with each song's place in the queue:
/// searching, filtering and sorting never change the queue.
List<(int, JamTrack)> jamLines(
  List<JamTrack> tracks, {
  String query = '',
  JamSort sort = JamSort.queue,
  String? addedBy,
}) {
  final words = fold(query).split(' ').where((w) => w.isNotEmpty);
  final shown = [
    for (final (i, t) in tracks.indexed)
      if ((addedBy == null || t.addedBy == addedBy) &&
          words.every(fold('${t.title} ${t.artist}').contains))
        (i, t),
  ];
  String key(JamTrack t) => fold(switch (sort) {
    JamSort.title => t.title,
    JamSort.artist => t.artist,
    _ => t.addedBy,
  });
  if (sort != JamSort.queue) {
    shown.sort((a, b) {
      final order = key(a.$2).compareTo(key(b.$2));
      return order != 0 ? order : a.$1.compareTo(b.$1);
    });
  }
  return shown;
}

/// Host side of a Jam: start it, invite guests, follow the shared playlist.
class JamPage extends StatelessWidget {
  const JamPage(this.app, this.songs, {super.key});

  final App app;

  /// Every song of the library, to match the playlists.
  final List<Song> songs;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.jam,
    builder: (context, _) =>
        app.jam.session == null ? _Start(app, songs) : _Running(app, songs),
  );
}

/// Number of the favourites, which are offered like a playlist.
const _likedId = -1, _allId = -2;

Future<List<Playlist>> _filledPlaylists(App app) async => [
  Playlist(id: _allId, name: tr('Toutes les musiques'), sort: 'manual'),
  if (app.liked.paths.isNotEmpty)
    Playlist(id: _likedId, name: tr('Favoris'), sort: 'manual'),
  for (final (list, size) in await app.playlists.watchAll().first)
    if (size > 0) list,
];

Future<List<Song>> _songsOf(App app, int list, List<Song> songs) async {
  if (list == _allId) {
    return [
      for (final s in app.filters.apply(songs))
        if (!app.spoken.isSpoken(s.path)) s,
    ];
  }
  if (list == _likedId) {
    return [
      for (final s in songs)
        if (app.liked.has(s.path)) s,
    ];
  }
  final byPath = {for (final s in songs) s.path: s};
  return [
    for (final path in await app.playlists.watchPaths(list).first)
      ?byPath[path],
  ];
}

void _noPlaylist(BuildContext context) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Aucune playlist contenant des titres'))),
    );

/// The songs of a playlist chosen by the user.
Future<List<Song>?> _choosePlaylist(
  BuildContext context,
  App app,
  List<Song> songs,
) async {
  final all = await _filledPlaylists(app);
  if (!context.mounted) return null;
  if (all.isEmpty) {
    _noPlaylist(context);
    return null;
  }
  final chosen = await showDialog<int>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(tr('Playlists')),
      children: [
        for (final l in all)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, l.id),
            child: Text(l.name),
          ),
      ],
    ),
  );
  return chosen == null ? null : _songsOf(app, chosen, songs);
}

/// Ticks the playlists guests may pick from.
Future<void> _openPlaylists(
  BuildContext context,
  App app,
  List<Song> songs,
) async {
  final all = await _filledPlaylists(app);
  if (!context.mounted) return;
  if (all.isEmpty) return _noPlaylist(context);
  final ticked = {...app.jam.opened};
  final done = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(tr('Les invités peuvent ajouter depuis')),
        contentPadding: const EdgeInsets.symmetric(vertical: 16),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final l in all)
                CheckboxListTile(
                  title: Text(l.name),
                  value: ticked.contains(l.id),
                  onChanged: (v) => setState(
                    () => v! ? ticked.add(l.id) : ticked.remove(l.id),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Annuler')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
  if (done != true) return;
  final chosen = [
    for (final l in all)
      if (ticked.contains(l.id)) l,
  ];
  app.jam.offer(
    {for (final l in chosen) l.id},
    [for (final l in chosen) (l.name, await _songsOf(app, l.id, songs))],
  );
}

class _Start extends StatefulWidget {
  const _Start(this.app, this.songs);

  final App app;
  final List<Song> songs;

  @override
  State<_Start> createState() => _StartState();
}

class _StartState extends State<_Start> {
  final name = TextEditingController();

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((preferences) {
      if (mounted) name.text = preferences.getString(_nameKey) ?? '';
    });
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _start(List<Song> songs) async {
    final messenger = ScaffoldMessenger.of(context);
    final jam = widget.app.jam;
    final host = name.text.trim();
    try {
      (await SharedPreferences.getInstance()).setString(_nameKey, host);
      await jam.start(host.isEmpty ? tr('Hôte') : host, songs);
      // Android 13 asks before showing the notification of the Jam. Not
      // awaited: closing the question without answering never completes.
      unawaited(Permission.notification.request());
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text(
        tr(
          'Tes amis rejoignent depuis le navigateur de leur téléphone ou ordinateur, sur le même Wi-Fi ou sur ton partage de connexion. C’est ton téléphone qui joue la musique.',
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: name,
        maxLength: JamSession.maxName,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: tr('Ton nom')),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: () => _start(const []),
        child: Text(tr('Commencer avec une playlist vide')),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: () async {
          final chosen = await _choosePlaylist(
            context,
            widget.app,
            widget.songs,
          );
          if (chosen != null && mounted) await _start(chosen);
        },
        child: Text(tr('Partir d’une playlist')),
      ),
    ],
  );
}

class _Running extends StatefulWidget {
  const _Running(this.app, this.songs);

  final App app;
  final List<Song> songs;

  @override
  State<_Running> createState() => _RunningState();
}

class _RunningState extends State<_Running>
    with SingleTickerProviderStateMixin {
  static const _playlist = 0, _chat = 1, _invite = 2;

  late final tabs = TabController(
    length: 3,
    vsync: this,
    // A Jam starts by inviting people; afterwards the playlist comes first.
    initialIndex: widget.app.jam.session!.guests.isEmpty ? _invite : _playlist,
  );
  final search = TextEditingController();
  final message = TextEditingController();
  JamSort sort = JamSort.queue;
  String? addedBy;
  var read = 0;
  late var floated = _newest;
  final floating = <(Key, String, double)>[];

  JamSession get session => widget.app.jam.session!;
  int get _newest => session.chat.messages.lastOrNull?.number ?? 0;

  @override
  void initState() {
    super.initState();
    widget.app.jam.addListener(_react);
    tabs.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    widget.app.jam.removeListener(_react);
    tabs.dispose();
    search.dispose();
    message.dispose();
    super.dispose();
  }

  /// New reactions rise across the page.
  void _react() {
    if (!mounted || widget.app.jam.session == null) return;
    final fresh = session.chat.since(floated).where((m) => m.reaction);
    for (final m in fresh) {
      if (floating.length < 40) {
        floating.add((UniqueKey(), m.text, Random().nextDouble()));
      }
    }
    floated = _newest;
  }

  void _say(String text) {
    if (session.chat.say(session.hostName, text)) {
      _react();
      setState(() {});
    }
  }

  Future<void> _stop() async {
    final jam = widget.app.jam;
    final messenger = ScaffoldMessenger.of(context);
    final played = session.played;
    final by = <String, int>{};
    for (final t in played) {
      by[t.addedBy] = (by[t.addedBy] ?? 0) + 1;
    }
    final keepable = jam.keepable.length;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Terminer le Jam')),
        scrollable: true,
        content: Text(
          [
            tr('Les participants seront déconnectés.'),
            if (played.isNotEmpty) ...[
              tr('\nMorceaux joués : {0}', [played.length]),
              for (final e in by.entries) tr('• {0} : {1}', [e.key, e.value]),
              '',
              for (final t in played) '${t.title} — ${t.artist} (${t.addedBy})',
            ],
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Annuler')),
          ),
          if (keepable > 0)
            TextButton(
              onPressed: () => Navigator.pop(context, 'keep'),
              child: Text(
                tr('Garder les morceaux ({0}) et terminer', [keepable]),
              ),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'stop'),
            child: Text(tr('Terminer')),
          ),
        ],
      ),
    );
    if (choice == null) return;
    if (choice == 'keep') {
      final kept = await jam.keep();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            tr('Morceaux enregistrés dans Music/Jam : {0}', [kept]),
          ),
        ),
      );
      // The files go with the Jam: keep it open if a copy failed.
      if (kept < keepable) return;
    }
    await jam.stop();
  }

  Widget _songs() {
    final lines = jamLines(
      session.tracks,
      query: search.text,
      sort: sort,
      addedBy: addedBy,
    );
    final people = [session.hostName, ...session.guests];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: tr('Chercher un titre ou un artiste'),
            ),
          ),
        ),
        Row(
          children: [
            PopupMenuButton<JamSort>(
              onSelected: (s) => setState(() => sort = s),
              itemBuilder: (_) => [
                for (final s in JamSort.values)
                  PopupMenuItem(value: s, child: Text(s.label)),
              ],
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(tr('Tri : {0}', [sort.label])),
              ),
            ),
            PopupMenuButton<int>(
              onSelected: (i) =>
                  setState(() => addedBy = i < 0 ? null : people[i]),
              itemBuilder: (_) => [
                PopupMenuItem(value: -1, child: Text(tr('Tout le monde'))),
                for (final (i, name) in people.indexed)
                  PopupMenuItem(value: i, child: Text(name)),
              ],
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  tr('Ajouté par : {0}', [addedBy ?? 'tout le monde']),
                ),
              ),
            ),
          ],
        ),
        Expanded(
          child: lines.isEmpty
              ? Center(
                  child: Text(
                    session.tracks.isEmpty
                        ? tr('La playlist est vide pour l’instant.')
                        : tr('Aucun résultat'),
                  ),
                )
              : ListView.builder(
                  itemCount: lines.length,
                  itemBuilder: (context, i) {
                    final (index, track) = lines[i];
                    final current = index == session.currentIndex;
                    return ListTile(
                      selected: current,
                      leading: current
                          ? const Icon(Icons.graphic_eq)
                          : Text('${index + 1}'),
                      title: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${track.artist} · ${track.addedBy}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => widget.app.jam.playNow(track.id),
                      trailing: current
                          ? null
                          : PopupMenuButton<VoidCallback>(
                              tooltip: tr('Actions sur le morceau'),
                              onSelected: (action) => action(),
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: () =>
                                      widget.app.jam.playNextInQueue(track.id),
                                  child: Text(tr('Lire ensuite')),
                                ),
                                PopupMenuItem(
                                  value: () => widget.app.jam.remove(track.id),
                                  child: Text(tr('Retirer de la file')),
                                ),
                              ],
                            ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _messages() {
    final messages = session.chat.messages;
    read = _newest;
    return Column(
      children: [
        Expanded(
          child: messages.isEmpty
              ? Center(child: Text(tr('Aucun message pour l’instant.')))
              // From the bottom, so that the newest stays in sight.
              : ListView(
                  reverse: true,
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final m in messages.reversed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(tr('{0} : {1}', [m.name, m.text])),
                      ),
                  ],
                ),
        ),
        Row(
          children: [
            for (final emoji in _reactions)
              Expanded(
                child: InkWell(
                  onTap: () => _say(emoji),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      emoji,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 24),
                    ),
                  ),
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
          child: TextField(
            controller: message,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(
              hintText: tr('Ton message'),
              suffixIcon: IconButton(
                tooltip: tr('Envoyer'),
                icon: const Icon(Icons.send),
                onPressed: _send,
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _send() {
    final before = _newest;
    _say(message.text);
    if (_newest != before) message.clear();
  }

  Widget _inviting() {
    final jam = widget.app.jam;
    final link = jam.link;
    final remoteShown = session.remote && jam.remoteLink != null;
    void change(VoidCallback set) => setState(set);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (link == null)
          Text(tr('Connecte-toi au Wi-Fi ou active le partage de connexion.'))
        else ...[
          Center(child: QrPicture(link)),
          const SizedBox(height: 8),
          SelectableText(
            tr('Sur un ordinateur, ouvre\n{0}\npuis tape le code {1}', [
              Uri.parse(link).authority,
              session.code,
            ]),
            textAlign: TextAlign.center,
          ),
          TextButton.icon(
            icon: const Icon(Icons.share),
            label: Text(tr('Partager le lien')),
            onPressed: () => SharePlus.instance.share(ShareParams(text: link)),
          ),
          // Those on the spot do not need Tailscale.
          if (remoteShown && jam.localLink != null)
            TextButton(
              onPressed: () =>
                  SharePlus.instance.share(ShareParams(text: jam.localLink)),
              child: Text(tr('Partager le lien du réseau local')),
            ),
        ],
        const SizedBox(height: 8),
        Text(
          session.guests.isEmpty
              ? tr(
                  'Personne pour l’instant : scannez le QR code pour rejoindre.',
                )
              : tr('Participants : {0}', [session.guests.join(', ')]),
        ),
        const SizedBox(height: 16),
        Text(tr('Contrôle des invités')),
        const SizedBox(height: 8),
        SegmentedButton<JamControl>(
          segments: [
            for (final c in JamControl.values)
              ButtonSegment(value: c, label: Text(c.label)),
          ],
          selected: {session.votes.control},
          onSelectionChanged: (s) =>
              change(() => session.votes.control = s.first),
        ),
        SwitchListTile(
          title: Text(tr('Écoute sur les appareils des invités')),
          value: session.listening,
          onChanged: (v) => change(() => session.listening = v),
        ),
        SwitchListTile(
          title: Text(tr('Autoriser le téléchargement')),
          value: session.downloads,
          onChanged: (v) => change(() => session.downloads = v),
        ),
        SwitchListTile(
          title: Text(tr('Invités à distance (Tailscale)')),
          subtitle: !session.remote
              ? null
              : Text(
                  jam.remoteLink == null
                      ? tr(
                          'Tailscale n’est pas connecté sur ce téléphone : le QR code ne marche que sur place.',
                        )
                      : tr(
                          'Le QR code et le lien passent par Tailscale, pour les invités qui l’ont.',
                        ),
                ),
          value: session.remote,
          onChanged: (v) => change(() => session.remote = v),
        ),
        ListTile(
          title: Text(tr('Playlists ouvertes aux invités')),
          subtitle: Text(
            session.catalogueName.isEmpty
                ? tr('Aucune')
                : session.catalogueName,
          ),
          onTap: () => _openPlaylists(context, widget.app, widget.songs),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final unread = session.chat.since(read).length;
    return Stack(
      children: [
        Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TabBar(
                    controller: tabs,
                    tabs: [
                      Tab(text: tr('Playlist')),
                      Tab(
                        child: Badge(
                          isLabelVisible: tabs.index != _chat && unread > 0,
                          label: Text('$unread'),
                          child: Text(tr('Tchat')),
                        ),
                      ),
                      Tab(text: tr('Inviter')),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('Écran télé'),
                  icon: const Icon(Icons.tv),
                  onPressed: () =>
                      Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute<void>(
                          builder: (_) => TvPage(widget.app),
                        ),
                      ),
                ),
                CastButton(widget.app),
                IconButton(
                  tooltip: tr('Terminer le Jam'),
                  icon: const Icon(Icons.stop_circle_outlined),
                  onPressed: _stop,
                ),
              ],
            ),
            Expanded(
              child: switch (tabs.index) {
                _playlist => _songs(),
                _chat => _messages(),
                _ => _inviting(),
              },
            ),
          ],
        ),
        for (final (key, emoji, x) in floating)
          Positioned.fill(
            key: key,
            child: IgnorePointer(
              child: Ghost(
                emoji,
                x,
                () => setState(() => floating.removeWhere((f) => f.$1 == key)),
              ),
            ),
          ),
      ],
    );
  }
}

/// A reaction rises like a ghost: swaying, half transparent, then gone.
class Ghost extends StatelessWidget {
  const Ghost(this.emoji, this.x, this.gone, {super.key});

  final String emoji;
  final double x;
  final VoidCallback gone;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, area) => TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(seconds: 4),
      onEnd: gone,
      builder: (context, t, _) => Align(
        alignment: Alignment.bottomLeft,
        child: Transform.translate(
          offset: Offset(
            x * area.maxWidth * 0.75 + sin(t * 3 * pi) * area.maxWidth * 0.08,
            -t * area.maxHeight * 0.85,
          ),
          child: Opacity(
            opacity: 0.85 * max(0, min(1, min(t * 6, (1 - t) * 2))),
            child: Transform.scale(
              scale: 0.7 + 0.7 * t,
              child: Text(emoji, style: const TextStyle(fontSize: 44)),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Always black on white, whatever the theme, so that cameras can read it.
class QrPicture extends StatelessWidget {
  const QrPicture(this.text, {super.key, this.size = 240});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('QR code pour rejoindre le Jam'),
    child: CustomPaint(size: Size.square(size), painter: _QrPainter(text)),
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.text);

  final String text;

  @override
  void paint(Canvas canvas, Size size) {
    final image = QrImage(
      QrCode(
        payload: QrPayload.fromString(text),
        errorCorrectLevel: QrErrorCorrectLevel.low,
      ),
    );
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final unit = size.width / (image.moduleCount + 8);
    final black = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var y = 0; y < image.moduleCount; y++) {
      for (var x = 0; x < image.moduleCount; x++) {
        if (image.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH((x + 4) * unit, (y + 4) * unit, unit, unit),
            black,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.text != text;
}
