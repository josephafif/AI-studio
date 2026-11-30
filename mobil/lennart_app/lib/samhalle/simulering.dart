// Simuleringen: dagens gång (morgon, mötesrundor, kväll) och invånarnas repliker.
//
// Ett steg är en replik (eller en övergång mellan dagens delar). Inför varje replik får talaren sin egen
// prompt – vem den är, vad den har och tycker, vad den minns och samtalet hittills – och svarar med ord och
// ibland en handling. Handlingarna skickas till [Varld], som avgör vad som faktiskt händer.
import 'dart:async';

import 'analys.dart';
import 'prompt.dart';
import 'varld.dart';

/// En del av prompten: text, ett specialtecken eller färdiga token-id:n.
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
  final String s; // bos, start (<|im_start|>), slut (<|im_end|>), tomtanke (<think></think> om modellen resonerar)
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
  /// [minstText]: så många tokens måste vara vanliga ord innan svaret får innehålla en handling.
  /// [upprepa]: text som modellen inte ska härma (de senaste replikerna).
  /// [stopp]: sluta när svaret innehåller någon av texterna.
  /// [fro]: frö för slumpen i just det här svaret (samma frö och prompt ger samma svar).
  /// [val]: svaret måste bli exakt en av texterna (modellen väljer bland dem). Med [neutral] väljs första
  /// steget efter skillnaden mot samma prompt med en neutral replik (kalibrering mot modellens förkärlek).
  Future<HjarnSvar> tank(List<Del> prompt,
      {required int maxTokens,
      required double temperatur,
      int minstText = 0,
      String? upprepa,
      List<String> stopp = const [],
      List<String>? val,
      List<Del>? neutral,
      String? skona,
      int? fro});
  void avbryt() {}
}

/// En replik sedd inifrån: exakt vad talaren fick se och vad modellen svarade (för vyn Hjärna).
class Tanke {
  final int dag, samtal, vem;
  final String system;
  final List<(String, String)> meddelanden; // (roll, text)
  String svar = '';
  List<Handling> handlingar = const [];
  double sekunder = 0;
  int lastaTokens = 0, nyaTokens = 0;
  bool klar = false;
  Tanke(this.dag, this.samtal, this.vem, this.system, this.meddelanden);
}

class Installningar {
  final int antal, fro, maxTokens, repliker, moten;
  final double temperatur;
  final Sprak sprak;
  final Scenario scenario;
  final bool minne;
  const Installningar({
    this.antal = 4,
    this.fro = 1,
    this.maxTokens = 70,
    this.repliker = 6,
    this.moten = 1,
    this.temperatur = 0.8,
    this.sprak = Sprak.engelska,
    this.scenario = Scenario.samtal,
    this.minne = true,
  });
  Installningar copyWith({
    int? antal,
    int? fro,
    int? maxTokens,
    int? repliker,
    int? moten,
    double? temperatur,
    Sprak? sprak,
    Scenario? scenario,
    bool? minne,
  }) => Installningar(
    antal: antal ?? this.antal,
    fro: fro ?? this.fro,
    maxTokens: maxTokens ?? this.maxTokens,
    repliker: repliker ?? this.repliker,
    moten: moten ?? this.moten,
    temperatur: temperatur ?? this.temperatur,
    sprak: sprak ?? this.sprak,
    scenario: scenario ?? this.scenario,
    minne: minne ?? this.minne,
  );

  Regler get regler => Regler(scenario: scenario, moten: moten, maxRepliker: repliker, minne: minne);

  Map<String, Object?> get json => {
    'agenter': antal,
    'fro': fro,
    'scenario': scenario.name,
    'sprak': sprak.name,
    'temperatur': temperatur,
    'max_tokens_per_replik': maxTokens,
    'repliker_per_samtal': repliker,
    'motesrundor_per_dag': moten,
    'minne': minne,
  };
}

enum Fas { morgon, moten, kvall }

class Simulering {
  final Hjarna hjarna;
  Installningar inst;
  late Varld varld;
  final _andringar = StreamController<void>.broadcast();
  final List<Tanke> tankar = [];
  final Map<int, Tanke> senasteTanke = {};
  Fas fas = Fas.morgon;
  int runda = 0;
  List<(int, int)> _ko = [];
  Samtal? aktivt;
  bool _kor = false, _upptagen = false;
  int _epok = 0;
  int? talarNu;
  String? fel;
  double modellSekunder = 0;
  int modellRepliker = 0;

  Simulering(this.hjarna, {this.inst = const Installningar()}) {
    varld = Varld.ny(antal: inst.antal, fro: inst.fro, sprak: inst.sprak, regler: inst.regler);
  }

  Stream<void> get andringar => _andringar.stream;
  bool get kor => _kor;
  bool get upptagen => _upptagen;
  void _meddela() {
    if (!_andringar.isClosed) _andringar.add(null);
  }

  /// Vad som pågår, i ord.
  String get lage {
    final v = varld;
    if (v.levande.isEmpty) return 'Alla har dött';
    final s = aktivt;
    if (s != null && !s.slut) {
      final vem = talarNu ?? s.talare;
      return '${v.folk[vem].namn} ${talarNu != null ? 'pratar' : 'ska prata'} med ${v.folk[s.motpart(vem)].namn}';
    }
    if (!v.r.resurser) return 'Runda ${v.dag}';
    return switch (fas) {
      Fas.morgon => 'Morgon',
      Fas.moten => 'Mötesrunda ${runda + 1}',
      Fas.kvall => 'Kväll',
    };
  }

  /// Kör steg efter steg tills den pausas eller alla har dött.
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
      await _nasta();
      if (varld.levande.isEmpty) _kor = false;
      await Future<void>.delayed(Duration.zero); // låt gränssnittet rita
    }
    _meddela();
  }

  /// Pausar efter den replik som pågår.
  void pausa() {
    _kor = false;
    _meddela();
  }

  /// Ett enda steg (när simuleringen är pausad).
  Future<void> steg() async {
    if (_kor || _upptagen) return;
    await _nasta();
  }

  void aterstall([Installningar? ny]) {
    _kor = false;
    _epok++;
    if (_upptagen) hjarna.avbryt();
    inst = ny ?? inst;
    varld = Varld.ny(antal: inst.antal, fro: inst.fro, sprak: inst.sprak, regler: inst.regler);
    tankar.clear();
    senasteTanke.clear();
    fas = Fas.morgon;
    runda = 0;
    _ko = [];
    aktivt = null;
    talarNu = null;
    fel = null;
    modellSekunder = 0;
    modellRepliker = 0;
    _upptagen = false;
    _meddela();
  }

  void dispose() {
    _kor = false;
    _andringar.close();
  }

  Future<void> _nasta() async {
    if (varld.levande.isEmpty) return;
    final epok = _epok;
    switch (fas) {
      case Fas.morgon:
        varld.morgon();
        fas = Fas.moten;
        runda = 0;
        _ko = varld.parning();
      case Fas.moten:
        final s = aktivt;
        if (s != null && !s.slut) {
          _upptagen = true;
          try {
            await _replik(s, epok);
          } catch (e) {
            if (epok != _epok) return;
            fel = '$e';
            _kor = false;
          } finally {
            if (epok == _epok) {
              talarNu = null;
              _upptagen = false;
            }
          }
          if (epok != _epok) return;
        } else {
          aktivt = null;
          while (_ko.isNotEmpty && aktivt == null) {
            final (a, b) = _ko.removeAt(0);
            if (varld.folk[a].levande && varld.folk[b].levande) aktivt = varld.borjaSamtal(a, b, runda);
          }
          if (aktivt == null) {
            runda++;
            if (runda < varld.r.moten) {
              _ko = varld.parning();
            } else {
              fas = Fas.kvall;
            }
          }
        }
      case Fas.kvall:
        varld.kvall();
        fas = Fas.morgon;
    }
    _meddela();
  }

  /// Ett frö per replik, bestämt av experimentets frö, samtalet och repliken – oberoende av ordningen
  /// som något annat körts i. Samma inställningar och samma modell ger då samma samtal.
  int _fro(int samtal, int replik) => (inst.fro * 1000003 + samtal * 7919 + replik * 104729) & 0x7fffffff;

  /// Ungefärlig längd på prompten i tecken (för exporten; den exakta tokenmängden avgörs av tokeniseraren).
  static int delarLangd(List<Del> delar) => delar.fold(0, (n, d) => n + (d is TextDel ? d.t.length : 1));

  /// Hela experimentet som JSON: inställningar, agenter, alla samtal med repliker och mätdata.
  Map<String, Object?> exportera({String? modell}) => {
    'format': 'lennart-samhalle/1',
    'exporterad': DateTime.now().toIso8601String(),
    'modell': modell,
    'installningar': inst.json,
    'agenter': [
      for (final p in varld.folk)
        {
          'id': p.id,
          'namn': p.namn,
          if (varld.r.resurser) ...{
            'far_varje_morgon': p.yrke.producerar.sv,
            'mynt': p.mynt,
            'mat': p.mat,
            'vatten': p.vatten,
            'halsa': p.halsa,
            'levande': p.levande,
          },
        },
    ],
    'samtal': [
      for (final s in varld.samtal)
        {
          'id': s.id,
          'dag': s.dag,
          'runda': s.runda,
          'a': varld.folk[s.a].namn,
          'b': varld.folk[s.b].namn,
          'slut': s.slutorsak,
          'repliker': [
            for (final r in s.repliker)
              {
                'talare': varld.folk[r.vem].namn,
                'text': r.text,
                if (r.handlingar.isNotEmpty)
                  'handlingar': [
                    for (final h in r.handlingar) {'namn': h.namn, 'arg': h.arg, 'ok': h.ok, 'utfall': h.utfall},
                  ],
                'prompt_tecken': r.promptTokens,
                'nya_tokens': r.nyaTokens,
                'sekunder': double.parse(r.sekunder.toStringAsFixed(3)),
              },
          ],
        },
    ],
    if (varld.r.resurser) 'handelser': [for (final h in varld.logg) {'dag': h.dag, 'typ': h.typ.name, 'text': h.text}],
    'analys': Analys.av(varld).json,
  };

  /// Alla repliker som CSV (en rad per replik) – för kalkylblad och statistikprogram.
  String exporteraCsv() {
    String f(Object? x) {
      final t = '$x';
      return t.contains(RegExp('[",\n]')) ? '"${t.replaceAll('"', '""')}"' : t;
    }

    final b = StringBuffer('samtal,runda,replik,talare,mottagare,text,ord,prompt_tecken,nya_tokens,sekunder,handlingar\n');
    for (final s in varld.samtal) {
      for (var i = 0; i < s.repliker.length; i++) {
        final r = s.repliker[i];
        b.writeln([
          s.id,
          s.dag,
          i + 1,
          varld.folk[r.vem].namn,
          varld.folk[s.motpart(r.vem)].namn,
          r.text,
          ordenI(r.text).length,
          r.promptTokens,
          r.nyaTokens,
          r.sekunder.toStringAsFixed(3),
          r.handlingar.map((h) => '${h.ok ? '' : '!'}${h.namn}').join(' '),
        ].map(f).join(','));
      }
    }
    return b.toString();
  }

  /// Promptens delar för [vem]s nästa replik i [s].
  (List<Del>, Tanke) bygg(Samtal s, int vem) {
    final p = varld.folk[vem];
    final system = systemPrompt(varld, p, s);
    final meddelanden = <(String, String)>[];
    if (s.repliker.isEmpty) meddelanden.add(('user', oppning(varld, p, s)));
    for (var i = 0; i < s.repliker.length; i++) {
      final r = s.repliker[i];
      meddelanden.add(r.vem == vem ? ('assistant', egenReplik(r, varld)) : ('user', hor(varld, p, s, r, forsta: i == 0)));
    }
    final delar = <Del>[SpecialDel('bos'), SpecialDel('start'), TextDel('system\n$system'), SpecialDel('slut'), TextDel('\n')];
    for (final (roll, text) in meddelanden) {
      delar.addAll([SpecialDel('start'), TextDel('$roll\n$text'), SpecialDel('slut'), TextDel('\n')]);
    }
    // Resonerande modeller (Lennart 5.x) får ett tomt <think></think> – repliken ska vara tal, inte resonemang.
    delar.addAll([SpecialDel('start'), TextDel('assistant\n'), SpecialDel('tomtanke'), TextDel('"')]); // förifyllt citattecken
    return (delar, Tanke(varld.dag, s.id, vem, system, meddelanden));
  }

  Future<void> _replik(Samtal s, int epok) async {
    final vem = s.talare;
    final p = varld.folk[vem];
    talarNu = vem;
    final (delar, tanke) = bygg(s, vem);
    senasteTanke[vem] = tanke;
    _meddela();
    // Varje replik börjar med ord – annars tar den lilla modellen gärna ett verktyg i stället för att prata.
    final hittills = s.repliker.map((r) => r.text).join(' ');
    final andraNamn = [for (final x in varld.folk) if (x.id != vem) x.namn];
    // Steg 1: det personen säger. Minst några ord innan citatet får stängas.
    final fro = _fro(s.id, s.repliker.length);
    final tal = await hjarna.tank(delar,
        maxTokens: inst.maxTokens,
        temperatur: inst.temperatur,
        fro: fro,
        minstText: 8,
        upprepa: hittills.isEmpty ? null : hittills,
        skona: varld.folk.map((x) => x.namn).join(' '),
        stopp: const ['"', '”']);
    if (epok != _epok) return;
    final sagt = rensaReplik(tal.text, p.namn, andraNamn, varld.r.maxRepliklangd);
    // Steg 2: handlingen efter citatet. Den övervägs när repliken handlar om varor eller byten, eller när
    // motparten har lagt ett erbjudande – annars är det bara prat. Fortsättningen börjar med "[" och modellen
    // väljer själv bland handlingar i giltig form (none, byte, gåva, accept/decline). Valet kalibreras mot
    // samma prompt med en neutral replik, så att det är det personen sa som avgör och inte modellens
    // allmänna förkärlek för ett visst alternativ.
    final resurser = varld.r.resurser;
    final svarPa = resurser && s.oppetFran(s.motpart(vem)) != null;
    var helt = '$sagt"';
    var sekunder = tal.sekunder, lasta = tal.lastaTokens, nya = tal.nyaTokens;
    final muntligt = svarPa ? muntligtSvar(sagt) : null; // ett uttalat "Deal!" eller "No deal." gäller
    if (muntligt != null) {
      helt = '$sagt" [$muntligt]';
    } else if (resurser && (svarPa || handlarOmVaror(sagt))) {
      final fortsattning = '$sagt" [';
      final handling = await hjarna.tank([...delar, TextDel(fortsattning)],
          maxTokens: 16,
          temperatur: inst.temperatur,
          fro: fro + 1,
          val: handlingsVal(varld, s, vem),
          neutral: [...delar, TextDel('..." [')]);
      if (epok != _epok) return;
      helt = '$fortsattning${handling.text.split(']').first}]';
      sekunder += handling.sekunder;
      lasta += handling.lastaTokens;
      nya += handling.nyaTokens;
    }
    final anrop = resurser ? tolkaHandlingar(helt, varld.sprak) : const <Anrop>[];
    tanke
      ..svar = helt
      ..sekunder = sekunder
      ..lastaTokens = lasta
      ..nyaTokens = nya;
    modellSekunder += sekunder;
    modellRepliker++;
    final h = <Handling>[];
    for (final a in anrop.take(2)) {
      final r = varld.utfor(s, vem, a.namn, a.arg);
      h.add(Handling(a.namn, a.arg, r.ok, r.svar, r.logg));
    }
    final text = sagt;
    tanke
      ..handlingar = h
      ..klar = true;
    varld.replik(s, vem, text, h, promptTokens: delarLangd(delar), nyaTokens: nya, sekunder: sekunder);
    if (text.isEmpty && h.isEmpty) varld.avslutaSamtal(s, 'tystnad');
    tankar.add(tanke);
    if (tankar.length > 200) tankar.removeAt(0);
  }
}
