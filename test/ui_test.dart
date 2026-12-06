// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/data/database.dart';
import 'package:retro_phalene/podcasts/podcasts.dart';
import 'package:retro_phalene/podcasts/ui.dart';
import 'package:retro_phalene/tags/annotations.dart';
import 'package:retro_phalene/tags/history.dart';
import 'package:retro_phalene/ui/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only the parts of the application a page asks for; any other use fails.
class FakeApp extends Fake implements App {
  FakeApp({Annotations? annotations, Podcasts? podcasts})
    : _annotations = annotations,
      _podcasts = podcasts;

  final Annotations? _annotations;
  final Podcasts? _podcasts;

  @override
  Annotations get annotations => _annotations!;
  @override
  Podcasts get podcasts => _podcasts!;
}

Widget host(Widget page) => MaterialApp(home: page);

void main() {
  testWidgets('the history groups listens by day, newest first', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final notes = Annotations(database, '/home');
    final now = DateTime.now();
    await tester.runAsync(() async {
      await notes.addListen(
        '/home/a.mp3',
        title: 'Aujourd hui song',
        artist: 'A',
        durationMs: 1000,
        playedAt: now.millisecondsSinceEpoch,
      );
      await notes.addListen(
        '/home/b.mp3',
        title: 'Hier song',
        artist: 'B',
        durationMs: 1000,
        playedAt: now.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
      );
    });
    await tester.pumpWidget(host(HistoryPage(FakeApp(annotations: notes), [])));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(find.text('Aujourd’hui'), findsOneWidget);
    expect(find.text('Hier'), findsOneWidget);
    expect(find.text('Aujourd hui song'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Aujourd hui song')).dy,
      lessThan(tester.getTopLeft(find.text('Hier song')).dy),
    );
    // Close the stream before the database goes away.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('an empty history says so', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await tester.pumpWidget(
      host(HistoryPage(FakeApp(annotations: Annotations(database, '/h')), [])),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(find.text('Aucune écoute pour l’instant.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('the podcasts page lists subscriptions and the Wi-Fi switch', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'podcasts':
          '[{"url":"https://x/f","title":"Mon podcast","auto":0,"seen":[]}]',
    });
    final podcasts = Podcasts(await SharedPreferences.getInstance(), '/h');
    await tester.pumpWidget(host(PodcastsPage(FakeApp(podcasts: podcasts))));
    expect(find.text('Mon podcast'), findsOneWidget);
    expect(find.text('Téléchargement à la main'), findsOneWidget);
    expect(podcasts.wifiOnly, isTrue);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(podcasts.wifiOnly, isFalse);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(find.text('Mon podcast'), findsNothing);
  });
}
