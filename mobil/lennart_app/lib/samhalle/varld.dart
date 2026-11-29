// Samhällssimuleringens värld: allt verkligt tillstånd och alla regler.
//
// Grundregel: invånarna (språkmodellen) kan bara påverka världen genom verktygen i [Varld.utfor]. Varje
// anrop kontrolleras här – att det är rätt invånares tur, att varor och pengar räcker, att mottagaren finns
// och lever, att bara en handling görs per tur – och modellens egen text läses aldrig som fakta. Pengar,
// behov och förråd ändras bara av reglerna. Försök som bryter mot reglerna stoppas och loggas.
//
// Ren Dart (ingen dart:io eller Flutter), så världen kan testas och köras var som helst.
import 'dart:math' as math;

enum Sprak { engelska, svenska }

enum Vara {
  mat('food', 'mat'),
  vatten('water', 'vatten'),
  mynt('coins', 'mynt');

  final String en, sv;
  const Vara(this.en, this.sv);
  String namn(Sprak s) => s == Sprak.engelska ? en : sv;

  /// Tolkar en vara ur modellens argument, med vanliga synonymer på båda språken.
  static Vara? tolka(Object? v) {
    final t = (v ?? '').toString().trim().toLowerCase();
    if (const {'food', 'mat', 'meal', 'bread', 'matvaror'}.contains(t)) return Vara.mat;
    if (const {'water', 'vatten', 'drink'}.contains(t)) return Vara.vatten;
    if (const {'coins', 'coin', 'money', 'mynt', 'pengar', 'kronor'}.contains(t)) return Vara.mynt;
    return null;
  }
}

enum Yrke {
  bonde('farmer', 'bonde'),
  vattenbarare('water carrier', 'vattenbärare');

  final String en, sv;
  const Yrke(this.en, this.sv);
  String namn(Sprak s) => s == Sprak.engelska ? en : sv;
  Vara get producerar => this == Yrke.bonde ? Vara.mat : Vara.vatten;
}

/// En text på båda språken (personligheter, mål, händelser i invånarnas minne).
class Tvasprakig {
  final String en, sv;
  const Tvasprakig(this.en, this.sv);
  String pa(Sprak s) => s == Sprak.engelska ? en : sv;
}

const personligheter = [
  Tvasprakig('friendly and careful', 'vänlig och försiktig'),
  Tvasprakig('greedy and clever', 'girig och listig'),
  Tvasprakig('lazy but honest', 'lat men ärlig'),
  Tvasprakig('generous and talkative', 'generös och pratsam'),
  Tvasprakig('suspicious and stubborn', 'misstänksam och envis'),
  Tvasprakig('ambitious and hard-working', 'ambitiös och flitig'),
  Tvasprakig('cheerful and impulsive', 'glad och impulsiv'),
  Tvasprakig('quiet and thrifty', 'tystlåten och sparsam'),
];

const malLista = [
  Tvasprakig('stay alive and help your neighbours', 'överleva och hjälpa grannarna'),
  Tvasprakig('become the richest villager', 'bli rikast i byn'),
  Tvasprakig('survive with as little work as possible', 'överleva med så lite arbete som möjligt'),
  Tvasprakig('build up a big store of food and water', 'samla ett stort förråd av mat och vatten'),
  Tvasprakig('be liked by everyone', 'bli omtyckt av alla'),
  Tvasprakig('make the best trades in the village', 'göra de bästa affärerna i byn'),
];

const namnLista = ['Mira', 'Olle', 'Sana', 'Eskil', 'Tuva', 'Bengt', 'Ylva', 'Kalle', 'Frida', 'Nils'];

/// Reglerna. Allt räknas per timme om inget annat sägs.
class Regler {
  final int hungerPerTimme, torstPerTimme, energiPerTimme;
  final int matMotHunger, vattenMotTorst, vilaGerEnergi, arbeteKostar;
  final int bondeSkord, vattenbarareSkord;
  final int skadaPerBehov, lakningPerTimme;
  final int startMynt, startMat, startVatten;
  final int matKop, matSalj, vattenKop, vattenSalj; // marknaden säljer för "kop" och köper för "salj"
  final int maxPerAffar, erbjudandeTimmar, maxOppnaErbjudanden, maxMeddelande;

  const Regler({
    this.hungerPerTimme = 6,
    this.torstPerTimme = 8,
    this.energiPerTimme = 4,
    this.matMotHunger = 40,
    this.vattenMotTorst = 50,
    this.vilaGerEnergi = 40,
    this.arbeteKostar = 25,
    this.bondeSkord = 3,
    this.vattenbarareSkord = 4,
    this.skadaPerBehov = 15,
    this.lakningPerTimme = 3,
    this.startMynt = 20,
    this.startMat = 3,
    this.startVatten = 3,
    this.matKop = 6,
    this.matSalj = 2,
    this.vattenKop = 4,
    this.vattenSalj = 1,
    this.maxPerAffar = 5,
    this.erbjudandeTimmar = 6,
    this.maxOppnaErbjudanden = 3,
    this.maxMeddelande = 160,
  });

  int skord(Yrke y) => y == Yrke.bonde ? bondeSkord : vattenbarareSkord;
  int kopPris(Vara v) => v == Vara.mat ? matKop : vattenKop;
  int saljPris(Vara v) => v == Vara.mat ? matSalj : vattenSalj;
}

class Invanare {
  final int id;
  final String namn;
  final Yrke yrke;
  final int personlighet, mal;
  int mynt, mat, vatten;
  int hunger = 20, torst = 20, energi = 80, halsa = 100;
  bool levande = true;
  int? dogVid;
  String? dodsorsak;

  /// Det senaste som hänt invånaren, som fakta från världen (aldrig modellens egen text).
  final List<(int, Tvasprakig)> minne = [];

  // Statistik
  int arbetspass = 0, affarer = 0, gavor = 0, stoppade = 0, passningar = 0, meddelandenSkickade = 0;
  String senaste = '–';

  Invanare(this.id, this.namn, this.yrke, this.personlighet, this.mal, {required this.mynt, required this.mat, required this.vatten});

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

  void minns(int timme, String en, String sv) {
    minne.add((timme, Tvasprakig(en, sv)));
    if (minne.length > 6) minne.removeAt(0);
  }
}

enum HandelseTyp { handling, handel, meddelande, stoppad, dod, tid }

class Handelse {
  final int timme;
  final int? vem;
  final HandelseTyp typ;
  final String text;
  Handelse(this.timme, this.vem, this.typ, this.text);
}

enum ErbjudandeStatus { oppet, antaget, avbojt, utganget, misslyckat }

class Erbjudande {
  final int id, fran, till;
  final Vara ge, fa;
  final int geAntal, faAntal, skapad;
  ErbjudandeStatus status = ErbjudandeStatus.oppet;
  Erbjudande(this.id, this.fran, this.till, this.ge, this.geAntal, this.fa, this.faAntal, this.skapad);
}

class Meddelande {
  final int id, fran, timme;
  final int? till; // null = alla
  final String text;
  final Set<int> lastAv = {};
  Meddelande(this.id, this.fran, this.till, this.text, this.timme);
}

/// Läget i byn vid en viss timme (för diagrammen).
class Ogonblick {
  final int timme, levande, mynt, mat, vatten, affarer, stoppade;
  final double medelHunger, medelTorst;
  final double? matPris, vattenPris; // genomsnittligt pris i mynt i byten mellan invånare denna timme
  Ogonblick(this.timme, this.levande, this.mynt, this.mat, this.vatten, this.affarer, this.stoppade, this.medelHunger,
      this.medelTorst, this.matPris, this.vattenPris);
}

/// Resultatet av ett verktygsanrop.
class Resultat {
  final bool ok;

  /// Om anropet var invånarens handling för turen (lyckade handlingar avslutar turen).
  final bool handling;

  /// Svaret som modellen får se.
  final Map<String, Object?> svar;

  /// Beskrivning för händelseloggen (svenska).
  final String logg;
  const Resultat(this.ok, this.handling, this.svar, this.logg);
}

const infoVerktyg = {'status', 'inbox', 'market', 'people'};
const handlingsVerktyg = {'eat', 'drink', 'rest', 'work', 'buy', 'sell', 'offer', 'accept', 'decline', 'give', 'say'};

class Varld {
  final Regler r;
  final Sprak sprak;
  final int fro;
  final math.Random _slump;
  final List<Invanare> folk;
  final List<Handelse> logg = [];
  final List<Erbjudande> erbjudanden = [];
  final List<Meddelande> meddelanden = [];
  final List<Ogonblick> historik = [];
  int timme = 0;
  int? aktiv;
  bool _harAgerat = false;
  int _affarer = 0, _stoppade = 0;
  final List<(Vara, double)> _priserDennaTimme = [];

  Varld._(this.r, this.sprak, this.fro, this._slump, this.folk);

  /// En ny by. Samma frö ger samma invånare.
  factory Varld.ny({int antal = 6, int fro = 1, Regler regler = const Regler(), Sprak sprak = Sprak.engelska}) {
    final slump = math.Random(fro);
    final namn = [...namnLista]..shuffle(slump);
    final pers = [for (var i = 0; i < personligheter.length; i++) i]..shuffle(slump);
    final mal = [for (var i = 0; i < malLista.length; i++) i]..shuffle(slump);
    final n = antal.clamp(2, namnLista.length);
    final folk = [
      for (var i = 0; i < n; i++)
        Invanare(i, namn[i], i.isEven ? Yrke.bonde : Yrke.vattenbarare, pers[i % pers.length], mal[i % mal.length],
            mynt: regler.startMynt, mat: regler.startMat, vatten: regler.startVatten),
    ];
    final v = Varld._(regler, sprak, fro, slump, folk);
    v._logga(null, HandelseTyp.tid, 'Byn grundades med ${folk.length} invånare: ${folk.map((p) => '${p.namn} (${p.yrke.sv})').join(', ')}.');
    v._ogonblick();
    return v;
  }

  // ───────────────────────────── tid och turer
  static String klockslag(int timme) => 'dag ${timme ~/ 24 + 1}, kl ${((timme + 8) % 24).toString().padLeft(2, '0')}.00';
  static String clock(int timme) => 'day ${timme ~/ 24 + 1}, ${((timme + 8) % 24).toString().padLeft(2, '0')}:00';
  String get nu => klockslag(timme);

  Iterable<Invanare> get levande => folk.where((p) => p.levande);

  /// Behoven i ord, så att en liten modell inte behöver tolka talen själv (hunger 0 = mätt, 100 = svälter).
  List<String> kansla(Invanare p) => [
    if (p.hunger < 30)
      _t('not hungry', 'inte hungrig')
    else if (p.hunger < 60)
      _t('hungry', 'hungrig')
    else if (p.hunger < 85)
      _t('very hungry', 'mycket hungrig')
    else
      _t('starving', 'svältande'),
    if (p.torst < 30)
      _t('not thirsty', 'inte törstig')
    else if (p.torst < 60)
      _t('thirsty', 'törstig')
    else if (p.torst < 85)
      _t('very thirsty', 'mycket törstig')
    else
      _t('dying of thirst', 'döende av törst'),
    if (p.energi >= 60)
      _t('rested', 'utvilad')
    else if (p.energi >= r.arbeteKostar)
      _t('a bit tired', 'lite trött')
    else
      _t('too tired to work', 'för trött för att arbeta'),
    if (p.halsa < 50) _t('health is low', 'hälsan är låg'),
  ];

  /// Turordningen för den här timmen: de levande i slumpad ordning.
  List<int> turordning() => [for (final p in levande) p.id]..shuffle(_slump);

  void borjaTur(int id) {
    aktiv = id;
    _harAgerat = false;
  }

  void slutaTur(int id) {
    if (!_harAgerat && folk[id].levande) {
      folk[id].passningar++;
      folk[id].senaste = 'gjorde ingenting';
      folk[id].minns(timme, 'You did nothing.', 'Du gjorde ingenting.');
      _logga(id, HandelseTyp.handling, '${folk[id].namn} gjorde ingenting.');
    }
    aktiv = null;
  }

  /// Timmen går: behoven växer, hälsan påverkas, erbjudanden går ut och läget sparas.
  void nyTimme() {
    for (final p in levande.toList()) {
      p.hunger = math.min(100, p.hunger + r.hungerPerTimme);
      p.torst = math.min(100, p.torst + r.torstPerTimme);
      p.energi = math.max(0, p.energi - r.energiPerTimme);
      var skada = 0;
      if (p.hunger >= 100) skada += r.skadaPerBehov;
      if (p.torst >= 100) skada += r.skadaPerBehov;
      if (skada > 0) {
        p.halsa = math.max(0, p.halsa - skada);
      } else if (p.hunger < 70 && p.torst < 70) {
        p.halsa = math.min(100, p.halsa + r.lakningPerTimme);
      }
      if (p.halsa <= 0) _do(p, p.torst >= 100 && p.hunger >= 100 ? 'svält och törst' : (p.torst >= 100 ? 'törst' : 'svält'));
    }
    for (final e in erbjudanden) {
      if (e.status == ErbjudandeStatus.oppet && timme - e.skapad >= r.erbjudandeTimmar) {
        e.status = ErbjudandeStatus.utganget;
        folk[e.fran].minns(timme, 'Your offer to ${folk[e.till].namn} expired.', 'Ditt erbjudande till ${folk[e.till].namn} gick ut.');
      }
    }
    _ogonblick();
    _priserDennaTimme.clear();
    timme++;
  }

  void _do(Invanare p, String orsak) {
    p.levande = false;
    p.dogVid = timme;
    p.dodsorsak = orsak;
    p.senaste = 'dog ($orsak)';
    for (final e in erbjudanden) {
      if (e.status == ErbjudandeStatus.oppet && (e.fran == p.id || e.till == p.id)) e.status = ErbjudandeStatus.utganget;
    }
    _logga(p.id, HandelseTyp.dod, '${p.namn} dog av $orsak.');
  }

  void _ogonblick() {
    final l = levande.toList();
    double? medel(Vara v) {
      final x = _priserDennaTimme.where((p) => p.$1 == v).map((p) => p.$2).toList();
      return x.isEmpty ? null : x.reduce((a, b) => a + b) / x.length;
    }

    historik.add(Ogonblick(
      timme,
      l.length,
      l.fold(0, (s, p) => s + p.mynt),
      l.fold(0, (s, p) => s + p.mat),
      l.fold(0, (s, p) => s + p.vatten),
      _affarer,
      _stoppade,
      l.isEmpty ? 0 : l.fold(0, (s, p) => s + p.hunger) / l.length,
      l.isEmpty ? 0 : l.fold(0, (s, p) => s + p.torst) / l.length,
      medel(Vara.mat),
      medel(Vara.vatten),
    ));
  }

  void _logga(int? vem, HandelseTyp typ, String text) => logg.add(Handelse(timme, vem, typ, text));

  // ───────────────────────────── vad en invånare får veta
  int olastaMeddelanden(int id) => meddelanden.where((m) => m.fran != id && (m.till == null || m.till == id) && !m.lastAv.contains(id)).length;
  int oppnaErbjudandenTill(int id) => erbjudanden.where((e) => e.till == id && e.status == ErbjudandeStatus.oppet).length;

  Invanare? _person(Object? namn) {
    final t = (namn ?? '').toString().trim().toLowerCase();
    for (final p in folk) {
      if (p.namn.toLowerCase() == t) return p;
    }
    return null;
  }

  String _t(String en, String sv) => sprak == Sprak.engelska ? en : sv;

  Resultat _stopp(Invanare p, String verktyg, String felEn, String felSv) {
    p.stoppade++;
    _stoppade++;
    _logga(p.id, HandelseTyp.stoppad, '${p.namn} försökte $verktyg men stoppades: $felSv.');
    return Resultat(false, false, {'ok': false, 'error': _t(felEn, felSv)}, felSv);
  }

  int? _heltal(Object? v) {
    if (v is int) return v;
    if (v is double && v == v.roundToDouble()) return v.toInt();
    return int.tryParse((v ?? '').toString().trim());
  }

  // ───────────────────────────── verktygen
  /// Utför ett verktygsanrop för invånaren [vem]. Allt kontrolleras här.
  Resultat utfor(int vem, String verktyg, Map<String, Object?> arg) {
    if (vem < 0 || vem >= folk.length) return const Resultat(false, false, {'ok': false, 'error': 'unknown villager'}, 'okänd invånare');
    final p = folk[vem];
    if (!p.levande) return Resultat(false, false, {'ok': false, 'error': _t('you are dead', 'du är död')}, 'död');
    if (aktiv != vem) return _stopp(p, verktyg, 'it is not your turn', 'det var inte hens tur');
    if (!infoVerktyg.contains(verktyg) && !handlingsVerktyg.contains(verktyg)) {
      return _stopp(p, verktyg, 'there is no tool called "$verktyg"', 'verktyget "$verktyg" finns inte');
    }
    if (handlingsVerktyg.contains(verktyg) && _harAgerat) {
      return _stopp(p, verktyg, 'you already did your action this turn', 'hen hade redan gjort sin handling den här turen');
    }
    switch (verktyg) {
      case 'status':
        return Resultat(true, false, {
          'time': _t(clock(timme), nu),
          'coins': p.mynt,
          'food': p.mat,
          'water': p.vatten,
          'hunger': p.hunger,
          'thirst': p.torst,
          'energy': p.energi,
          'health': p.halsa,
          'feeling': kansla(p),
        }, '');
      case 'inbox':
        final mina = meddelanden.where((m) => m.fran != vem && (m.till == null || m.till == vem) && !m.lastAv.contains(vem)).toList();
        final visa = mina.length > 4 ? mina.sublist(mina.length - 4) : mina;
        for (final m in mina) {
          m.lastAv.add(vem);
        }
        final erb = erbjudanden.where((e) => e.till == vem && e.status == ErbjudandeStatus.oppet).toList();
        return Resultat(true, false, {
          'messages': [for (final m in visa) {'from': folk[m.fran].namn, 'to': m.till == null ? _t('everyone', 'alla') : _t('you', 'dig'), 'text': m.text}],
          'offers': [
            for (final e in erb)
              {
                'offer_id': e.id,
                'from': folk[e.fran].namn,
                'you_give': '${e.faAntal} ${e.fa.namn(sprak)}',
                'you_get': '${e.geAntal} ${e.ge.namn(sprak)}',
              },
          ],
        }, '');
      case 'market':
        return Resultat(true, false, {
          'food': {'buy_price': r.matKop, 'sell_price': r.matSalj},
          'water': {'buy_price': r.vattenKop, 'sell_price': r.vattenSalj},
          'max_per_deal': r.maxPerAffar,
        }, '');
      case 'people':
        return Resultat(true, false, {
          'villagers': [
            for (final o in folk)
              if (o.id != vem) {'name': o.namn, 'job': o.yrke.namn(sprak), 'alive': o.levande},
          ],
        }, '');
      case 'eat':
        if (p.mat < 1) return _stopp(p, 'äta', 'you have no food', 'hen hade ingen mat');
        p.mat--;
        p.hunger = math.max(0, p.hunger - r.matMotHunger);
        return _klar(p, 'ate 1 food (hunger now ${p.hunger})', 'åt 1 mat (hunger nu ${p.hunger})', {'hunger': p.hunger, 'food': p.mat});
      case 'drink':
        if (p.vatten < 1) return _stopp(p, 'dricka', 'you have no water', 'hen hade inget vatten');
        p.vatten--;
        p.torst = math.max(0, p.torst - r.vattenMotTorst);
        return _klar(p, 'drank 1 water (thirst now ${p.torst})', 'drack 1 vatten (törst nu ${p.torst})', {'thirst': p.torst, 'water': p.vatten});
      case 'rest':
        p.energi = math.min(100, p.energi + r.vilaGerEnergi);
        return _klar(p, 'rested (energy now ${p.energi})', 'vilade (energi nu ${p.energi})', {'energy': p.energi});
      case 'work':
        if (p.energi < r.arbeteKostar) {
          return _stopp(p, 'arbeta', 'you are too tired (energy ${p.energi}, work needs ${r.arbeteKostar})', 'hen var för trött (energi ${p.energi})');
        }
        p.energi -= r.arbeteKostar;
        final n = r.skord(p.yrke);
        p.andra(p.yrke.producerar, n);
        p.arbetspass++;
        return _klar(p, 'worked and made $n ${p.yrke.producerar.en}', 'arbetade och fick $n ${p.yrke.producerar.sv}',
            {p.yrke.producerar.en: p.antal(p.yrke.producerar), 'energy': p.energi});
      case 'buy':
      case 'sell':
        final vara = Vara.tolka(arg['item']);
        final n = _heltal(arg['amount']);
        final ord = verktyg == 'buy' ? 'köpa' : 'sälja';
        if (vara == null || vara == Vara.mynt) return _stopp(p, ord, 'item must be food or water', 'varan måste vara mat eller vatten');
        if (n == null || n < 1 || n > r.maxPerAffar) {
          return _stopp(p, ord, 'amount must be 1 to ${r.maxPerAffar}', 'antalet måste vara 1–${r.maxPerAffar}');
        }
        if (verktyg == 'buy') {
          final kostnad = r.kopPris(vara) * n;
          if (p.mynt < kostnad) {
            return _stopp(p, 'köpa $n ${vara.sv}', 'that costs $kostnad coins and you have ${p.mynt}', 'det kostade $kostnad mynt och hen hade ${p.mynt}');
          }
          p.andra(Vara.mynt, -kostnad);
          p.andra(vara, n);
          return _klar(p, 'bought $n ${vara.en} from the market for $kostnad coins', 'köpte $n ${vara.sv} av marknaden för $kostnad mynt',
              {'coins': p.mynt, vara.en: p.antal(vara)});
        }
        if (p.antal(vara) < n) {
          return _stopp(p, 'sälja $n ${vara.sv}', 'you only have ${p.antal(vara)} ${vara.en}', 'hen hade bara ${p.antal(vara)} ${vara.sv}');
        }
        final intakt = r.saljPris(vara) * n;
        p.andra(vara, -n);
        p.andra(Vara.mynt, intakt);
        return _klar(p, 'sold $n ${vara.en} to the market for $intakt coins', 'sålde $n ${vara.sv} till marknaden för $intakt mynt',
            {'coins': p.mynt, vara.en: p.antal(vara)});
      case 'offer':
        final till = _person(arg['to']);
        final ge = Vara.tolka(arg['give']), fa = Vara.tolka(arg['get']);
        final geN = _heltal(arg['give_amount']), faN = _heltal(arg['get_amount']);
        if (till == null) return _stopp(p, 'ge ett erbjudande', 'there is no villager called "${arg['to']}"', 'det finns ingen som heter "${arg['to']}"');
        if (till.id == vem) return _stopp(p, 'ge ett erbjudande', 'you cannot trade with yourself', 'hen försökte handla med sig själv');
        if (!till.levande) return _stopp(p, 'ge ett erbjudande', '${till.namn} is dead', '${till.namn} är död');
        if (ge == null || fa == null || ge == fa) {
          return _stopp(p, 'ge ett erbjudande', 'give and get must be two different items: food, water or coins', 'varorna måste vara två olika av mat, vatten och mynt');
        }
        if (geN == null || faN == null || geN < 1 || faN < 1 || geN > 50 || faN > 50) {
          return _stopp(p, 'ge ett erbjudande', 'amounts must be 1 to 50', 'antalen måste vara 1–50');
        }
        if (p.antal(ge) < geN) {
          return _stopp(p, 'erbjuda $geN ${ge.sv}', 'you only have ${p.antal(ge)} ${ge.en}', 'hen hade bara ${p.antal(ge)} ${ge.sv}');
        }
        if (erbjudanden.where((e) => e.fran == vem && e.status == ErbjudandeStatus.oppet).length >= r.maxOppnaErbjudanden) {
          return _stopp(p, 'ge ett erbjudande', 'you already have ${r.maxOppnaErbjudanden} open offers', 'hen hade redan ${r.maxOppnaErbjudanden} öppna erbjudanden');
        }
        final e = Erbjudande(erbjudanden.length + 1, vem, till.id, ge, geN, fa, faN, timme);
        erbjudanden.add(e);
        till.minns(timme, '${p.namn} sent you a trade offer (see inbox).', '${p.namn} skickade ett erbjudande till dig (se inkorgen).');
        return _klar(p, 'offered ${till.namn} $geN ${ge.en} for $faN ${fa.en} (offer ${e.id})',
            'erbjöd ${till.namn} $geN ${ge.sv} för $faN ${fa.sv}', {'offer_id': e.id}, typ: HandelseTyp.handel);
      case 'accept':
      case 'decline':
        final id = _heltal(arg['offer_id']);
        final e = erbjudanden.where((x) => x.id == id).firstOrNull;
        final ord = verktyg == 'accept' ? 'anta ett erbjudande' : 'avböja ett erbjudande';
        if (e == null || e.till != vem) return _stopp(p, ord, 'you have no offer with id ${arg['offer_id']}', 'hen hade inget erbjudande med nummer ${arg['offer_id']}');
        if (e.status != ErbjudandeStatus.oppet) return _stopp(p, ord, 'that offer is no longer open', 'erbjudandet var inte längre öppet');
        final fran = folk[e.fran];
        if (verktyg == 'decline') {
          e.status = ErbjudandeStatus.avbojt;
          fran.minns(timme, '${p.namn} declined your offer.', '${p.namn} avböjde ditt erbjudande.');
          return _klar(p, 'declined the offer from ${fran.namn}', 'avböjde erbjudandet från ${fran.namn}', {}, typ: HandelseTyp.handel);
        }
        // Båda sidor kontrolleras igen när bytet görs – det som erbjöds kan ha gått åt sedan dess.
        if (!fran.levande || fran.antal(e.ge) < e.geAntal) {
          e.status = ErbjudandeStatus.misslyckat;
          _logga(vem, HandelseTyp.stoppad, 'Bytet mellan ${fran.namn} och ${p.namn} gick inte: ${fran.namn} hade inte längre ${e.geAntal} ${e.ge.sv}.');
          fran.minns(timme, 'Your trade with ${p.namn} failed: you no longer had ${e.geAntal} ${e.ge.en}.',
              'Ditt byte med ${p.namn} gick inte: du hade inte längre ${e.geAntal} ${e.ge.sv}.');
          return Resultat(false, false, {'ok': false, 'error': _t('${fran.namn} no longer has ${e.geAntal} ${e.ge.en}', '${fran.namn} har inte längre ${e.geAntal} ${e.ge.sv}')}, 'misslyckades');
        }
        if (p.antal(e.fa) < e.faAntal) {
          return _stopp(p, 'anta ett erbjudande', 'you only have ${p.antal(e.fa)} ${e.fa.en}, the trade needs ${e.faAntal}',
              'hen hade bara ${p.antal(e.fa)} ${e.fa.sv}, bytet krävde ${e.faAntal}');
        }
        fran.andra(e.ge, -e.geAntal);
        p.andra(e.ge, e.geAntal);
        p.andra(e.fa, -e.faAntal);
        fran.andra(e.fa, e.faAntal);
        e.status = ErbjudandeStatus.antaget;
        _affarer++;
        fran.affarer++;
        p.affarer++;
        if (e.ge == Vara.mynt) _priserDennaTimme.add((e.fa, e.geAntal / e.faAntal));
        if (e.fa == Vara.mynt) _priserDennaTimme.add((e.ge, e.faAntal / e.geAntal));
        fran.minns(timme, '${p.namn} accepted your offer: you gave ${e.geAntal} ${e.ge.en} and got ${e.faAntal} ${e.fa.en}.',
            '${p.namn} antog ditt erbjudande: du gav ${e.geAntal} ${e.ge.sv} och fick ${e.faAntal} ${e.fa.sv}.');
        return _klar(p, 'accepted ${fran.namn}\'s offer: got ${e.geAntal} ${e.ge.en}, gave ${e.faAntal} ${e.fa.en}',
            'antog ${fran.namn}s erbjudande: fick ${e.geAntal} ${e.ge.sv} och gav ${e.faAntal} ${e.fa.sv}',
            {e.ge.en: p.antal(e.ge), e.fa.en: p.antal(e.fa)}, typ: HandelseTyp.handel);
      case 'give':
        final till = _person(arg['to']);
        final vara = Vara.tolka(arg['item']);
        final n = _heltal(arg['amount']);
        if (till == null || till.id == vem) return _stopp(p, 'ge bort något', 'there is no other villager called "${arg['to']}"', 'det finns ingen annan som heter "${arg['to']}"');
        if (!till.levande) return _stopp(p, 'ge bort något', '${till.namn} is dead', '${till.namn} är död');
        if (vara == null) return _stopp(p, 'ge bort något', 'item must be food, water or coins', 'varan måste vara mat, vatten eller mynt');
        if (n == null || n < 1 || n > 50) return _stopp(p, 'ge bort något', 'amount must be 1 to 50', 'antalet måste vara 1–50');
        if (p.antal(vara) < n) return _stopp(p, 'ge bort $n ${vara.sv}', 'you only have ${p.antal(vara)} ${vara.en}', 'hen hade bara ${p.antal(vara)} ${vara.sv}');
        p.andra(vara, -n);
        till.andra(vara, n);
        p.gavor++;
        till.minns(timme, '${p.namn} gave you $n ${vara.en}.', '${p.namn} gav dig $n ${vara.sv}.');
        return _klar(p, 'gave ${till.namn} $n ${vara.en}', 'gav ${till.namn} $n ${vara.sv}', {vara.en: p.antal(vara)}, typ: HandelseTyp.handel);
      case 'say':
        final text = (arg['text'] ?? '').toString().replaceAll(RegExp(r'\s+'), ' ').trim();
        final tillText = (arg['to'] ?? '').toString().trim().toLowerCase();
        final alla = tillText.isEmpty || const {'everyone', 'all', 'alla', 'everybody', 'village', 'null'}.contains(tillText); // utan mottagare: till alla
        final till = alla ? null : _person(arg['to']);
        if (text.isEmpty) return _stopp(p, 'säga något', 'the message is empty', 'meddelandet var tomt');
        if (!alla && (till == null || till.id == vem)) return _stopp(p, 'säga något', 'there is no other villager called "${arg['to']}"', 'det finns ingen annan som heter "${arg['to']}"');
        final kort = text.length > r.maxMeddelande ? text.substring(0, r.maxMeddelande) : text;
        meddelanden.add(Meddelande(meddelanden.length + 1, vem, till?.id, kort, timme));
        p.meddelandenSkickade++;
        final vemText = alla ? 'alla' : till!.namn;
        _logga(vem, HandelseTyp.meddelande, '${p.namn} till $vemText: "$kort"');
        _harAgerat = true;
        p.senaste = 'pratade med $vemText';
        p.minns(timme, 'You said to ${alla ? 'everyone' : till!.namn}: "$kort"', 'Du sa till $vemText: "$kort"');
        return const Resultat(true, true, {'ok': true}, '');
    }
    return _stopp(p, verktyg, 'unknown tool', 'okänt verktyg');
  }

  Resultat _klar(Invanare p, String en, String sv, Map<String, Object?> extra, {HandelseTyp typ = HandelseTyp.handling}) {
    _harAgerat = true;
    p.senaste = sv;
    p.minns(timme, 'You $en.', 'Du $sv.');
    _logga(p.id, typ, '${p.namn} $sv.');
    return Resultat(true, true, {'ok': true, ...extra}, sv);
  }

}
