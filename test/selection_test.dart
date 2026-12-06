// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:flutter/material.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/ui/selection.dart';

void main() {
  testWidgets('chooses several items, in screen order', (tester) async {
    var done = <String>[];
    var shown = ['a', 'b', 'c'];
    Widget app() => MaterialApp(
      home: Scaffold(
        body: Selectable<String>(
          items: shown,
          actions: [Action('Faire', (c) => done = c, icon: Icons.add)],
          builder: (context, chosen, toggle) => ListView(
            children: [
              for (final item in shown)
                ListTile(title: Text(item), onTap: () => toggle(item)),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(app());
    expect(find.byIcon(Icons.close), findsNothing);
    await tester.tap(find.text('c'));
    await tester.tap(find.text('a'));
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.byTooltip('Faire'));
    await tester.pump();
    expect(done, ['a', 'c']);
    expect(find.byIcon(Icons.close), findsNothing);

    await tester.tap(find.byType(ListTile).first);
    await tester.pump();
    await tester.tap(find.byTooltip('Tout sélectionner'));
    // What leaves the screen leaves the selection.
    shown = ['b'];
    await tester.pumpWidget(app());
    await tester.tap(find.byTooltip('Faire'));
    expect(done, ['b']);
  });
}
