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

import '../ui/common.dart';
import 'stations.dart';

const _countries = {
  '': 'Tous les pays',
  'DE': 'Allemagne',
  'AR': 'Argentine',
  'AU': 'Australie',
  'AT': 'Autriche',
  'BE': 'Belgique',
  'BR': 'Brésil',
  'CA': 'Canada',
  'CN': 'Chine',
  'KR': 'Corée du Sud',
  'DK': 'Danemark',
  'ES': 'Espagne',
  'US': 'États-Unis',
  'FI': 'Finlande',
  'FR': 'France',
  'GR': 'Grèce',
  'IN': 'Inde',
  'IE': 'Irlande',
  'IT': 'Italie',
  'JP': 'Japon',
  'LU': 'Luxembourg',
  'MA': 'Maroc',
  'MX': 'Mexique',
  'NO': 'Norvège',
  'NL': 'Pays-Bas',
  'PL': 'Pologne',
  'PT': 'Portugal',
  'GB': 'Royaume-Uni',
  'RU': 'Russie',
  'SN': 'Sénégal',
  'SE': 'Suède',
  'CH': 'Suisse',
  'CZ': 'Tchéquie',
  'TN': 'Tunisie',
  'UA': 'Ukraine',
};

/// Search for live stations, keep favourites, listen.
class RadioPage extends StatefulWidget {
  const RadioPage(this.app, {super.key});

  final App app;

  @override
  State<RadioPage> createState() => _RadioPageState();
}

class _RadioPageState extends State<RadioPage> {
  final name = TextEditingController();
  final genre = TextEditingController();
  String country = '';

  /// Null while the favourites are shown instead of a search.
  Future<List<Station>>? results;

  @override
  void dispose() {
    name.dispose();
    genre.dispose();
    super.dispose();
  }

  void _search() {
    FocusScope.of(context).unfocus();
    setState(() {
      results = searchStations(name.text, genre.text, country);
    });
  }

  Widget _station(Station station) {
    final app = widget.app;
    final kept = app.favourites.has(station);
    return ListTile(
      leading: const Icon(Icons.radio),
      title: Text(station.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        station.details,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () async {
        final messenger = ScaffoldMessenger.of(context);
        try {
          await app.handler.playStation(station);
        } catch (_) {
          messenger.showSnackBar(
            SnackBar(content: Text(tr('Cette radio ne répond pas'))),
          );
        }
      },
      trailing: IconButton(
        tooltip: kept ? tr('Retirer des favoris') : tr('Ajouter aux favoris'),
        icon: Icon(kept ? Icons.favorite : Icons.favorite_border),
        onPressed: () => app.favourites.toggle(station),
      ),
    );
  }

  Widget _field(TextEditingController controller, String label) => TextField(
    controller: controller,
    decoration: InputDecoration(labelText: label),
    textInputAction: TextInputAction.search,
    onSubmitted: (_) => _search(),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app.favourites,
    builder: (context, _) => ListView(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field(name, tr('Nom de la radio')),
              Row(
                children: [
                  Expanded(child: _field(genre, tr('Genre (en anglais)'))),
                  const SizedBox(width: 16),
                  DropdownButton<String>(
                    value: country,
                    onChanged: (code) => setState(() => country = code!),
                    items: [
                      for (final MapEntry(:key, :value) in _countries.entries)
                        DropdownMenuItem(value: key, child: Text(tr(value))),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _search,
                icon: const Icon(Icons.search),
                label: Text(tr('Chercher')),
              ),
            ],
          ),
        ),
        if (results == null) ...[
          ListTile(title: Text(tr('Favoris'))),
          if (widget.app.favourites.all.isEmpty)
            ListTile(subtitle: Text(tr('Aucune radio favorite'))),
          for (final s in widget.app.favourites.all) _station(s),
        ] else
          FutureBuilder(
            future: results,
            builder: (context, found) {
              final list = found.data ?? [];
              return Column(
                children: [
                  ListTile(
                    title: Text(tr('Résultats')),
                    trailing: TextButton(
                      onPressed: () => setState(() => results = null),
                      child: Text(tr('Favoris')),
                    ),
                  ),
                  if (found.connectionState != ConnectionState.done)
                    const CircularProgressIndicator()
                  else if (found.hasError)
                    Text(tr('Recherche impossible'))
                  else if (list.isEmpty)
                    Text(tr('Aucune radio trouvée')),
                  for (final s in list) _station(s),
                ],
              );
            },
          ),
      ],
    ),
  );
}
