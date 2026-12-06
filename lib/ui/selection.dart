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

/// Something that can be done with all the chosen items.
class Action<K> {
  const Action(this.label, this.run, {this.icon});

  final String label;
  final void Function(List<K> chosen) run;

  /// Shown as a button of its own when set, in the menu otherwise.
  final IconData? icon;
}

/// Chooses several items: a long press starts, then a tap adds or removes.
/// A bar of actions is shown above while something is chosen.
class Selectable<K> extends StatefulWidget {
  const Selectable({
    super.key,
    required this.items,
    required this.actions,
    required this.builder,
  });

  /// Everything on screen, in order.
  final List<K> items;
  final List<Action<K>> actions;
  final Widget Function(
    BuildContext context,
    Set<K> chosen,
    void Function(K) toggle,
  )
  builder;

  @override
  State<Selectable<K>> createState() => _SelectableState<K>();
}

class _SelectableState<K> extends State<Selectable<K>> {
  final picked = <K>{};

  void _toggle(K item) => setState(() {
    if (!picked.remove(item)) picked.add(item);
  });

  void _clear() => setState(picked.clear);

  @override
  Widget build(BuildContext context) {
    // What left the screen is not acted upon.
    final chosen = widget.items.where(picked.contains).toList();
    void run(Action<K> action) {
      _clear();
      action.run(chosen);
    }

    return PopScope(
      canPop: chosen.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _clear();
      },
      child: Column(
        children: [
          if (chosen.isNotEmpty)
            Material(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Annuler la sélection'),
                    onPressed: _clear,
                    icon: const Icon(Icons.close),
                  ),
                  Expanded(child: Text('${chosen.length}')),
                  IconButton(
                    tooltip: tr('Tout sélectionner'),
                    onPressed: () =>
                        setState(() => picked.addAll(widget.items)),
                    icon: const Icon(Icons.select_all),
                  ),
                  for (final action in widget.actions)
                    if (action.icon != null)
                      IconButton(
                        tooltip: action.label,
                        onPressed: () => run(action),
                        icon: Icon(action.icon),
                      ),
                  PopupMenuButton<Action<K>>(
                    onSelected: run,
                    itemBuilder: (context) => [
                      for (final action in widget.actions)
                        if (action.icon == null)
                          PopupMenuItem(
                            value: action,
                            child: Text(action.label),
                          ),
                    ],
                  ),
                ],
              ),
            ),
          Expanded(
            key: const ValueKey('content'),
            child: widget.builder(context, {...chosen}, _toggle),
          ),
        ],
      ),
    );
  }
}
