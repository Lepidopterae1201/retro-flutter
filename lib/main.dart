import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'audio/handler.dart';
import 'library/library.dart';
import 'network/server.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final handler = await AudioService.init(
    builder: Handler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'dev.lepidopterae.retro_phalene.audio',
      androidNotificationChannelName: 'Lecture',
    ),
  );
  await (await AudioSession.instance).configure(
    const AudioSessionConfiguration.music(),
  );
  final documents = await getApplicationDocumentsDirectory();
  runApp(
    MaterialApp(
      title: 'Retro Phalène',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF7C4DFF)),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF7C4DFF),
        brightness: Brightness.dark,
      ),
      home: Prototype(
        handler,
        Library(Directory(p.join(documents.path, 'music'))),
      ),
    ),
  );
}

/// Step 0: only what must be proved on a real phone.
class Prototype extends StatefulWidget {
  const Prototype(this.handler, this.library, {super.key});

  final Handler handler;
  final Library library;

  @override
  State<Prototype> createState() => _PrototypeState();
}

class _PrototypeState extends State<Prototype> {
  final server = LocalServer();
  late List<File> songs = widget.library.songs();
  String address = '';

  void refresh() => setState(() => songs = widget.library.songs());

  void say(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  /// Runs [action] and shows what went wrong: there is no debugger on iOS here.
  Future<void> attempt(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) say('$e');
    }
  }

  Future<void> import() => attempt(() async {
    final picked = await FilePicker.pickFiles(type: FileType.audio);
    for (final file in picked) {
      final path = file.path;
      if (path == null) continue;
      await File(path).copy(widget.library.place(file.name).path);
    }
    refresh();
  });

  Future<void> rename(File song) async {
    final field = TextEditingController(text: Library.title(song));
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Titre écrit dans le fichier'),
        content: TextField(controller: field, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('Écrire'),
          ),
        ],
      ),
    );
    if (title == null || title.trim().isEmpty) return;
    await attempt(() async {
      Library.rename(song, title.trim());
      refresh();
      say('Titre relu : ${Library.title(song)}');
    });
  }

  Future<void> toggleServer(bool on) => attempt(() async {
    if (on) {
      await server.start();
      final found = await LocalServer.addresses();
      address = found.map((a) => 'http://$a:${server.port}').join('\n');
    } else {
      await server.stop();
      address = '';
    }
    setState(() {});
  });

  @override
  void dispose() {
    server.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Retro Phalène – prototype')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: import,
        icon: const Icon(Icons.add),
        label: const Text('Importer'),
      ),
      body: Column(
        children: [
          SwitchListTile(
            title: const Text('Mini-serveur local'),
            subtitle: Text(server.running ? address : 'Arrêté'),
            value: server.running,
            onChanged: toggleServer,
          ),
          const Divider(),
          Expanded(
            child: songs.isEmpty
                ? const Center(child: Text('Importez un MP3 ou un M4A.'))
                : ListView(
                    children: [
                      for (final song in songs)
                        ListTile(
                          title: Text(Library.title(song)),
                          subtitle: Text(p.basename(song.path)),
                          onTap: () => attempt(
                            () => widget.handler.playFile(
                              song.path,
                              Library.title(song),
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.edit),
                            onPressed: () => rename(song),
                          ),
                        ),
                    ],
                  ),
          ),
          StreamBuilder<PlaybackState>(
            stream: widget.handler.playbackState,
            builder: (context, state) {
              final playing = state.data?.playing ?? false;
              final item = widget.handler.mediaItem.value;
              if (item == null) return const SizedBox.shrink();
              return SafeArea(
                child: ListTile(
                  title: Text(item.title),
                  leading: IconButton(
                    icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                    onPressed: playing
                        ? widget.handler.pause
                        : widget.handler.play,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
