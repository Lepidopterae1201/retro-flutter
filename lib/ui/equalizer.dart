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

import '../player/effects.dart';
import 'common.dart';

/// The equalizer of the system, and a boost for songs that are too quiet.
class EqualizerPage extends StatefulWidget {
  const EqualizerPage(this.app, {super.key});

  final App app;

  @override
  State<EqualizerPage> createState() => _EqualizerPageState();
}

class _EqualizerPageState extends State<EqualizerPage> {
  Effects get effects => widget.app.handler.effects;

  @override
  void initState() {
    super.initState();
    // The bands are only known once the device has been asked.
    effects.apply();
  }

  String _hertz(double hz) => hz >= 1000
      ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)} kHz'
      : '${hz.round()} Hz';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Égaliseur'))),
    body: ListenableBuilder(
      listenable: effects,
      builder: (context, _) {
        final found = effects.parameters;
        if (found == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                tr('Lance un titre pour régler l’égaliseur.'),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final range = found.maxDecibels;
        return ListView(
          children: [
            SwitchListTile(
              title: Text(tr('Activer l’égaliseur')),
              value: effects.on,
              onChanged: (on) => effects.change(enabled: on),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final preset in presets)
                    ActionChip(
                      label: Text(tr(preset.name)),
                      onPressed: () => effects.change(
                        enabled: true,
                        bands: gainsFor(
                          preset,
                          found.bands.length,
                          range * 0.8,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            for (final (i, band) in found.bands.indexed)
              ListTile(
                title: Text(_hertz(band.centerFrequency)),
                subtitle: Slider(
                  min: found.minDecibels,
                  max: found.maxDecibels,
                  value: effects.gains[i].clamp(
                    found.minDecibels,
                    found.maxDecibels,
                  ),
                  label: '${effects.gains[i].toStringAsFixed(1)} dB',
                  onChanged: effects.on
                      ? (v) =>
                            effects.change(bands: [...effects.gains]..[i] = v)
                      : null,
                ),
              ),
            const Divider(),
            ListTile(
              title: Text(
                tr('Volume en plus : {0} dB', [effects.boost.round()]),
              ),
              subtitle: Slider(
                min: 0,
                max: 12,
                divisions: 12,
                value: effects.boost,
                label: '${effects.boost.round()} dB',
                onChanged: (v) => effects.change(louder: v),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                tr('Un volume trop fort peut déformer le son.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        );
      },
    ),
  );
}
