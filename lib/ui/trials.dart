import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../data/database.dart';
import '../network/server.dart';
import 'common.dart';

/// Step 0 checks, kept until the iPhone owners have run them.
class TrialsPage extends StatefulWidget {
  const TrialsPage(this.app, {super.key});

  final App app;

  @override
  State<TrialsPage> createState() => _TrialsPageState();
}

class _TrialsPageState extends State<TrialsPage> {
  final server = LocalServer();
  String address = '';

  void say(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> toggleServer(bool on) async {
    try {
      if (on) {
        await server.start();
        final found = await LocalServer.addresses();
        address = found.map((a) => 'http://$a:${server.port}').join('\n');
      } else {
        await server.stop();
        address = '';
      }
    } catch (e) {
      say('$e');
    }
    if (mounted) setState(() {});
  }

  /// Only imported copies are ever written.
  Future<void> rename(Song song) async {
    final field = TextEditingController(text: song.title);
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
    try {
      writeTitle(File(song.path), title.trim());
      await widget.app.library.rescan();
      say('Titre écrit');
    } catch (e) {
      say('$e');
    }
  }

  @override
  void dispose() {
    server.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final imported = widget.app.library.importFolder.path;
    return Scaffold(
      appBar: AppBar(title: const Text('Essais de faisabilité')),
      body: Column(
        children: [
          SwitchListTile(
            title: const Text('Mini-serveur local'),
            subtitle: Text(server.running ? address : 'Arrêté'),
            value: server.running,
            onChanged: toggleServer,
          ),
          const Divider(),
          const ListTile(title: Text('Titres importés : écrire un titre')),
          Expanded(
            child: StreamBuilder(
              stream: widget.app.library.watchSongs(),
              builder: (context, songs) => ListView(
                children: [
                  for (final song in songs.data ?? <Song>[])
                    if (p.isWithin(imported, song.path))
                      ListTile(
                        title: Text(song.title),
                        trailing: const Icon(Icons.edit),
                        onTap: () => rename(song),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Changes the title and keeps the other tags. Works on a copy first, so a
/// failure leaves the original untouched.
void writeTitle(File file, String title) {
  final copy = file.copySync('${file.path}.writing${p.extension(file.path)}');
  try {
    updateMetadata(copy, (tags) => tags.setTitle(title));
    copy.renameSync(file.path);
  } finally {
    if (copy.existsSync()) copy.deleteSync();
  }
}
