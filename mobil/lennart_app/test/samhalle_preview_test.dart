// Skärmdumpar av Samhälle (utan modell). Körs bara på begäran:
//   LENNART_PREVIEW=1 flutter test test/samhalle_preview_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lennart_app/core/catalog.dart';
import 'package:lennart_app/core/engine.dart';
import 'package:lennart_app/samhalle/simulering.dart';
import 'package:lennart_app/ui/samhalle_screen.dart';
import 'package:lennart_app/ui/theme.dart';

/// Låtsashjärna för bilderna: spelar upp ett manus. (Den riktiga hjärnan är modellen.)
class _Skadespelare extends Hjarna {
  static const _rader = [
    'Hi! How has your day been so far?',
    'Pretty quiet. I spent the morning reading. And yours?',
    'Busy, but good. I keep thinking about what Olle said yesterday.',
    'What did he say?',
    'That we should all meet more often. I think he is right.',
    'Maybe. It depends on what we would talk about.',
    'Have you ever considered how much a small group shapes each other?',
    'All the time. We start to sound alike after a while.',
    'Together, exactly. Plans solid.',
    'Together, we are ready. Plans are set.',
    'I liked our talk last time about the old river bridge.',
    'Me too. The old river bridge is a good place to think.',
  ];
  int _i = 0;
  @override
  Future<HjarnSvar> tank(List<Del> prompt,
      {required int maxTokens,
      required double temperatur,
      int minstText = 0,
      String? upprepa,
      List<String> stopp = const [],
      List<String>? val,
      List<Del>? neutral,
      String? skona,
      int? fro}) async {
    if (val != null) return HjarnSvar(val.first, const []);
    final t = _rader[_i++ % _rader.length];
    return HjarnSvar('$t"', const [], lastaTokens: 180, nyaTokens: 24, sekunder: 2.1);
  }
}

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  }

  final flutter = Platform.environment['FLUTTER_ROOT'] ?? '/root/tools/flutter';
  final mf = '$flutter/bin/cache/artifacts/material_fonts';
  await load('Roboto', ['$mf/Roboto-Regular.ttf', '$mf/Roboto-Medium.ttf', '$mf/Roboto-Bold.ttf']);
  await load('MaterialIcons', ['$mf/MaterialIcons-Regular.otf']);
  await load('monospace', ['/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf']);
  await load('serif', ['/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf']);
}

void main() {
  final enabled = Platform.environment['LENNART_PREVIEW'] == '1';
  final lfm = ModelInfo.fromJson({'id': 'lfm2-5-350m', 'name': 'LFM2.5 350M', 'arkitektur': 'lfm2', 'badge': 'LFM', 'hue': 28});

  Future<Simulering> by(WidgetTester tester, int turer) async {
    final sim = Simulering(_Skadespelare(), inst: const Installningar(antal: 5, fro: 4));
    await tester.runAsync(() async {
      for (var i = 0; i < turer; i++) {
        await sim.steg();
      }
    });
    return sim;
  }

  for (final dark in [true, false]) {
    testWidgets('samhälle telefon ${dark ? 'mörk' : 'ljus'}', (tester) async {
      await _loadFonts();
      tester.view.physicalSize = const Size(412 * 2.5, 900 * 2.5);
      tester.view.devicePixelRatio = 2.5;
      final sim = await by(tester, 40);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(dark ? Brightness.dark : Brightness.light),
        home: SamhalleScreen(engine: LennartEngine(), catalog: Catalog.preview([lfm]), sim: sim),
      ));
      await tester.pumpAndSettle();
      final namn = dark ? 'mork' : 'ljus';
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview/s-samtal-$namn.png'));
      if (!dark) return;
      for (final (flik, fil) in [('Analys', 'analys'), ('Nätverk', 'natverk'), ('Agenter', 'agenter'), ('Hjärna', 'hjarna')]) {
        await tester.tap(find.text(flik));
        await tester.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview/s-$fil-$namn.png'));
      }
    }, skip: !enabled);
  }

  testWidgets('samhälle dator', (tester) async {
    await _loadFonts();
    tester.view.physicalSize = const Size(1280 * 1.25, 820 * 1.25);
    tester.view.devicePixelRatio = 1.25;
    final sim = await by(tester, 60);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.dark),
      home: SamhalleScreen(engine: LennartEngine(), catalog: Catalog.preview([lfm]), sim: sim),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview/s-dator.png'));
    await tester.tap(find.text('Analys'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview/s-dator-analys.png'));
  }, skip: !enabled);
}
