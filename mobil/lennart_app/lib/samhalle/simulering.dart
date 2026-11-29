// Simuleringen: turordningen, invånarnas tänkande (språkmodellen via en [Hjarna]) och kopplingen till världen.
//
// En tur: invånaren får den gemensamma systemprompten och sin korta tur-prompt, svarar med verktygsanrop,
// får resultaten och fortsätter tills en handling har lyckats eller stegtaket nås. Allt som händer avgörs
// av [Varld]; här skickas bara anropen vidare och resultaten tillbaka.
import 'dart:async';
import 'dart:convert';

import 'prompt.dart';
import 'varld.dart';

/// En del av prompten: text, ett specialtecken eller modellens egna tidigare svar som token-id:n
/// (så att den ser exakt det den själv skrev, inklusive specialtecknen för verktygsanrop).
sealed class Del {
  Map<String, Object?> get json;
}

class TextDel extends Del {
  final String t;
  TextDel(this.t);
  @override
  Map<String, Object?> get json => {'t': t};
}

class SpecialDel extends Del {
  final String s; // bos, start (<|im_start|>), slut (<|im_end|>)
  SpecialDel(this.s);
  @override
  Map<String, Object?> get json => {'s': s};
}

class TokenDel extends Del {
  final List<int> ids;
  TokenDel(this.ids);
  @override
  Map<String, Object?> get json => {'ids': ids};
}

class HjarnSvar {
  final String text;
  final List<int> ids;
  final int lastaTokens, nyaTokens;
  final double sekunder;
  const HjarnSvar(this.text, this.ids, {this.lastaTokens = 0, this.nyaTokens = 0, this.sekunder = 0});
}

/// Språkmodellen som tänker åt invånarna.
abstract class Hjarna {
  Future<HjarnSvar> tank(List<Del> prompt, {required int maxTokens, required double temperatur});
  void avbryt() {}
}

enum StegTyp { modell, anrop, resultat, stoppat, paminnelse }

class TurSteg {
  final StegTyp typ;
  final String text;
  const TurSteg(this.typ, this.text);
}

/// Allt som hände i en invånares tur – det som visas under "Hjärna".
class Tur {
  final int timme, vem;
  final String prompt;
  final List<TurSteg> steg = [];
  double sekunder = 0;
  int lastaTokens = 0, nyaTokens = 0;
  bool klar = false;
  Tur(this.timme, this.vem, this.prompt);
}

class Installningar {
  final int antal, fro, maxTokens, maxSteg;
  final double temperatur;
  final Sprak sprak;
  const Installningar({
    this.antal = 6,
    this.fro = 1,
    this.maxTokens = 80,
    this.maxSteg = 4,
    this.temperatur = 0.7,
    this.sprak = Sprak.engelska,
  });
  Installningar copyWith({int? antal, int? fro, int? maxTokens, double? temperatur, Sprak? sprak}) => Installningar(
    antal: antal ?? this.antal,
    fro: fro ?? this.fro,
    maxTokens: maxTokens ?? this.maxTokens,
    maxSteg: maxSteg,
    temperatur: temperatur ?? this.temperatur,
    sprak: sprak ?? this.sprak,
  );
}

class Simulering {
  final Hjarna hjarna;
  Installningar inst;
  late Varld varld;
  final _andringar = StreamController<void>.broadcast();
  final List<Tur> turer = [];
  final Map<int, Tur> senasteTur = {};
  List<int> _ko = [];
  bool _kor = false, _upptagen = false;
  int _epok = 0;
  int? tankerNu;
  String? fel;
  double modellSekunder = 0;
  int modellTokens = 0;

  Simulering(this.hjarna, {this.inst = const Installningar()}) {
    varld = Varld.ny(antal: inst.antal, fro: inst.fro, sprak: inst.sprak);
  }

  Stream<void> get andringar => _andringar.stream;
  bool get kor => _kor;
  bool get upptagen => _upptagen;
  void _meddela() {
    if (!_andringar.isClosed) _andringar.add(null);
  }

  /// Kör tur efter tur tills den pausas eller alla har dött.
  Future<void> starta() async {
    if (_kor) return;
    _kor = true;
    fel = null;
    _meddela();
    while (_kor) {
      if (_upptagen) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        continue;
      }
      await _nastaTur();
      if (varld.levande.isEmpty) _kor = false;
      await Future<void>.delayed(Duration.zero); // låt gränssnittet rita
    }
    _meddela();
  }

  /// Pausar efter den tur som pågår.
  void pausa() {
    _kor = false;
    _meddela();
  }

  /// En enda tur (när simuleringen är pausad).
  Future<void> steg() async {
    if (_kor || _upptagen) return;
    await _nastaTur();
  }

  void aterstall([Installningar? ny]) {
    _kor = false;
    _epok++;
    if (_upptagen) hjarna.avbryt();
    inst = ny ?? inst;
    varld = Varld.ny(antal: inst.antal, fro: inst.fro, sprak: inst.sprak);
    turer.clear();
    senasteTur.clear();
    _ko = [];
    tankerNu = null;
    fel = null;
    modellSekunder = 0;
    modellTokens = 0;
    _upptagen = false;
    _meddela();
  }

  void dispose() {
    _kor = false;
    _andringar.close();
  }

  Future<void> _nastaTur() async {
    if (varld.levande.isEmpty) return;
    if (_ko.isEmpty) _ko = varld.turordning();
    final id = _ko.removeAt(0);
    final epok = _epok;
    if (varld.folk[id].levande) {
      try {
        await _tur(id, epok);
      } catch (e) {
        if (epok != _epok) return;
        fel = '$e';
        _kor = false;
        varld.slutaTur(id);
        tankerNu = null;
        _upptagen = false;
        _meddela();
        return;
      }
    }
    if (epok != _epok) return;
    if (_ko.isEmpty) varld.nyTimme();
    _meddela();
  }

  Future<void> _tur(int id, int epok) async {
    _upptagen = true;
    final p = varld.folk[id];
    varld.borjaTur(id);
    tankerNu = id;
    final user = turPrompt(varld, p);
    final tur = Tur(varld.timme, id, user);
    senasteTur[id] = tur;
    _meddela();
    final sprak = varld.sprak;
    final delar = <Del>[
      SpecialDel('bos'),
      SpecialDel('start'),
      TextDel('system\n${systemPrompt(varld.r, sprak)}'),
      SpecialDel('slut'),
      TextDel('\n'),
      SpecialDel('start'),
      TextDel('user\n$user'),
      SpecialDel('slut'),
      TextDel('\n'),
      SpecialDel('start'),
      TextDel('assistant\n'),
    ];
    void nyTur(String roll, String text) => delar.addAll([
      SpecialDel('start'),
      TextDel('$roll\n$text'),
      SpecialDel('slut'),
      TextDel('\n'),
      SpecialDel('start'),
      TextDel('assistant\n'),
    ]);
    var paminnelser = 0;
    for (var s = 0; s < inst.maxSteg; s++) {
      final svar = await hjarna.tank(delar, maxTokens: inst.maxTokens, temperatur: inst.temperatur);
      if (epok != _epok) return;
      tur.sekunder += svar.sekunder;
      tur.lastaTokens += svar.lastaTokens;
      tur.nyaTokens += svar.nyaTokens;
      modellSekunder += svar.sekunder;
      modellTokens += svar.nyaTokens;
      tur.steg.add(TurSteg(StegTyp.modell, svar.text.trim()));
      delar.addAll([TokenDel(svar.ids), SpecialDel('slut'), TextDel('\n')]);
      final anrop = tolkaAnrop(svar.text, sprak);
      if (anrop.isEmpty) {
        if (paminnelser >= 1) break;
        paminnelser++;
        tur.steg.add(TurSteg(StegTyp.paminnelse, paminnelse(sprak)));
        nyTur('user', paminnelse(sprak));
        _meddela();
        continue;
      }
      final resultat = <Map<String, Object?>>[];
      var klar = false;
      for (final a in anrop) {
        final r = varld.utfor(id, a.namn, a.arg);
        tur.steg.add(TurSteg(StegTyp.anrop, a.toString()));
        tur.steg.add(TurSteg(r.ok ? StegTyp.resultat : StegTyp.stoppat, jsonEncode(r.svar)));
        resultat.add({'tool': a.namn, 'result': r.svar});
        if (r.ok && r.handling) {
          klar = true;
          break;
        }
      }
      _meddela();
      if (klar) break;
      nyTur('tool', jsonEncode(resultat));
    }
    varld.slutaTur(id);
    tur.klar = true;
    turer.add(tur);
    if (turer.length > 300) turer.removeAt(0);
    tankerNu = null;
    _upptagen = false;
  }
}
