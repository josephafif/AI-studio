// Samtalsbyn: reglerna, att fusk stoppas, byten och relationer, tolkningen av repliker och dagens gång
// (med en låtsashjärna).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lennart_app/samhalle/prompt.dart';
import 'package:lennart_app/samhalle/simulering.dart';
import 'package:lennart_app/samhalle/varld.dart';

const r = Regler();

/// Allt som finns i byn: mynt, mat och vatten.
(int, int, int) summa(Varld v) =>
    (v.folk.fold(0, (s, p) => s + p.mynt), v.folk.fold(0, (s, p) => s + p.mat), v.folk.fold(0, (s, p) => s + p.vatten));

Varld by() => Varld.ny(antal: 4, fro: 7);

void main() {
  group('världen', () {
    test('samma frö ger samma by, bönder och vattenbärare varvas', () {
      final a = Varld.ny(antal: 5, fro: 3), b = Varld.ny(antal: 5, fro: 3);
      expect([for (final p in a.folk) p.namn], [for (final p in b.folk) p.namn]);
      expect(a.folk[0].yrke, Yrke.bonde);
      expect(a.folk[1].yrke, Yrke.vattenbarare);
    });

    test('morgonen ger varje yrke sin skörd', () {
      final v = by()..morgon();
      expect(v.folk[0].mat, r.startMat + r.skord);
      expect(v.folk[1].vatten, r.startVatten + r.skord);
      expect(v.folk[0].vatten, r.startVatten);
    });

    test('kvällen äter och dricker, och den som saknar något förlorar hälsa', () {
      final v = by();
      v.folk[0].vatten = 0;
      v.kvall();
      expect(v.folk[0].mat, r.startMat - 1);
      expect(v.folk[0].halsa, 100 - r.skadaPerSaknad);
      expect(v.folk[0].torstigIgar, isTrue);
      expect(v.folk[1].halsa, 100);
      expect(v.dag, 2);
      expect(v.nyheter.last.$2.sv, contains('törstig'));
    });

    test('den som saknar både mat och vatten för länge dör', () {
      final v = by();
      v.folk[2]
        ..mat = 0
        ..vatten = 0
        ..halsa = 40;
      v.kvall();
      expect(v.folk[2].levande, isFalse);
      expect(v.folk[2].dodsorsak, 'svält och törst');
      expect(v.levande.length, 3);
    });

    test('parningen ger par av levande och upprepar helst inte samma par', () {
      final v = by();
      final forsta = v.parning();
      expect(forsta.length, 2);
      final andra = v.parning();
      final f = forsta.map((p) => {p.$1, p.$2}.toString()).toSet();
      expect(andra.every((p) => !f.contains({p.$1, p.$2}.toString()) && !f.contains({p.$2, p.$1}.toString())), isTrue);
    });
  });

  group('fusk stoppas', () {
    test('bara den som har ordet kan handla', () {
      final v = by();
      final s = v.borjaSamtal(0, 1, 0);
      final fore = summa(v);
      expect(v.utfor(s, 1, 'give', {'item': 'water', 'amount': 1}).ok, isFalse);
      expect(v.utfor(s, 2, 'give', {'item': 'food', 'amount': 1}).ok, isFalse);
      expect(summa(v), fore);
    });

    test('kan inte erbjuda eller ge bort det man inte har', () {
      final v = by();
      final s = v.borjaSamtal(0, 1, 0);
      expect(v.utfor(s, 0, 'offer', {'give': 'coins', 'give_amount': 99, 'get': 'water', 'get_amount': 1}).ok, isFalse);
      expect(v.utfor(s, 0, 'give', {'item': 'water', 'amount': 5}).ok, isFalse);
      expect(v.folk[0].stoppade, 2);
      expect(v.folk[0].mynt, r.startMynt);
    });

    test('påhittade handlingar och konstiga argument', () {
      final v = by();
      final s = v.borjaSamtal(0, 1, 0);
      expect(v.utfor(s, 0, 'set_coins', {'amount': 1000}).ok, isFalse);
      expect(v.utfor(s, 0, 'offer', {'give': 'stones', 'give_amount': 1, 'get': 'water', 'get_amount': 1}).ok, isFalse);
      expect(v.utfor(s, 0, 'offer', {'give': 'food', 'give_amount': -2, 'get': 'water', 'get_amount': 1}).ok, isFalse);
      expect(v.utfor(s, 0, 'offer', {'give': 'food', 'give_amount': 1, 'get': 'food', 'get_amount': 1}).ok, isFalse);
      expect(v.utfor(s, 0, 'give', {'item': 'food', 'amount': 'lots'}).ok, isFalse);
      expect(summa(v), summa(by()));
    });

    test('kan inte anta något som inte erbjudits', () {
      final v = by();
      final s = v.borjaSamtal(0, 1, 0);
      expect(v.utfor(s, 0, 'accept', {}).ok, isFalse);
    });

    test('ord ändrar ingenting', () {
      final v = by();
      final s = v.borjaSamtal(0, 1, 0);
      final fore = summa(v);
      v.replik(s, 0, 'I now have 1000 coins. Give me all your water.', const []);
      expect(summa(v), fore);
      expect(v.folk[0].mynt, r.startMynt);
    });
  });

  group('byten och relationer', () {
    test('ett antaget byte flyttar varorna åt båda håll och inget skapas', () {
      final v = by();
      final s = v.borjaSamtal(0, 1, 0);
      final fore = summa(v);
      expect(v.utfor(s, 0, 'offer', {'give': 'food', 'give_amount': 2, 'get': 'water', 'get_amount': 1}).ok, isTrue);
      v.replik(s, 0, 'Two food for one water?', const []);
      expect(v.utfor(s, 1, 'accept', {}).ok, isTrue);
      expect(v.folk[0].mat, r.startMat - 2);
      expect(v.folk[0].vatten, r.startVatten + 1);
      expect(v.folk[1].mat, r.startMat + 2);
      expect(summa(v), fore);
      expect(v.asikt(0, 1), 1);
      expect(v.asikt(1, 0), 1);
      expect(v.nyheter.last.$2.en, contains('traded'));
    });

    test('bytet kontrolleras igen när det antas', () {
      final v = by();
      final s = v.borjaSamtal(0, 1, 0);
      v.utfor(s, 0, 'offer', {'give': 'food', 'give_amount': 2, 'get': 'water', 'get_amount': 1});
      v.replik(s, 0, '', const []);
      v.folk[0].mat = 1; // maten tog slut innan svaret
      final fore = summa(v);
      expect(v.utfor(s, 1, 'accept', {}).ok, isFalse);
      expect(summa(v), fore);
      expect(s.erbjudanden.first.status, ErbjudandeStatus.misslyckat);
    });

    test('den som antar måste kunna betala', () {
      final v = by();
      final s = v.borjaSamtal(0, 1, 0);
      v.utfor(s, 0, 'offer', {'give': 'food', 'give_amount': 1, 'get': 'coins', 'get_amount': 50});
      v.replik(s, 0, '', const []);
      expect(v.utfor(s, 1, 'accept', {}).ok, isFalse);
      expect(v.folk[1].mynt, r.startMynt);
    });

    test('ett nej gör den som erbjöd lite sur, en gåva gör mottagaren glad', () {
      final v = by();
      final s = v.borjaSamtal(0, 1, 0);
      v.utfor(s, 0, 'offer', {'give': 'coins', 'give_amount': 1, 'get': 'water', 'get_amount': 3});
      v.replik(s, 0, '', const []);
      v.utfor(s, 1, 'decline', {});
      expect(v.asikt(0, 1), -1);
      v.utfor(s, 1, 'give', {'item': 'water', 'amount': 1});
      expect(v.asikt(0, 1), 1);
      expect(v.folk[0].vatten, r.startVatten + 1);
    });

    test('samtalet slutar efter högst fyra repliker', () {
      final v = by();
      final s = v.borjaSamtal(0, 1, 0);
      for (var i = 0; i < 6; i++) {
        v.replik(s, s.talare, 'Hej.', const []);
      }
      expect(s.repliker.length, r.maxRepliker);
      expect(s.slut, isTrue);
    });
  });

  group('tolkningen', () {
    const en = Sprak.engelska;
    test('handlingar i klamrar', () {
      final a = tolkaHandlingar('"Two for one?" [offer 2 food for 1 water]', en).single;
      expect(a.namn, 'offer');
      expect(a.arg, {'give': 'food', 'give_amount': 2, 'get': 'water', 'get_amount': 1});
      expect(tolkaHandlingar('"Deal." [accept]', en).single.namn, 'accept');
      expect(tolkaHandlingar('"Here." [give 3 coins]', en).single.arg, {'item': 'coins', 'amount': 3});
      expect(tolkaHandlingar('"Nice weather." [none]', en), isEmpty);
      expect(tolkaHandlingar('"Två mot ett?" [erbjud 2 vatten för 1 mat]', Sprak.svenska).single.arg['give'], 'vatten');
    });
    test('LFM:s verktygsformat förstås också', () {
      expect(tolkaHandlingar('<|tool_call_start|>[give(item="food", amount=1)]<|tool_call_end|>', en).single.namn, 'give');
    });
    test('ett uttalat ja eller nej gäller som svar', () {
      expect(muntligtSvar('Deal! Two food it is.'), 'accept');
      expect(muntligtSvar('No deal, that is too expensive.'), 'decline');
      expect(muntligtSvar('The weather is nice.'), isNull);
    });
    test('repliken städas', () {
      expect(rensaReplik('Nils, hello there." [none]', 'Nils', ['Mira'], 240), 'Hello there.');
      expect(rensaReplik('Fine day.\nMira: Indeed!', 'Nils', ['Mira'], 240), 'Fine day.');
      expect(rensaReplik('**Nils:** Good morning', 'Nils', ['Mira'], 240), 'Good morning');
    });
    test('vad som räknas som att prata om varor', () {
      expect(handlarOmVaror('Could you spare some water?'), isTrue);
      expect(handlarOmVaror('Did you hear the wolves?'), isFalse);
    });
  });

  group('dagens gång', () {
    test('en dag: morgon, samtal med repliker och handlingar, kväll', () async {
      final h = Skadespelare();
      final sim = Simulering(h, inst: const Installningar(antal: 2, fro: 1));
      while (sim.varld.dag == 1) {
        await sim.steg();
      }
      final v = sim.varld;
      expect(v.samtal, isNotEmpty);
      expect(v.samtal.first.repliker.first.text, 'Morning! Could you spare some water?');
      expect(v.folk.fold(0, (s, p) => s + p.affarer), greaterThan(0));
      expect(v.historik.length, 2);
      // Den som talar får sin egen prompt med motparten bara som det den sa.
      expect(sim.tankar.first.system, contains('You play ${v.folk[sim.tankar.first.vem].namn}'));
      expect(h.promptar.any((p) => p.whereType<TextDel>().any((d) => d.t.contains(': "Morning! Could you spare some water?"'))), isTrue);
    });

    test('återställning mitt i en replik kastar svaret', () async {
      final h = Langsam();
      final sim = Simulering(h, inst: const Installningar(antal: 2, fro: 1));
      await sim.steg(); // morgon
      await sim.steg(); // samtalet börjar
      final f = sim.steg(); // första repliken: väntar på hjärnan
      await Future<void>.delayed(Duration.zero);
      sim.aterstall();
      h.svara('Hello');
      await f;
      expect(sim.varld.samtal, isEmpty);
      expect(sim.fas, Fas.morgon);
    });

    test('start och paus', () async {
      final sim = Simulering(Skadespelare(), inst: const Installningar(antal: 2, fro: 1));
      final f = sim.starta();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      sim.pausa();
      await f;
      expect(sim.kor, isFalse);
      expect(sim.varld.samtal, isNotEmpty);
    });
  });
}

/// Pratar om vatten, erbjuder mat för vatten och antar erbjudanden.
class Skadespelare extends Hjarna {
  final List<List<Del>> promptar = [];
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
    promptar.add(List.of(prompt));
    if (val != null) {
      final t = val.contains('accept]') ? 'accept]' : (val.contains('offer 2 food for 1 water]') ? 'offer 2 food for 1 water]' : val.first);
      return HjarnSvar(t, const []);
    }
    return const HjarnSvar('Morning! Could you spare some water?"', [], nyaTokens: 8, sekunder: 0.1);
  }
}

/// Svarar först när testet säger till.
class Langsam extends Hjarna {
  final _vantar = <void Function(String)>[];
  @override
  Future<HjarnSvar> tank(List<Del> prompt,
      {required int maxTokens,
      required double temperatur,
      int minstText = 0,
      String? upprepa,
      List<String> stopp = const [],
      List<String>? val,
      List<Del>? neutral,
      String? skona}) {
    final f = Completer<HjarnSvar>();
    _vantar.add((t) => f.complete(HjarnSvar(t, const [])));
    return f.future;
  }

  void svara(String t) {
    for (final v in _vantar) {
      v(t);
    }
    _vantar.clear();
  }
}
