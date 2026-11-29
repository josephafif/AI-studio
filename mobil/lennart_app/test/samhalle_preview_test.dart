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

/// Låtsashjärna för bilderna: spelar upp ett manus av repliker och handlingar. (Den riktiga hjärnan är modellen.)
class _Skadespelare extends Hjarna {
  static const _rader = [
    'Morning! Did you hear the wolves by the river last night?',
    'I did, and I could not sleep a wink. My bucket is full though, if you need water.',
    'I have more bread than I can eat. Two loaves for one bucket?',
    'Deal! You always drive a fair bargain.',
    'You look tired. Is the dark forest keeping you up again?',
    'A little. I keep hearing things between the trees.',
    'Here, take some water. You need it more than I do.',
    'That is kind of you. I will remember it.',
    'Three coins for one water? I am trying to save for a bigger house.',
    'No deal. Water is worth more than that today.',
    'Fine, fine. Then tell me the gossip at least.',
    'They say Olle went to bed hungry. Someone should help him.',
  ];
  int _i = 0, _h = 0;
  @override
  Future<HjarnSvar> tank(List<Del> prompt,
      {required int maxTokens,
      required double temperatur,
      int minstText = 0,
      String? upprepa,
      List<String> stopp = const [],
      List<String>? val,
      List<Del>? neutral,
      String? skona}) async {
    if (val != null) {
      _h++;
      String valj(String t) => val.contains(t) ? t : val.first;
      if (val.contains('accept]')) return HjarnSvar(_h % 3 == 0 ? 'decline]' : 'accept]', const []);
      return HjarnSvar(switch (_h % 4) {
        0 => valj('offer 2 food for 1 water]'),
        1 => valj('give 1 water]'),
        2 => valj('offer 3 coins for 1 water]'),
        _ => valj('none]'),
      }, const []);
    }
    final t = _rader[_i++ % _rader.length];
    return HjarnSvar('$t"', const [], lastaTokens: 180, nyaTokens: 24, sekunder: 2.4);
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
      for (final (flik, fil) in [('Byn', 'byn2'), ('Relationer', 'relationer'), ('Händelser', 'handelser'), ('Ekonomi', 'ekonomi'), ('Hjärna', 'hjarna')]) {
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
    await tester.tap(find.text('Relationer'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview/s-dator-relationer.png'));
  }, skip: !enabled);
}
