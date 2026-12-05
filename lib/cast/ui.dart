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
            tooltip: 'Caster sur',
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
                child: const Text('Arrêter'),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.volume_up),
              title: Slider(
                value: cast.volume.clamp(0, 1),
                onChanged: cast.setVolume,
              ),
            ),
          ] else ...[
            const ListTile(title: Text('Caster sur')),
            if (cast.devices.isEmpty)
              const ListTile(
                leading: SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: Text('Recherche d’appareils sur le Wi-Fi…'),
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
