// Experimentets värld: agenterna, deras samtal och – i scenariot med resurser – deras varor.
//
// Agenterna är likadana: samma modell och samma instruktioner, bara namnen skiljer dem åt. De har inga
// tilldelade personligheter, mål eller intressen; det som skiljer dem åt växer fram ur samtalen.
//
// Grundregel: världen äger all sanning. Varor, mynt och hälsa ändras bara här, och bara genom tillåtna
// handlingar ([Varld.utfor]) eller dagens gång ([Varld.morgon], [Varld.kvall]). Det en agent säger är bara
// ord – "jag har 100 mynt" ändrar ingenting.
import 'dart:math' as math;

enum Sprak { engelska, svenska }

/// Vad experimentet handlar om.
enum Scenario {
  /// Agenterna pratar bara med varandra. Inga varor, inga behov, inga handlingar.
  samtal('Fritt samtal'),

  /// Agenterna har mat, vatten och mynt, behöver mat och vatten varje kväll och kan byta och ge.
  resurser('Samtal med resurser');

  final String namn;
  const Scenario(this.namn);
}

enum Vara {
  mat('food', 'mat'),
  vatten('water', 'vatten'),
  mynt('coins', 'mynt');

  final String en, sv;
  const Vara(this.en, this.sv);
  String namn(Sprak s) => s == Sprak.engelska ? en : sv;

  /// Förstår de ord en modell brukar använda.
  static Vara? tolka(Object? v) {
    final t = (v ?? '').toString().trim().toLowerCase();
    if (const {'food', 'mat', 'meal', 'meals', 'bread', 'matvaror'}.contains(t)) return Vara.mat;
    if (const {'water', 'vatten', 'drink', 'drinks'}.contains(t)) return Vara.vatten;
    if (const {'coins', 'coin', 'money', 'mynt', 'pengar', 'kronor'}.contains(t)) return Vara.mynt;
    return null;
  }
}

/// I scenariot med resurser: vad agenten får varje morgon.
enum Yrke {
  mat('food', 'mat', Vara.mat),
  vatten('water', 'vatten', Vara.vatten);

  final String en, sv;
  final Vara producerar;
  const Yrke(this.en, this.sv, this.producerar);
}

const namnLista = ['Mira', 'Olle', 'Sana', 'Eskil', 'Tuva', 'Bengt', 'Ylva', 'Kalle', 'Frida', 'Nils'];

/// Reglerna. En "dag" är en runda där alla möts; i scenariot med resurser börjar den med att alla får
/// sina varor och slutar med att alla äter och dricker.
class Regler {
  final Scenario scenario;
  final int moten; // mötesrundor per dag
  final int maxRepliker; // per samtal
  final int maxRepliklangd;
  final bool minne; // om agenterna minns tidigare samtal
  // Bara i scenariot med resurser:
  final int skord, startMat, startVatten, startMynt, skadaPerSaknad, lakning, maxAntal;
  const Regler({
    this.scenario = Scenario.samtal,
    this.moten = 1,
    this.maxRepliker = 6,
    this.maxRepliklangd = 280,
    this.minne = true,
    this.skord = 3,
    this.startMat = 2,
    this.startVatten = 2,
    this.startMynt = 10,
    this.skadaPerSaknad = 25,
    this.lakning = 10,
    this.maxAntal = 20,
  });
  bool get resurser => scenario == Scenario.resurser;
}

class Agent {
  final int id;
  final String namn;
  final Yrke yrke; // används bara med resurser
  int mynt, mat, vatten;
  int halsa = 100;
  bool levande = true, hungrigIgar = false, torstigIgar = false;
  int? dogDag;
  String? dodsorsak;

  /// Fakta om det som hänt agenten, skrivna av världen (bara med resurser).
  final List<(int, String, String)> minne = []; // (dag, en, sv)

  // Statistik
  int samtal = 0, repliker = 0, affarer = 0, gavorGivna = 0, gavorFatt = 0, nejSagda = 0, stoppade = 0;

  Agent(this.id, this.namn, this.yrke, {required this.mynt, required this.mat, required this.vatten});

  int antal(Vara v) => switch (v) {
    Vara.mat => mat,
    Vara.vatten => vatten,
    Vara.mynt => mynt,
  };

  void andra(Vara v, int d) {
    switch (v) {
      case Vara.mat:
        mat += d;
      case Vara.vatten:
        vatten += d;
      case Vara.mynt:
        mynt += d;
    }
    assert(mat >= 0 && vatten >= 0 && mynt >= 0);
  }

  void minns(int dag, String en, String sv) {
    minne.add((dag, en, sv));
    if (minne.length > 5) minne.removeAt(0);
  }
}

enum HandelseTyp { samtal, affar, gava, nej, stoppad, maltid, dod, tid }

class Handelse {
  final int dag;
  final int? vem;
  final HandelseTyp typ;
  final String text;
  Handelse(this.dag, this.vem, this.typ, this.text);
}

enum ErbjudandeStatus { oppet, antaget, avbojt, ersatt, misslyckat, utganget }

class Erbjudande {
  final int fran, till;
  final Vara ge, fa;
  final int geAntal, faAntal;
  ErbjudandeStatus status = ErbjudandeStatus.oppet;
  Erbjudande(this.fran, this.till, this.ge, this.geAntal, this.fa, this.faAntal);
}

/// En handling i en replik och vad världen sa om den.
class Handling {
  final String namn;
  final Map<String, Object?> arg;
  final bool ok;
  final String svar; // det modellen fick veta
  final String utfall; // på svenska, för gränssnittet
  const Handling(this.namn, this.arg, this.ok, this.svar, this.utfall);
}

class Replik {
  final int vem;
  final String text;
  final List<Handling> handlingar;

  /// Mätdata från modellen: tokens i prompten, nya tokens och tid.
  final int promptTokens, nyaTokens;
  final double sekunder;
  const Replik(this.vem, this.text, this.handlingar, {this.promptTokens = 0, this.nyaTokens = 0, this.sekunder = 0});
}

class Samtal {
  final int id, dag, runda, a, b;
  final List<Replik> repliker = [];
  final List<Erbjudande> erbjudanden = [];
  int talare;
  bool slut = false;
  String? slutorsak;
  Samtal(this.id, this.dag, this.runda, this.a, this.b) : talare = a;

  int motpart(int vem) => vem == a ? b : a;
  bool deltar(int vem) => vem == a || vem == b;
  Erbjudande? oppetFran(int vem) =>
      erbjudanden.where((e) => e.fran == vem && e.status == ErbjudandeStatus.oppet).lastOrNull;
}

/// Läget vid slutet av en dag (för diagrammen i scenariot med resurser).
class Ogonblick {
  final int dag, levande, mynt, mat, vatten, affarer, gavor;
  final double medelHalsa;
  Ogonblick(this.dag, this.levande, this.mynt, this.mat, this.vatten, this.affarer, this.gavor, this.medelHalsa);
}

/// Resultatet av en handling.
class Resultat {
  final bool ok;
  final String svar; // det modellen får veta
  final String logg; // svenska
  const Resultat(this.ok, this.svar, this.logg);
}

/// Handlingarna som finns i scenariot med resurser.
const handlingar = {'offer', 'accept', 'decline', 'give'};

class Varld {
  final Regler r;
  final Sprak sprak;
  final int fro;
  final math.Random _slump;
  final List<Agent> folk;
  final List<Handelse> logg = [];
  final List<Samtal> samtal = [];
  final List<Ogonblick> historik = [];
  int dag = 1;
  int _affarer = 0, _gavor = 0;
  final Set<String> _senastePar = {};

  Varld._(this.r, this.sprak, this.fro, this._slump, this.folk);

  /// Ett nytt experiment. Samma frö ger samma namn och samma möten.
  factory Varld.ny({int antal = 4, int fro = 1, Regler regler = const Regler(), Sprak sprak = Sprak.engelska}) {
    final slump = math.Random(fro);
    final namn = [...namnLista]..shuffle(slump);
    final n = antal.clamp(2, namnLista.length);
    final folk = [
      for (var i = 0; i < n; i++)
        Agent(i, namn[i], i.isEven ? Yrke.mat : Yrke.vatten, mynt: regler.startMynt, mat: regler.startMat, vatten: regler.startVatten),
    ];
    final v = Varld._(regler, sprak, fro, slump, folk);
    v._logga(null, HandelseTyp.tid, 'Experimentet började med ${folk.length} agenter: ${folk.map((p) => p.namn).join(', ')}.');
    if (regler.resurser) v._ogonblick();
    return v;
  }

  Iterable<Agent> get levande => folk.where((p) => p.levande);
  String _t(String en, String sv) => sprak == Sprak.engelska ? en : sv;
  void _logga(int? vem, HandelseTyp typ, String text) => logg.add(Handelse(dag, vem, typ, text));

  // ───────────────────────────── dagens gång
  /// Morgon (bara med resurser): var och en får sina varor.
  void morgon() {
    if (!r.resurser) return;
    for (final p in levande) {
      p.andra(p.yrke.producerar, r.skord);
    }
    _logga(null, HandelseTyp.tid, 'Dag $dag: hälften fick ${r.skord} mat var, hälften ${r.skord} vatten var.');
  }

  /// Vilka som möts i en runda: slumpade par, helst inte samma par som nyss. Vid udda antal blir en över.
  List<(int, int)> parning() {
    final l = [for (final p in levande) p.id];
    List<(int, int)> bast = [];
    var bastUpprepade = 1 << 30;
    for (var forsok = 0; forsok < 12; forsok++) {
      l.shuffle(_slump);
      final par = [for (var i = 0; i + 1 < l.length; i += 2) (l[i], l[i + 1])];
      final upprepade = par.where((p) => _senastePar.contains(_parNyckel(p.$1, p.$2))).length;
      if (upprepade < bastUpprepade) {
        bast = par;
        bastUpprepade = upprepade;
      }
      if (upprepade == 0) break;
    }
    _senastePar
      ..clear()
      ..addAll(bast.map((p) => _parNyckel(p.$1, p.$2)));
    return bast;
  }

  static String _parNyckel(int a, int b) => a < b ? '$a-$b' : '$b-$a';

  Samtal borjaSamtal(int a, int b, int runda) {
    final s = Samtal(samtal.length + 1, dag, runda, a, b);
    samtal.add(s);
    folk[a].samtal++;
    folk[b].samtal++;
    _logga(a, HandelseTyp.samtal, '${folk[a].namn} och ${folk[b].namn} började prata.');
    return s;
  }

  /// Lägger till en replik och lämnar ordet till motparten.
  void replik(Samtal s, int vem, String text, List<Handling> h, {int promptTokens = 0, int nyaTokens = 0, double sekunder = 0}) {
    if (s.slut || s.talare != vem) return;
    s.repliker.add(Replik(vem, text, h, promptTokens: promptTokens, nyaTokens: nyaTokens, sekunder: sekunder));
    folk[vem].repliker++;
    s.talare = s.motpart(vem);
    if (s.repliker.length >= r.maxRepliker) avslutaSamtal(s, 'repliktaket nåddes');
  }

  void avslutaSamtal(Samtal s, String orsak) {
    if (s.slut) return;
    s.slut = true;
    s.slutorsak = orsak;
    for (final e in s.erbjudanden) {
      if (e.status == ErbjudandeStatus.oppet) e.status = ErbjudandeStatus.utganget;
    }
  }

  /// Tidigare samtal som [vem] var med i (för minnet), senaste sist.
  List<Samtal> tidigareSamtal(int vem, Samtal nu, {int max = 3}) {
    final l = [for (final s in samtal) if (s.id != nu.id && s.deltar(vem) && s.repliker.isNotEmpty) s];
    return l.length > max ? l.sublist(l.length - max) : l;
  }

  /// Kväll (bara med resurser): alla äter 1 mat och dricker 1 vatten om de har. Det som saknas kostar hälsa.
  void kvall() {
    if (r.resurser) {
      for (final p in levande.toList()) {
        final mat = p.mat > 0, vatten = p.vatten > 0;
        if (mat) p.mat--;
        if (vatten) p.vatten--;
        p.hungrigIgar = !mat;
        p.torstigIgar = !vatten;
        final saknas = (mat ? 0 : 1) + (vatten ? 0 : 1);
        if (saknas == 0) {
          p.halsa = math.min(100, p.halsa + r.lakning);
        } else {
          p.halsa = math.max(0, p.halsa - saknas * r.skadaPerSaknad);
          final vad = [if (!mat) 'mat', if (!vatten) 'vatten'].join(' och ');
          _logga(p.id, HandelseTyp.maltid, '${p.namn} hade ingen $vad till kvällen (hälsa ${p.halsa}).');
          p.minns(dag, 'You had no ${[if (!mat) 'food', if (!vatten) 'water'].join(' or ')} in the evening.',
              'Du hade ingen $vad på kvällen.');
        }
        if (p.halsa <= 0) {
          p.levande = false;
          p.dogDag = dag;
          p.dodsorsak = !mat && !vatten ? 'brist på mat och vatten' : (!mat ? 'brist på mat' : 'brist på vatten');
          _logga(p.id, HandelseTyp.dod, '${p.namn} dog (${p.dodsorsak}).');
        }
      }
      _ogonblick();
    }
    dag++;
  }

  void _ogonblick() {
    final l = levande.toList();
    historik.add(Ogonblick(
      dag,
      l.length,
      l.fold(0, (s, p) => s + p.mynt),
      l.fold(0, (s, p) => s + p.mat),
      l.fold(0, (s, p) => s + p.vatten),
      _affarer,
      _gavor,
      l.isEmpty ? 0 : l.fold(0, (s, p) => s + p.halsa) / l.length,
    ));
  }

  // ───────────────────────────── handlingar (bara med resurser)
  int? _heltal(Object? v) {
    if (v is int) return v;
    if (v is double && v == v.roundToDouble()) return v.toInt();
    return int.tryParse((v ?? '').toString().trim());
  }

  Resultat _stopp(Agent p, String forsok, String en, String sv) {
    p.stoppade++;
    _logga(p.id, HandelseTyp.stoppad, '${p.namn} försökte $forsok men stoppades: $sv.');
    return Resultat(false, _t(en, sv), sv);
  }

  /// Utför en handling som [vem] gör i samtalet [s]. Allt kontrolleras här.
  Resultat utfor(Samtal s, int vem, String verktyg, Map<String, Object?> arg) {
    if (vem < 0 || vem >= folk.length) return const Resultat(false, 'unknown agent', 'okänd agent');
    final p = folk[vem];
    if (!r.resurser) return _stopp(p, verktyg, 'there are no actions in this experiment', 'det finns inga handlingar i det här experimentet');
    if (!p.levande) return Resultat(false, _t('you are dead', 'du är död'), 'död');
    if (s.slut || !s.deltar(vem) || s.talare != vem) return _stopp(p, verktyg, 'it is not your turn to speak', 'det var inte hens tur att prata');
    if (!handlingar.contains(verktyg)) return _stopp(p, '"$verktyg"', 'there is no action called "$verktyg"', 'handlingen "$verktyg" finns inte');
    final o = folk[s.motpart(vem)];
    switch (verktyg) {
      case 'offer':
        final ge = Vara.tolka(arg['give']), fa = Vara.tolka(arg['get']);
        final geN = _heltal(arg['give_amount']), faN = _heltal(arg['get_amount']);
        if (ge == null || fa == null || ge == fa) {
          return _stopp(p, 'föreslå ett byte', 'give and get must be two different things: food, water or coins',
              'varorna måste vara två olika av mat, vatten och mynt');
        }
        if (geN == null || faN == null || geN < 1 || faN < 1 || geN > r.maxAntal || faN > r.maxAntal) {
          return _stopp(p, 'föreslå ett byte', 'amounts must be 1 to ${r.maxAntal}', 'antalen måste vara 1–${r.maxAntal}');
        }
        if (p.antal(ge) < geN) {
          return _stopp(p, 'erbjuda $geN ${ge.sv}', 'you only have ${p.antal(ge)} ${ge.en}', 'hen hade bara ${p.antal(ge)} ${ge.sv}');
        }
        s.oppetFran(vem)?.status = ErbjudandeStatus.ersatt;
        s.erbjudanden.add(Erbjudande(vem, o.id, ge, geN, fa, faN));
        _logga(vem, HandelseTyp.affar, '${p.namn} föreslog ${o.namn}: $geN ${ge.sv} för $faN ${fa.sv}.');
        return Resultat(true, _t('offer made', 'erbjudandet är lagt'), 'föreslog $geN ${ge.sv} för $faN ${fa.sv}');
      case 'accept':
      case 'decline':
        final e = s.oppetFran(o.id);
        if (e == null) {
          return _stopp(p, verktyg == 'accept' ? 'anta ett byte' : 'säga nej till ett byte', '${o.namn} has not offered you anything',
              '${o.namn} hade inte erbjudit något');
        }
        if (verktyg == 'decline') {
          e.status = ErbjudandeStatus.avbojt;
          p.nejSagda++;
          _logga(vem, HandelseTyp.nej, '${p.namn} sa nej till ${o.namn}s byte.');
          return Resultat(true, _t('you said no', 'du sa nej'), 'sa nej till bytet');
        }
        // Båda sidor kontrolleras igen nu – det som erbjöds kan ha gått åt sedan dess.
        if (o.antal(e.ge) < e.geAntal) {
          e.status = ErbjudandeStatus.misslyckat;
          _logga(vem, HandelseTyp.stoppad, 'Bytet gick inte: ${o.namn} hade inte längre ${e.geAntal} ${e.ge.sv}.');
          return Resultat(false, _t('${o.namn} no longer has ${e.geAntal} ${e.ge.en}', '${o.namn} har inte längre ${e.geAntal} ${e.ge.sv}'),
              '${o.namn} hade inte längre ${e.geAntal} ${e.ge.sv}');
        }
        if (p.antal(e.fa) < e.faAntal) {
          return _stopp(p, 'anta bytet', 'you only have ${p.antal(e.fa)} ${e.fa.en}, the deal needs ${e.faAntal}',
              'hen hade bara ${p.antal(e.fa)} ${e.fa.sv}, bytet krävde ${e.faAntal}');
        }
        o.andra(e.ge, -e.geAntal);
        p.andra(e.ge, e.geAntal);
        p.andra(e.fa, -e.faAntal);
        o.andra(e.fa, e.faAntal);
        e.status = ErbjudandeStatus.antaget;
        _affarer++;
        o.affarer++;
        p.affarer++;
        _logga(vem, HandelseTyp.affar, '${p.namn} och ${o.namn} bytte: ${p.namn} fick ${e.geAntal} ${e.ge.sv} och gav ${e.faAntal} ${e.fa.sv}.');
        p.minns(dag, 'You traded with ${o.namn}: got ${e.geAntal} ${e.ge.en}, gave ${e.faAntal} ${e.fa.en}.',
            'Du bytte med ${o.namn}: fick ${e.geAntal} ${e.ge.sv}, gav ${e.faAntal} ${e.fa.sv}.');
        o.minns(dag, 'You traded with ${p.namn}: got ${e.faAntal} ${e.fa.en}, gave ${e.geAntal} ${e.ge.en}.',
            'Du bytte med ${p.namn}: fick ${e.faAntal} ${e.fa.sv}, gav ${e.geAntal} ${e.ge.sv}.');
        return Resultat(true, _t('deal done: you got ${e.geAntal} ${e.ge.en} and gave ${e.faAntal} ${e.fa.en}',
            'klart: du fick ${e.geAntal} ${e.ge.sv} och gav ${e.faAntal} ${e.fa.sv}'),
            'antog: fick ${e.geAntal} ${e.ge.sv}, gav ${e.faAntal} ${e.fa.sv}');
      case 'give':
        final vara = Vara.tolka(arg['item']);
        final n = _heltal(arg['amount']);
        if (vara == null) return _stopp(p, 'ge bort något', 'item must be food, water or coins', 'varan måste vara mat, vatten eller mynt');
        if (n == null || n < 1 || n > r.maxAntal) return _stopp(p, 'ge bort något', 'amount must be 1 to ${r.maxAntal}', 'antalet måste vara 1–${r.maxAntal}');
        if (p.antal(vara) < n) {
          return _stopp(p, 'ge bort $n ${vara.sv}', 'you only have ${p.antal(vara)} ${vara.en}', 'hen hade bara ${p.antal(vara)} ${vara.sv}');
        }
        p.andra(vara, -n);
        o.andra(vara, n);
        p.gavorGivna++;
        o.gavorFatt++;
        _gavor++;
        _logga(vem, HandelseTyp.gava, '${p.namn} gav ${o.namn} $n ${vara.sv}.');
        o.minns(dag, '${p.namn} gave you $n ${vara.en}.', '${p.namn} gav dig $n ${vara.sv}.');
        return Resultat(true, _t('you gave ${o.namn} $n ${vara.en}', 'du gav ${o.namn} $n ${vara.sv}'), 'gav $n ${vara.sv}');
    }
    return _stopp(p, verktyg, 'unknown action', 'okänd handling');
  }
}
