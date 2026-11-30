// Formaterad text: tolkningen av Markdown från modellerna, och visningen.
//   LENNART_PREVIEW=1 flutter test test/markdown_test.dart --update-goldens   (skärmdumpar)
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lennart_app/ui/markdown.dart';
import 'package:lennart_app/ui/theme.dart';

String platt(List<Bit> b) => b.map((x) => x.text).join();

const exempel = '''# Bryggan över ån

Den gamla bron byggdes **1874** och är *fortfarande* i bruk. Den har ~~tre~~ fyra valv.

## Fakta

- Längd: 42 m
- Material: granit
  - huggen på plats
- Se [kommunens sida](https://example.com)

1. Gå norrut
2. Sväng vid `kyrkan`

> Det här är ett citat
> på två rader.

| Valv | Spännvidd | Höjd |
|------|----------:|:----:|
| 1    | 9 m       | 4 m  |
| 2    | 11 m      | 5 m  |

```python
def bro(n):
    return n * 2
```

---
Slut.''';

void main() {
  group('tolkning', () {
    test('rubriker, stycken, listor, citat, kod, tabeller och linjer', () {
      final b = tolkaMarkdown(exempel);
      expect(b.map((x) => x.runtimeType.toString()).toList(), [
        'Rubrik', 'Stycke', 'Rubrik', 'Lista', 'Lista', 'Citat', 'Tabell', 'Kodblock', 'Linje', 'Stycke',
      ]);
      expect((b[0] as Rubrik).niva, 1);
      expect(platt((b[0] as Rubrik).bitar), 'Bryggan över ån');
      final punkter = (b[3] as Lista).punkter;
      expect(punkter.length, 4);
      expect(punkter[2].niva, 1);
      expect(punkter.every((p) => p.nummer == null), true);
      expect((b[4] as Lista).punkter.map((p) => p.nummer).toList(), ['1.', '2.']);
      expect(platt(((b[5] as Citat).block.single as Stycke).bitar), 'Det här är ett citat\npå två rader.');
      final t = b[6] as Tabell;
      expect(t.huvud.map(platt).toList(), ['Valv', 'Spännvidd', 'Höjd']);
      expect(t.rader.length, 2);
      expect(t.justering, [TextAlign.left, TextAlign.right, TextAlign.center]);
      final k = b[7] as Kodblock;
      expect(k.sprak, 'python');
      expect(k.kod, 'def bro(n):\n    return n * 2');
    });

    test('stilar i texten', () {
      final b = tolkaRad('Bron är **mycket *gammal*** och `x = 1` och ~~ny~~ och [länk](https://a.se).');
      expect(platt(b), 'Bron är mycket gammal och x = 1 och ny och länk.');
      final fet = b.where((x) => x.fet).map((x) => x.text).join();
      expect(fet, 'mycket gammal');
      expect(b.firstWhere((x) => x.text == 'gammal').kursiv, true);
      expect(b.firstWhere((x) => x.text == 'x = 1').kod, true);
      expect(b.firstWhere((x) => x.text == 'ny').genom, true);
      expect(b.firstWhere((x) => x.text == 'länk').lank, true);
    });

    test('ofullständiga markeringar (medan texten strömmar in) visas som de är', () {
      expect(platt(tolkaRad('Det här är **nästan fet')), 'Det här är **nästan fet');
      expect(platt(tolkaRad('En `bit kod')), 'En `bit kod');
      expect(platt(tolkaRad('Länk [på väg](http')), 'Länk [på väg](http');
      // Ett kodblock utan slut är kod tills det stängs.
      final b = tolkaMarkdown('Så här:\n```dart\nvoid main() {');
      expect(b.last, isA<Kodblock>());
      expect((b.last as Kodblock).kod, 'void main() {');
    });

    test('vanlig text förblir vanlig', () {
      for (final s in [
        'filnamn_med_understreck.txt',
        '2 * 3 = 6 och 4 * 5 = 20',
        'Klockan är 14.30.',
        'pris: 5 kr - 10 kr',
        'snake_case_namn',
      ]) {
        expect(platt(tolkaRad(s)), s, reason: s);
        expect(tolkaRad(s).every((b) => !b.fet && !b.kursiv && !b.kod), true, reason: s);
      }
      // "1." mitt i ett stycke är ingen lista.
      final b = tolkaMarkdown('Han kom 1983\n2. plats blev det.');
      expect(b.single, isA<Stycke>());
    });

    test('escapade tecken', () {
      expect(platt(tolkaRad(r'\*inte kursiv\*')), '*inte kursiv*');
    });

    test('synlig längd räknar inte markeringarna', () {
      expect(synligLangd(tolkaMarkdown('**ab** *c*')), 4);
    });
  });

  group('visning', () {
    Widget app(Widget barn, {bool dark = true}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(dark ? Brightness.dark : Brightness.light),
      home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: barn)),
    );

    testWidgets('allt syns utan fel och markörerna försvinner', (tester) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(MarkdownText(text: exempel, style: const TextStyle(fontSize: 16))));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('**'), findsNothing);
      expect(find.textContaining('Bryggan över ån', findRichText: true), findsOneWidget);
      expect(find.byType(Table), findsOneWidget);
      expect(find.byTooltip('Kopiera koden'), findsOneWidget);
    });

    testWidgets('framskrivningen ändrar inte höjden', (tester) async {
      tester.view.physicalSize = const Size(400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final hojder = <double>[];
      for (final a in [0.0, 0.3, 0.7, 1.0]) {
        await tester.pumpWidget(app(MarkdownText(key: const ValueKey('m'), text: exempel, style: const TextStyle(fontSize: 16), andel: a)));
        hojder.add(tester.getSize(find.byKey(const ValueKey('m'))).height);
      }
      expect(hojder.toSet().length, 1, reason: '$hojder');
    });

    testWidgets('svansen hamnar sist, även i ett ostängt kodblock', (tester) async {
      await tester.pumpWidget(app(MarkdownText(text: '- a\n- b', style: const TextStyle(), svans: const Text('◆'))));
      expect(find.text('◆'), findsOneWidget);
      await tester.pumpWidget(app(MarkdownText(text: '```\nkod', style: const TextStyle(), svans: const Text('◆'))));
      expect(find.text('◆'), findsOneWidget);
      await tester.pumpWidget(app(MarkdownText(text: '', style: const TextStyle(), svans: const Text('◆'))));
      expect(find.text('◆'), findsOneWidget);
    });

    final enabled = Platform.environment['LENNART_PREVIEW'] == '1';
    for (final dark in [true, false]) {
      testWidgets('förhandsbild ${dark ? 'mörk' : 'ljus'}', (tester) async {
        await _loadFonts();
        tester.view.physicalSize = const Size(412 * 2.5, 1180 * 2.5);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(Builder(builder: (context) {
          return app(
            Builder(builder: (context) => MarkdownText(text: exempel, style: TextStyle(color: context.c.text, fontSize: 16, height: 1.5))),
            dark: dark,
          );
        }));
        await tester.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview/markdown-${dark ? 'mork' : 'ljus'}.png'));
      }, skip: !enabled);
    }
  });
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
  await load('serif', ['/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf', '/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf']);
}
