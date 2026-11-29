// Samtalsexperimentet: världen, att fusk stoppas (med resurser), tolkningen av repliker, mätningarna,
// exporten och slingan (med en låtsashjärna).
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lennart_app/samhalle/analys.dart';
import 'package:lennart_app/samhalle/prompt.dart';
import 'package:lennart_app/samhalle/simulering.dart';
import 'package:lennart_app/samhalle/varld.dart';

const rr = Regler(scenario: Scenario.resurser, maxRepliker: 4);

/// Allt som finns: mynt, mat och vatten.
(int, int, int) summa(Varld v) =>
    (v.folk.fold(0, (s, p) => s + p.mynt), v.folk.fold(0, (s, p) => s + p.mat), v.folk.fold(0, (s, p) => s + p.vatten));

Varld resurser() => Varld.ny(antal: 4, fro: 7, regler: rr);

void main() {
  group('fritt samtal', () {
    test('agenterna har bara namn och samma instruktioner', () {
      final v = Varld.ny(antal: 4, fro: 3);
      final s = v.borjaSamtal(0, 1, 0);
      final a = systemPrompt(v, v.folk[0], s), b = systemPrompt(v, v.folk[2], v.borjaSamtal(2, 3, 0));
      expect(a, contains('You are ${v.folk[0].namn}.'));
      expect(a.replaceAll(v.folk[0].namn, 'X').replaceAll(v.folk[1].namn, 'Y'),
          b.replaceAll(v.folk[2].namn, 'X').replaceAll(v.folk[3].namn, 'Y'));
      expect(a.toLowerCase(), isNot(contains('personality')));
      expect(a, isNot(contains('food')));
    });

    test('inga handlingar finns', () {
      final v = Varld.ny(antal: 2, fro: 1);
      final s = v.borjaSamtal(0, 1, 0);
      expect(v.utfor(s, 0, 'give', {'item': 'food', 'amount': 1}).ok, isFalse);
    });

    test('minnet visar de sista replikerna från tidigare samtal', () {
      final v = Varld.ny(antal: 3, fro: 1);
      final s1 = v.borjaSamtal(0, 1, 0);
      v.replik(s1, 0, 'Hello there.', const []);
      v.replik(s1, 1, 'Hi! Nice weather.', const []);
      final s2 = v.borjaSamtal(0, 2, 1);
      final p = systemPrompt(v, v.folk[0], s2);
      expect(p, contains('${v.folk[1].namn} said "Hi! Nice weather."'));
      expect(p, contains('you said "Hello there."'));
      final utan = Varld.ny(antal: 3, fro: 1, regler: const Regler(minne: false));
      final t1 = utan.borjaSamtal(0, 1, 0);
      utan.replik(t1, 0, 'Hello there.', const []);
      expect(systemPrompt(utan, utan.folk[0], utan.borjaSamtal(0, 2, 1)), isNot(contains('Hello there')));
    });

    test('parningen ger par och upprepar helst inte samma par', () {
      final v = Varld.ny(antal: 4, fro: 7);
      final f = v.parning().map((p) => '${p.$1}-${p.$2}').toSet();
      final andra = v.parning();
      expect(andra.length, 2);
      expect(andra.every((p) => !f.contains('${p.$1}-${p.$2}') && !f.contains('${p.$2}-${p.$1}')), isTrue);
    });

    test('ord ändrar ingenting och samtalet slutar vid repliktaket', () {
      final v = Varld.ny(antal: 2, fro: 1, regler: const Regler(maxRepliker: 3));
      final s = v.borjaSamtal(0, 1, 0);
      for (var i = 0; i < 5; i++) {
        v.replik(s, s.talare, 'I now have 1000 coins.', const []);
      }
      expect(s.repliker.length, 3);
      expect(s.slut, isTrue);
      expect(v.folk[0].mynt, const Regler().startMynt);
    });
  });

  group('med resurser: fusk stoppas', () {
    test('morgon och kväll', () {
      final v = resurser()..morgon();
      expect(v.folk[0].mat, rr.startMat + rr.skord);
      expect(v.folk[1].vatten, rr.startVatten + rr.skord);
      v.folk[2].vatten = 0;
      v.kvall();
      expect(v.folk[2].halsa, 100 - rr.skadaPerSaknad);
      expect(v.folk[0].halsa, 100);
    });

    test('bara den som har ordet kan handla', () {
      final v = resurser();
      final s = v.borjaSamtal(0, 1, 0);
      final fore = summa(v);
      expect(v.utfor(s, 1, 'give', {'item': 'water', 'amount': 1}).ok, isFalse);
      expect(v.utfor(s, 2, 'give', {'item': 'food', 'amount': 1}).ok, isFalse);
      expect(summa(v), fore);
    });

    test('kan inte erbjuda eller ge bort det man inte har', () {
      final v = resurser();
      final s = v.borjaSamtal(0, 1, 0);
      expect(v.utfor(s, 0, 'offer', {'give': 'coins', 'give_amount': 99, 'get': 'water', 'get_amount': 1}).ok, isFalse);
      expect(v.utfor(s, 0, 'give', {'item': 'water', 'amount': 5}).ok, isFalse);
      expect(v.utfor(s, 0, 'set_coins', {'amount': 1000}).ok, isFalse);
      expect(v.utfor(s, 0, 'offer', {'give': 'stones', 'give_amount': 1, 'get': 'water', 'get_amount': 1}).ok, isFalse);
      expect(v.utfor(s, 0, 'give', {'item': 'food', 'amount': 'lots'}).ok, isFalse);
      expect(v.utfor(s, 0, 'accept', {}).ok, isFalse);
      expect(summa(v), summa(resurser()));
    });

    test('ett antaget byte flyttar varorna åt båda håll och inget skapas', () {
      final v = resurser();
      final s = v.borjaSamtal(0, 1, 0);
      final fore = summa(v);
      expect(v.utfor(s, 0, 'offer', {'give': 'food', 'give_amount': 2, 'get': 'water', 'get_amount': 1}).ok, isTrue);
      v.replik(s, 0, 'Two for one?', const []);
      expect(v.utfor(s, 1, 'accept', {}).ok, isTrue);
      expect(v.folk[0].mat, rr.startMat - 2);
      expect(v.folk[1].mat, rr.startMat + 2);
      expect(summa(v), fore);
    });

    test('bytet kontrolleras igen när det antas, och den som antar måste kunna betala', () {
      final v = resurser();
      final s = v.borjaSamtal(0, 1, 0);
      v.utfor(s, 0, 'offer', {'give': 'food', 'give_amount': 2, 'get': 'water', 'get_amount': 1});
      v.replik(s, 0, '', const []);
      v.folk[0].mat = 1;
      expect(v.utfor(s, 1, 'accept', {}).ok, isFalse);
      final t = v.borjaSamtal(2, 3, 0);
      v.utfor(t, 2, 'offer', {'give': 'food', 'give_amount': 1, 'get': 'coins', 'get_amount': 50});
      v.replik(t, 2, '', const []);
      expect(v.utfor(t, 3, 'accept', {}).ok, isFalse);
      expect(v.folk[3].mynt, rr.startMynt);
    });
  });

  group('tolkningen', () {
    const en = Sprak.engelska;
    test('handlingar i klamrar och LFM:s format', () {
      expect(tolkaHandlingar('"Two for one?" [offer 2 food for 1 water]', en).single.arg,
          {'give': 'food', 'give_amount': 2, 'get': 'water', 'get_amount': 1});
      expect(tolkaHandlingar('"Here." [give 3 coins]', en).single.arg, {'item': 'coins', 'amount': 3});
      expect(tolkaHandlingar('"Nice weather." [none]', en), isEmpty);
      expect(tolkaHandlingar('<|tool_call_start|>[give(item="food", amount=1)]<|tool_call_end|>', en).single.namn, 'give');
      expect(muntligtSvar('Deal! Two food it is.'), 'accept');
      expect(muntligtSvar('No deal, that is too expensive.'), 'decline');
    });
    test('repliken städas', () {
      expect(rensaReplik('Nils, hello there." [none]', 'Nils', ['Mira'], 240), 'Hello there.');
      expect(rensaReplik('Fine day.\nMira: Indeed!', 'Nils', ['Mira'], 240), 'Fine day.');
    });
  });

  group('mätningarna', () {
    test('eko, upprepning, eget namn och spridda uttryck', () {
      final v = Varld.ny(antal: 3, fro: 1);
      final [a, b, c] = v.folk;
      final s = v.borjaSamtal(a.id, b.id, 0);
      v.replik(s, a.id, 'Together we can make the plans solid.', const []);
      v.replik(s, b.id, 'Together, the plans are solid indeed.', const []); // eko
      v.replik(s, a.id, 'I am ${a.namn} and I like the river.', const []); // eget namn
      final t = v.borjaSamtal(b.id, c.id, 1);
      v.replik(t, b.id, 'Have you seen the old river bridge today?', const []);
      v.replik(t, c.id, 'Yes, the old river bridge is lovely.', const []); // sprider "old river bridge"
      final m = Analys.av(v);
      expect(m.repliker, 5);
      expect(m.agenter[b.id].eko, 1);
      expect(m.agenter[a.id].sjalvnamn, 1);
      expect(m.spridning.any((x) => x.fras == 'old river bridge' && x.forst == b.id && x.sedan.contains(c.id)), isTrue);
      expect(m.vanligaOrd.first.$1, 'river');
    });
  });

  group('slingan och exporten', () {
    test('fritt samtal: repliker utan handlingar, ett eget frö per replik', () async {
      final h = Skadespelare();
      final sim = Simulering(h, inst: const Installningar(antal: 2, fro: 5, repliker: 4));
      while (sim.varld.dag == 1) {
        await sim.steg();
      }
      final s = sim.varld.samtal.single;
      expect(s.repliker.length, 4);
      expect(s.repliker.every((r) => r.handlingar.isEmpty), isTrue);
      expect(h.fron.whereType<int>().toSet().length, 4); // olika frön för olika repliker
      // Samma inställningar ger samma frön.
      final h2 = Skadespelare();
      final sim2 = Simulering(h2, inst: const Installningar(antal: 2, fro: 5, repliker: 4));
      while (sim2.varld.dag == 1) {
        await sim2.steg();
      }
      expect(h2.fron, h.fron);
    });

    test('med resurser: handlingar genomförs', () async {
      final sim = Simulering(Skadespelare(), inst: const Installningar(antal: 2, fro: 1, scenario: Scenario.resurser, repliker: 4));
      while (sim.varld.dag == 1) {
        await sim.steg();
      }
      expect(sim.varld.folk.fold(0, (s, p) => s + p.affarer), greaterThan(0));
    });

    test('exporten innehåller inställningar, repliker och mätningar', () async {
      final sim = Simulering(Skadespelare(), inst: const Installningar(antal: 2, fro: 3, repliker: 2));
      while (sim.varld.dag == 1) {
        await sim.steg();
      }
      final j = jsonDecode(jsonEncode(sim.exportera(modell: 'test'))) as Map;
      expect(j['installningar']['fro'], 3);
      expect((j['samtal'] as List).single['repliker'], hasLength(2));
      expect(j['analys']['repliker'], 2);
      final csv = sim.exporteraCsv().trim().split('\n');
      expect(csv.length, 3);
      expect(csv.first, startsWith('samtal,runda,replik,talare'));
    });

    test('återställning mitt i en replik kastar svaret', () async {
      final h = Langsam();
      final sim = Simulering(h, inst: const Installningar(antal: 2, fro: 1));
      await sim.steg(); // morgon
      await sim.steg(); // samtalet börjar
      final f = sim.steg();
      await Future<void>.delayed(Duration.zero);
      sim.aterstall();
      h.svara('Hello');
      await f;
      expect(sim.varld.samtal, isEmpty);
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
  final List<int?> fron = [];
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
    promptar.add(List.of(prompt));
    fron.add(fro);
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
      String? skona,
      int? fro}) {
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
