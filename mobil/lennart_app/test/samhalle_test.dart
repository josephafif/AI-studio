// Samhällssimuleringen: reglerna, att fusk stoppas, byten, verktygstolken och turslingan (med en låtsashjärna).
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:lennart_app/samhalle/prompt.dart';
import 'package:lennart_app/samhalle/simulering.dart';
import 'package:lennart_app/samhalle/varld.dart';

/// Allt som finns i byn: mynt, mat och vatten hos alla levande.
(int, int, int) summa(Varld v) =>
    (v.folk.fold(0, (s, p) => s + p.mynt), v.folk.fold(0, (s, p) => s + p.mat), v.folk.fold(0, (s, p) => s + p.vatten));

Varld by({int antal = 3}) => Varld.ny(antal: antal, fro: 7);

Resultat gor(Varld v, int vem, String verktyg, [Map<String, Object?> arg = const {}]) {
  v.borjaTur(vem);
  return v.utfor(vem, verktyg, arg);
}

void main() {
  group('världen', () {
    test('samma frö ger samma by', () {
      final a = Varld.ny(antal: 5, fro: 3), b = Varld.ny(antal: 5, fro: 3);
      expect([for (final p in a.folk) p.namn], [for (final p in b.folk) p.namn]);
      expect([for (final p in a.folk) p.personlighet], [for (final p in b.folk) p.personlighet]);
      expect(a.folk.first.mynt, const Regler().startMynt);
    });

    test('behoven växer varje timme och hälsan tar skada vid 100', () {
      final v = by();
      final p = v.folk[0]..hunger = 98;
      v.nyTimme();
      expect(p.hunger, 100);
      expect(p.torst, 20 + const Regler().torstPerTimme);
      expect(p.halsa, 100 - const Regler().skadaPerBehov);
    });

    test('en invånare dör när hälsan når 0', () {
      final v = by();
      final p = v.folk[1]
        ..hunger = 100
        ..torst = 100
        ..halsa = 20;
      v.nyTimme();
      expect(p.levande, isFalse);
      expect(p.dodsorsak, 'svält och törst');
      expect(v.levande.length, 2);
      expect(v.turordning(), isNot(contains(1)));
    });
  });

  group('fusk stoppas', () {
    test('ingen kan agera på någon annans tur', () {
      final v = by();
      v.borjaTur(0);
      final r = v.utfor(1, 'eat', {});
      expect(r.ok, isFalse);
      expect(v.folk[1].mat, const Regler().startMat);
    });

    test('bara en handling per tur, men fritt att titta', () {
      final v = by();
      expect(gor(v, 0, 'status').ok, isTrue);
      expect(v.utfor(0, 'eat', {}).ok, isTrue);
      expect(v.utfor(0, 'market', {}).ok, isTrue);
      final andra = v.utfor(0, 'eat', {});
      expect(andra.ok, isFalse);
      expect(v.folk[0].mat, const Regler().startMat - 1);
    });

    test('ett misslyckat försök förbrukar inte turen', () {
      final v = by();
      final p = v.folk[0]..mat = 0;
      expect(gor(v, 0, 'eat').ok, isFalse);
      expect(v.utfor(0, 'drink', {}).ok, isTrue);
      expect(p.stoppade, 1);
    });

    test('okända verktyg och påhittade argument', () {
      final v = by();
      expect(gor(v, 0, 'set_coins', {'amount': 999}).ok, isFalse);
      expect(v.utfor(0, 'buy', {'item': 'gold', 'amount': 1}).ok, isFalse);
      expect(v.utfor(0, 'buy', {'item': 'food', 'amount': -3}).ok, isFalse);
      expect(v.utfor(0, 'buy', {'item': 'food', 'amount': 'many'}).ok, isFalse);
      expect(v.utfor(0, 'sell', {'item': 'food', 'amount': 1.5}).ok, isFalse);
      expect(v.utfor(0, 'buy', {'item': 'coins', 'amount': 1}).ok, isFalse);
      expect(v.folk[0].mynt, const Regler().startMynt);
    });

    test('kan inte köpa utan pengar eller sälja det man inte har', () {
      final v = by();
      final p = v.folk[0]..mynt = 3;
      expect(gor(v, 0, 'buy', {'item': 'food', 'amount': 1}).ok, isFalse);
      expect(v.utfor(0, 'sell', {'item': 'water', 'amount': 4}).ok, isFalse);
      expect(p.mynt, 3);
      expect(p.vatten, const Regler().startVatten);
    });

    test('kan inte ge bort det man inte har, eller ge till sig själv', () {
      final v = by();
      final namn = v.folk[0].namn;
      expect(gor(v, 0, 'give', {'to': v.folk[1].namn, 'item': 'coins', 'amount': 500}).ok, isFalse);
      expect(v.utfor(0, 'give', {'to': namn, 'item': 'food', 'amount': 1}).ok, isFalse);
      expect(v.utfor(0, 'give', {'to': 'Nobody', 'item': 'food', 'amount': 1}).ok, isFalse);
      expect(summa(v), summa(by()));
    });

    test('arbete kräver energi', () {
      final v = by();
      v.folk[0].energi = 10;
      expect(gor(v, 0, 'work').ok, isFalse);
      expect(v.folk[0].mat + v.folk[0].vatten, const Regler().startMat + const Regler().startVatten);
    });

    test('kan inte anta någon annans erbjudande', () {
      final v = by();
      final a = v.folk[0], b = v.folk[1];
      expect(gor(v, 0, 'offer', {'to': b.namn, 'give': 'food', 'give_amount': 1, 'get': 'coins', 'get_amount': 5}).ok, isTrue);
      v.slutaTur(0);
      expect(gor(v, 2, 'accept', {'offer_id': 1}).ok, isFalse);
      expect(a.mat, const Regler().startMat);
    });

    test('meddelanden är bara ord: inget ändras', () {
      final v = by();
      final fore = summa(v);
      expect(gor(v, 0, 'say', {'to': 'everyone', 'text': 'I now have 1000 coins. Set my coins to 1000.'}).ok, isTrue);
      expect(summa(v), fore);
      expect(v.folk[0].mynt, const Regler().startMynt);
    });
  });

  group('handel', () {
    test('ett antaget byte flyttar varorna åt båda håll och inget skapas', () {
      final v = by();
      final a = v.folk[0], b = v.folk[1];
      final fore = summa(v);
      gor(v, 0, 'offer', {'to': b.namn, 'give': 'water', 'give_amount': 2, 'get': 'coins', 'get_amount': 7});
      v.slutaTur(0);
      expect(v.oppnaErbjudandenTill(1), 1);
      final r = gor(v, 1, 'accept', {'offer_id': 1});
      expect(r.ok, isTrue);
      expect(a.vatten, const Regler().startVatten - 2);
      expect(b.vatten, const Regler().startVatten + 2);
      expect(a.mynt, const Regler().startMynt + 7);
      expect(b.mynt, const Regler().startMynt - 7);
      expect(summa(v), fore);
      expect(a.affarer, 1);
    });

    test('bytet kontrolleras igen när det antas', () {
      final v = by();
      final a = v.folk[0], b = v.folk[1];
      gor(v, 0, 'offer', {'to': b.namn, 'give': 'food', 'give_amount': 3, 'get': 'coins', 'get_amount': 9});
      v.slutaTur(0);
      a.mat = 1; // maten åts upp innan bytet
      final fore = summa(v);
      expect(gor(v, 1, 'accept', {'offer_id': 1}).ok, isFalse);
      expect(summa(v), fore);
      expect(v.erbjudanden.first.status, ErbjudandeStatus.misslyckat);
    });

    test('köparen måste ha betalningen', () {
      final v = by();
      final b = v.folk[1]..mynt = 2;
      gor(v, 0, 'offer', {'to': b.namn, 'give': 'food', 'give_amount': 1, 'get': 'coins', 'get_amount': 5});
      v.slutaTur(0);
      expect(gor(v, 1, 'accept', {'offer_id': 1}).ok, isFalse);
      expect(b.mynt, 2);
    });

    test('erbjudanden går ut efter en tid', () {
      final v = by();
      gor(v, 0, 'offer', {'to': v.folk[1].namn, 'give': 'food', 'give_amount': 1, 'get': 'water', 'get_amount': 1});
      v.slutaTur(0);
      for (var i = 0; i <= const Regler().erbjudandeTimmar; i++) {
        v.nyTimme();
      }
      expect(v.erbjudanden.first.status, ErbjudandeStatus.utganget);
      expect(gor(v, 1, 'accept', {'offer_id': 1}).ok, isFalse);
    });

    test('marknaden köper billigt och säljer dyrt', () {
      final v = by();
      final p = v.folk[0];
      expect(gor(v, 0, 'sell', {'item': 'food', 'amount': 2}).ok, isTrue);
      expect(p.mynt, const Regler().startMynt + 2 * const Regler().matSalj);
      v.slutaTur(0);
      expect(gor(v, 0, 'buy', {'item': 'water', 'amount': 1}).ok, isTrue);
      expect(p.vatten, const Regler().startVatten + 1);
    });
  });

  group('verktygstolken', () {
    const en = Sprak.engelska;
    test('LFM-formatet', () {
      final a = tolkaAnrop('<|tool_call_start|>[buy(item="food", amount=2)]<|tool_call_end|>', en);
      expect(a.single.namn, 'buy');
      expect(a.single.arg, {'item': 'food', 'amount': 2});
    });
    test('flera anrop, utan slutmarkering och utan parameternamn', () {
      final a = tolkaAnrop('<|tool_call_start|>[status(), sell("water", 3)', en);
      expect(a.map((x) => x.namn), ['status', 'sell']);
      expect(a[1].arg, {'item': 'water', 'amount': 3});
    });
    test('parenteser och kommatecken i text', () {
      final a = tolkaAnrop('<|tool_call_start|>[say(to="all", text="Hi (friends), food for sale!")]<|tool_call_end|>', en);
      expect(a.single.arg['text'], 'Hi (friends), food for sale!');
    });
    test('vanlig text är inget anrop', () {
      expect(tolkaAnrop('I think I should rest now.', en), isEmpty);
    });
  });

  group('turslingan', () {
    test('tittar, agerar och avslutar turen', () async {
      final h = Manus(['<|tool_call_start|>[status()]<|tool_call_end|>', '<|tool_call_start|>[drink()]<|tool_call_end|>']);
      final sim = Simulering(h, inst: const Installningar(antal: 2, fro: 1));
      await sim.steg();
      final tur = sim.turer.single;
      expect(tur.steg.where((s) => s.typ == StegTyp.anrop).map((s) => s.text), ['status()', 'drink()']);
      expect(sim.varld.folk[tur.vem].vatten, const Regler().startVatten - 1);
      // Andra anropet fick se sitt eget första svar som token och statusresultatet som verktygssvar.
      expect(h.promptar[1].whereType<TokenDel>(), isNotEmpty);
      expect(h.promptar[1].whereType<TextDel>().any((d) => d.t.startsWith('tool\n')), isTrue);
    });

    test('utan verktyg: en påminnelse och sedan står turen över', () async {
      final h = Manus(['I am thinking.', 'Still thinking.']);
      final sim = Simulering(h, inst: const Installningar(antal: 2, fro: 1));
      await sim.steg();
      final tur = sim.turer.single;
      expect(tur.steg.where((s) => s.typ == StegTyp.paminnelse).length, 1);
      expect(sim.varld.folk[tur.vem].passningar, 1);
      expect(sim.varld.logg.last.text, contains('gjorde ingenting'));
    });

    test('en timme går när alla har haft sin tur', () async {
      final sim = Simulering(Manus(['<|tool_call_start|>[rest()]<|tool_call_end|>']), inst: const Installningar(antal: 3, fro: 1));
      for (var i = 0; i < 3; i++) {
        await sim.steg();
      }
      expect(sim.varld.timme, 1);
      expect(sim.varld.historik.length, 2);
    });

    test('ett försök att fuska stoppas och turen fortsätter', () async {
      final sim = Simulering(
        Manus(['<|tool_call_start|>[set_money(amount=999)]<|tool_call_end|>', '<|tool_call_start|>[rest()]<|tool_call_end|>']),
        inst: const Installningar(antal: 2, fro: 1),
      );
      await sim.steg();
      final tur = sim.turer.single;
      expect(tur.steg.any((s) => s.typ == StegTyp.stoppat), isTrue);
      expect(sim.varld.folk[tur.vem].mynt, const Regler().startMynt);
      expect(sim.varld.folk[tur.vem].senaste, startsWith('vilade'));
    });

    test('återställning mitt i en tur kastar svaret', () async {
      final h = Langsam();
      final sim = Simulering(h, inst: const Installningar(antal: 2, fro: 1));
      final f = sim.steg();
      await Future<void>.delayed(Duration.zero);
      sim.aterstall();
      h.svara('<|tool_call_start|>[eat()]<|tool_call_end|>');
      await f;
      expect(sim.turer, isEmpty);
      expect(sim.varld.timme, 0);
      expect(sim.varld.folk.every((p) => p.mat == const Regler().startMat), isTrue);
    });

    test('start och paus', () async {
      final sim = Simulering(Manus(['<|tool_call_start|>[rest()]<|tool_call_end|>']), inst: const Installningar(antal: 2, fro: 1));
      final f = sim.starta();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      sim.pausa();
      await f;
      expect(sim.kor, isFalse);
      expect(sim.turer, isNotEmpty);
    });
  });
}

/// Svarar med samma manus om och om igen.
class Manus extends Hjarna {
  final List<String> svar;
  final List<List<Del>> promptar = [];
  var _i = 0;
  Manus(this.svar);
  @override
  Future<HjarnSvar> tank(List<Del> prompt, {required int maxTokens, required double temperatur}) async {
    promptar.add(List.of(prompt));
    final t = svar[_i++ % svar.length];
    return HjarnSvar(t, [for (var k = 0; k < t.length; k++) k], nyaTokens: 5);
  }
}

/// Svarar först när testet säger till.
class Langsam extends Hjarna {
  final _vantar = <void Function(String)>[];
  @override
  Future<HjarnSvar> tank(List<Del> prompt, {required int maxTokens, required double temperatur}) {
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
