import '../i18n.dart';
import 'package:flutter/material.dart';

/// What leaves the phone, and when. The same as PRIVACY.md.
class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme.titleMedium;
    Widget section(String head, String body) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(head, style: title),
          const SizedBox(height: 4),
          Text(body),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Confidentialité'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          section(
            tr('Sur ton téléphone'),
            tr(
              'Ni compte, ni publicité, ni mesure d’audience. Ta musique, tes tags, commentaires, marqueurs, statistiques, playlists et réglages restent sur l’appareil. Ils n’en sortent que dans une sauvegarde que tu enregistres toi-même.',
            ),
          ),
          section(
            tr('Radio en ligne'),
            tr(
              'Ta recherche est envoyée à radio-browser.info. En écoutant, ton adresse IP est vue par la radio.',
            ),
          ),
          section(
            tr('Paroles'),
            tr('Le titre, l’artiste et la durée sont envoyés à lrclib.net.'),
          ),
          section(
            tr('MusicBrainz et pochettes'),
            tr(
              'Le titre, l’artiste et l’album sont envoyés à musicbrainz.org et coverartarchive.org pour compléter les tags.',
            ),
          ),
          section(
            tr('Images d’artistes'),
            tr(
              'Désactivé par défaut. S’il est activé, les noms des artistes sont envoyés à Deezer.',
            ),
          ),
          section(
            tr('Jam et Cast'),
            tr(
              'Le Jam tourne sur ton téléphone, sans serveur du projet : les invités le rejoignent sur le même réseau ou par Tailscale. Cast reste sur ton réseau local.',
            ),
          ),
        ],
      ),
    );
  }
}
