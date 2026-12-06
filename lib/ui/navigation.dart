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
import 'package:shared_preferences/shared_preferences.dart';

/// The pages that can sit in the bottom bar.
enum Destination {
  songs('Titres', Icons.music_note),
  albums('Albums', Icons.album),
  artists('Artistes', Icons.person),
  folders('Dossiers', Icons.folder),
  playlists('Playlists', Icons.queue_music),
  search('Recherche', Icons.search),
  statistics('Statistiques', Icons.bar_chart),
  radio('Radio', Icons.radio),
  spoken('Livres audio', Icons.headphones),
  jam('Jam', Icons.group),
  settings('Réglages', Icons.settings);

  const Destination(this._label, this.icon);

  final String _label;
  String get label => tr(_label);
  final IconData icon;
}

/// Which pages are in the bar, in which order. There is no maximum.
class Navigation extends ChangeNotifier {
  Navigation(this._preferences)
    : order = decodeOrder(_preferences.getStringList(_orderKey)),
      hidden = {...?_preferences.getStringList(_hiddenKey)};

  static const _orderKey = 'nav_order', _hiddenKey = 'nav_hidden';
  final SharedPreferences _preferences;
  List<Destination> order;
  final Set<String> hidden;

  /// The saved order, with pages added since then at the end.
  static List<Destination> decodeOrder(List<String>? saved) {
    final byName = {for (final d in Destination.values) d.name: d};
    final known = [for (final n in saved ?? <String>[]) ?byName[n]];
    return [...known, ...Destination.values.where((d) => !known.contains(d))];
  }

  /// Settings can never be hidden: it is the way back.
  List<Destination> get visible => order
      .where((d) => d == Destination.settings || !hidden.contains(d.name))
      .toList();

  void toggle(Destination destination) {
    if (!hidden.remove(destination.name)) hidden.add(destination.name);
    _preferences.setStringList(_hiddenKey, hidden.toList());
    notifyListeners();
  }

  void move(int from, int to) {
    order.insert(to, order.removeAt(from));
    _preferences.setStringList(_orderKey, [for (final d in order) d.name]);
    notifyListeners();
  }
}

/// A bottom bar that scrolls when there are more pages than room.
class ScrollingBar extends StatelessWidget {
  const ScrollingBar({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
  });

  final List<Destination> destinations;
  final Destination selected;
  final ValueChanged<Destination> onSelected;

  static const _smallest = 76.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: LayoutBuilder(
            builder: (context, box) {
              final share = box.maxWidth / destinations.length;
              // Too many: the last one is cut in half, to show there is more.
              final width = share >= _smallest
                  ? share
                  : box.maxWidth / ((box.maxWidth / _smallest).floor() - 0.5);
              return ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final d in destinations)
                    InkWell(
                      onTap: () => onSelected(d),
                      child: Semantics(
                        button: true,
                        selected: d == selected,
                        child: SizedBox(
                          width: width,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                d.icon,
                                color: d == selected
                                    ? colors.primary
                                    : colors.onSurfaceVariant,
                              ),
                              Text(
                                d.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: d == selected
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
