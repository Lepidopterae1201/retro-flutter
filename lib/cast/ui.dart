import '../i18n.dart';
import 'dart:io';

import 'package:flutter/material.dart';

import '../ui/common.dart';

/// "Cast to": Android only, an iPhone has AirPlay in its control centre.
class CastButton extends StatelessWidget {
  const CastButton(this.app, {super.key});

  final App app;

  @override
  Widget build(BuildContext context) => !Platform.isAndroid
      ? const SizedBox.shrink()
      : ListenableBuilder(
          listenable: app.cast,
          builder: (context, _) => IconButton(
            tooltip: tr('Caster sur'),
            icon: Icon(
              app.cast.device == null ? Icons.cast : Icons.cast_connected,
            ),
            onPressed: () async {
              app.cast.error = null;
              app.cast.scan();
              await showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                builder: (_) => _CastSheet(app),
              );
              app.cast.stopScan();
            },
          ),
        );
}

class _CastSheet extends StatelessWidget {
  const _CastSheet(this.app);

  final App app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.cast,
    builder: (context, _) {
      final cast = app.cast;
      return ListView(
        shrinkWrap: true,
        children: [
          if (cast.error != null)
            ListTile(
              leading: const Icon(Icons.error_outline),
              title: Text(cast.error!),
            ),
          if (cast.device != null) ...[
            ListTile(
              leading: const Icon(Icons.cast_connected),
              title: Text(cast.device!),
              trailing: TextButton(
                onPressed: cast.disconnect,
                child: Text(tr('Arrêter')),
              ),
            ),
            ListTile(
              leading: Icon(Icons.volume_up, semanticLabel: tr('Volume')),
              title: Slider(
                value: cast.volume.clamp(0, 1),
                onChanged: cast.setVolume,
              ),
            ),
          ] else ...[
            ListTile(title: Text(tr('Caster sur'))),
            if (cast.devices.isEmpty)
              ListTile(
                leading: SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: Text(tr('Recherche d’appareils sur le Wi-Fi…')),
              ),
            for (final e in cast.devices.entries)
              ListTile(
                leading: const Icon(Icons.tv),
                title: Text(e.value),
                onTap: () => cast.connect(e.key),
              ),
          ],
        ],
      );
    },
  );
}
