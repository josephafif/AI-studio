// Skärmdumpar av Samhälle (utan modell). Körs bara på begäran:
//   LENNART_PREVIEW=1 flutter test test/samhalle_preview_test.dart --update-goldens
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lennart_app/core/catalog.dart';
import 'package:lennart_app/core/engine.dart';
import 'package:lennart_app/samhalle/simulering.dart';
import 'package:lennart_app/ui/samhalle_screen.dart';
import 'package:lennart_app/ui/theme.dart';

/// Låtsashjärna för bilderna: läser sitt statussvar och gör något rimligt. (Den riktiga hjärnan är modellen.)
class _Skadespelare extends Hjarna {
  int _n = 0;
  @override
  Future<HjarnSvar> tank(List<Del> prompt, {required int maxTokens, required double temperatur}) async {
    _n++;
    final texter = prompt.whereType<TextDel>().map((d) => d.t).toList();
    final user = texter.lastWhere((t) => t.startsWith('user\n'));
    final namn = RegExp(r'You are (\w+)').firstMatch(user)?.group(1) ?? '';
    final verktyg = texter.lastWhere((t) => t.startsWith('tool\n'), orElse: () => '');
    String svar;
    if (verktyg.isEmpty) {
      svar = _n % 5 == 0 ? '[inbox()]' : '[status()]';
    } else if (verktyg.contains('"offers":[{')) {
      final id = RegExp(r'"offer_id":(\d+)').firstMatch(verktyg)!.group(1);
      svar = '[accept(offer_id=$id)]';
    } else if (verktyg.contains('"coins"')) {
      final s = (jsonDecode(verktyg.substring(5)) as List).first['result'] as Map;
      int v(String k) => s[k] as int;
      final andra = ['Mira', 'Olle', 'Sana', 'Eskil', 'Tuva', 'Bengt'].where((x) => x != namn).toList();
      final vem = andra[_n % andra.length];
      if (v('thirst') >= 45 && v('water') > 0) {
        svar = '[drink()]';
      } else if (v('hunger') >= 45 && v('food') > 0) {
        svar = '[eat()]';
      } else if (v('energy') < 35) {
        svar = '[rest()]';
      } else if (v('food') > 4) {
        svar = '[offer(to="$vem", give="food", give_amount=2, get="coins", get_amount=${7 + _n % 4})]';
      } else if (v('water') > 5) {
        svar = _n % 3 == 0 ? '[say(to="everyone", text="I have water to spare. Who needs some?")]' : '[sell(item="water", amount=2)]';
      } else if (v('water') == 0 && v('coins') >= 4) {
        svar = '[buy(item="water", amount=1)]';
      } else {
        svar = _n % 7 == 0 ? '[eat(amount=3)]' : '[work()]';
      }
    } else {
      svar = '[work()]';
    }
    return HjarnSvar('<|tool_call_start|>$svar<|tool_call_end|>', const [1, 2, 3], lastaTokens: 120, nyaTokens: 14, sekunder: 1.6);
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
    final sim = Simulering(_Skadespelare(), inst: const Installningar(antal: 6, fro: 4));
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
      final sim = await by(tester, 70);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(dark ? Brightness.dark : Brightness.light),
        home: SamhalleScreen(engine: LennartEngine(), catalog: Catalog.preview([lfm]), sim: sim),
      ));
      await tester.pumpAndSettle();
      final namn = dark ? 'mork' : 'ljus';
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview/s-byn-$namn.png'));
      if (!dark) return;
      for (final (flik, fil) in [('Händelser', 'handelser'), ('Ekonomi', 'ekonomi'), ('Samtal', 'samtal'), ('Hjärna', 'hjarna')]) {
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
    final sim = await by(tester, 90);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.dark),
      home: SamhalleScreen(engine: LennartEngine(), catalog: Catalog.preview([lfm]), sim: sim),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ekonomi'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview/s-dator.png'));
  }, skip: !enabled);
}
