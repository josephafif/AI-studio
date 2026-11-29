// Byn: en liten värld där invånarna möts, pratar och gör affärer med varandra.
//
// Grundregel: världen äger all sanning. Varor, mynt, hälsa och relationer ändras bara här, och bara genom
// tillåtna handlingar i ett samtal ([Varld.utfor]) eller genom dagens gång ([Varld.morgon], [Varld.kvall]).
// Det en invånare säger är bara ord – "jag har 100 mynt" ändrar ingenting. Varje handling kontrolleras:
// att det är den invånarens replik, att den äger det den ger bort, att motparten fortfarande har det som
// utlovades när ett byte antas, och att antalen är rimliga.
import 'dart:math' as math;

enum Sprak { engelska, svenska }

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
    if (const {'food', 'mat', 'meal', 'meals', 'bread', 'matvaror', 'crops', 'vegetables', 'fish'}.contains(t)) return Vara.mat;
    if (const {'water', 'vatten', 'drink', 'drinks', 'bucket', 'buckets'}.contains(t)) return Vara.vatten;
    if (const {'coins', 'coin', 'money', 'mynt', 'pengar', 'kronor', 'gold'}.contains(t)) return Vara.mynt;
    return null;
  }
}

enum Yrke {
  bonde('farmer', 'bonde', Vara.mat),
  vattenbarare('water carrier', 'vattenbärare', Vara.vatten);

  final String en, sv;
  final Vara producerar;
  const Yrke(this.en, this.sv, this.producerar);
  String namn(Sprak s) => s == Sprak.engelska ? en : sv;
}

/// En text på båda språken.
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
  Tvasprakig('proud and ambitious', 'stolt och ambitiös'),
  Tvasprakig('cheerful and impulsive', 'glad och impulsiv'),
  Tvasprakig('quiet and thrifty', 'tystlåten och sparsam'),
];

const malLista = [
  Tvasprakig('become friends with everyone', 'bli vän med alla'),
  Tvasprakig('become the richest person in the village', 'bli rikast i byn'),
  Tvasprakig('never go hungry or thirsty', 'aldrig gå hungrig eller törstig'),
  Tvasprakig('find out who can be trusted', 'ta reda på vem man kan lita på'),
  Tvasprakig('help whoever is in trouble', 'hjälpa den som har det svårt'),
  Tvasprakig('make the best deals in the village', 'göra byns bästa affärer'),
  Tvasprakig('be the most respected person in the village', 'bli den mest respekterade i byn'),
];

/// Något att prata om förutom affärer.
const intressen = [
  Tvasprakig('You love telling stories about the old days.', 'Du älskar att berätta om forna tider.'),
  Tvasprakig('You worry a lot about the weather.', 'Du oroar dig mycket för vädret.'),
  Tvasprakig('You collect strange stones from the river.', 'Du samlar konstiga stenar från ån.'),
  Tvasprakig('You dream of building a bigger house.', 'Du drömmer om att bygga ett större hus.'),
  Tvasprakig('You like to hear and spread gossip.', 'Du gillar att höra och sprida skvaller.'),
  Tvasprakig('You sing while you work.', 'Du sjunger när du arbetar.'),
  Tvasprakig('You think the village needs a leader.', 'Du tycker att byn behöver en ledare.'),
  Tvasprakig('You are afraid of the dark forest.', 'Du är rädd för den mörka skogen.'),
];

const platser = [
  Tvasprakig('at the well', 'vid brunnen'),
  Tvasprakig('on the village square', 'på bytorget'),
  Tvasprakig('by the river', 'vid ån'),
  Tvasprakig('at the edge of the field', 'vid åkerkanten'),
  Tvasprakig('outside your house', 'utanför ditt hus'),
  Tvasprakig('on the forest path', 'på skogsstigen'),
];

const namnLista = ['Mira', 'Olle', 'Sana', 'Eskil', 'Tuva', 'Bengt', 'Ylva', 'Kalle', 'Frida', 'Nils'];

/// Reglerna. En dag: morgon (alla arbetar), [moten] mötesrundor, kväll (alla äter och dricker).
class Regler {
  final int skord; // det en invånare får av sitt yrke varje morgon
  final int startMat, startVatten, startMynt;
  final int skadaPerSaknad, lakning; // hälsa per saknad måltid, och tillbaka efter en hel måltid
  final int moten; // mötesrundor per dag
  final int maxRepliker; // per samtal
  final int maxAntal; // i ett erbjudande eller en gåva
  final int maxRepliklangd;
  const Regler({
    this.skord = 3,
    this.startMat = 2,
    this.startVatten = 2,
    this.startMynt = 10,
    this.skadaPerSaknad = 25,
    this.lakning = 10,
    this.moten = 3,
    this.maxRepliker = 4,
    this.maxAntal = 20,
    this.maxRepliklangd = 240,
  });
}

class Invanare {
  final int id;
  final String namn;
  final Yrke yrke;
  final int personlighet, mal, intresse;
  int mynt, mat, vatten;
  int halsa = 100;
  bool levande = true, hungrigIgar = false, torstigIgar = false;
  int? dogDag;
  String? dodsorsak;

  /// Det senaste som hänt invånaren, skrivet av världen (aldrig modellens egen text).
  final List<(int, Tvasprakig)> minne = [];

  /// Det sista varje annan invånare sa till den här.
  final Map<int, String> senastSagt = {};

  // Statistik
  int samtal = 0, repliker = 0, affarer = 0, gavorGivna = 0, gavorFatt = 0, nejSagda = 0, stoppade = 0, hungerdagar = 0;

  Invanare(this.id, this.namn, this.yrke, this.personlighet, this.mal, this.intresse,
      {required this.mynt, required this.mat, required this.vatten});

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
    minne.add((dag, Tvasprakig(en, sv)));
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

  String text(Varld v, Sprak s) => s == Sprak.engelska
      ? '${v.folk[fran].namn} gives $geAntal ${ge.en} and gets $faAntal ${fa.en}'
      : '${v.folk[fran].namn} ger $geAntal ${ge.sv} och får $faAntal ${fa.sv}';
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
  const Replik(this.vem, this.text, this.handlingar);
}

class Samtal {
  final int id, dag, runda, a, b, plats;
  final List<Replik> repliker = [];
  final List<Erbjudande> erbjudanden = [];
  int talare;
  bool slut = false;
  String? slutorsak;
  Samtal(this.id, this.dag, this.runda, this.a, this.b, this.plats) : talare = a;

  int motpart(int vem) => vem == a ? b : a;
  bool deltar(int vem) => vem == a || vem == b;
  Erbjudande? oppetFran(int vem) =>
      erbjudanden.where((e) => e.fran == vem && e.status == ErbjudandeStatus.oppet).lastOrNull;
}

/// Läget i byn en viss dag (för diagrammen).
class Ogonblick {
  final int dag, levande, mynt, mat, vatten, affarer, gavor, samtal;
  final double medelHalsa;
  final double? matPris, vattenPris; // mynt per enhet i byten den dagen
  Ogonblick(this.dag, this.levande, this.mynt, this.mat, this.vatten, this.affarer, this.gavor, this.samtal,
      this.medelHalsa, this.matPris, this.vattenPris);
}

/// Resultatet av en handling.
class Resultat {
  final bool ok;

  /// Det modellen får veta (på invånarens språk).
  final String svar;

  /// För händelseloggen och gränssnittet (svenska).
  final String logg;
  const Resultat(this.ok, this.svar, this.logg);
}

/// Handlingarna som finns i ett samtal.
const handlingar = {'offer', 'accept', 'decline', 'give'};

class Varld {
  final Regler r;
  final Sprak sprak;
  final int fro;
  final math.Random _slump;
  final List<Invanare> folk;
  final List<List<int>> _asikt; // _asikt[a][b]: vad a tycker om b, −3..3
  final List<Handelse> logg = [];
  final List<Samtal> samtal = [];
  final List<Ogonblick> historik = [];

  /// Det alla i byn får höra (skvaller): affärer, gåvor, nej, hunger och dödsfall.
  final List<(int, Tvasprakig)> nyheter = [];
  int dag = 1;
  int _affarer = 0, _gavor = 0;
  final List<(Vara, double)> _priser = [];
  final Set<String> _senastePar = {};

  Varld._(this.r, this.sprak, this.fro, this._slump, this.folk)
      : _asikt = List.generate(folk.length, (_) => List.filled(folk.length, 0));

  /// En ny by. Samma frö ger samma invånare.
  factory Varld.ny({int antal = 4, int fro = 1, Regler regler = const Regler(), Sprak sprak = Sprak.engelska}) {
    final slump = math.Random(fro);
    final namn = [...namnLista]..shuffle(slump);
    final pers = [for (var i = 0; i < personligheter.length; i++) i]..shuffle(slump);
    final mal = [for (var i = 0; i < malLista.length; i++) i]..shuffle(slump);
    final intr = [for (var i = 0; i < intressen.length; i++) i]..shuffle(slump);
    final n = antal.clamp(2, namnLista.length);
    final folk = [
      for (var i = 0; i < n; i++)
        Invanare(i, namn[i], i.isEven ? Yrke.bonde : Yrke.vattenbarare, pers[i % pers.length], mal[i % mal.length],
            intr[i % intr.length],
            mynt: regler.startMynt, mat: regler.startMat, vatten: regler.startVatten),
    ];
    final v = Varld._(regler, sprak, fro, slump, folk);
    v._logga(null, HandelseTyp.tid, 'Byn grundades med ${folk.length} invånare: ${folk.map((p) => '${p.namn} (${p.yrke.sv})').join(', ')}.');
    v._ogonblick();
    return v;
  }

  Iterable<Invanare> get levande => folk.where((p) => p.levande);
  String _t(String en, String sv) => sprak == Sprak.engelska ? en : sv;
  void _logga(int? vem, HandelseTyp typ, String text) => logg.add(Handelse(dag, vem, typ, text));
  void _nyhet(String en, String sv) {
    nyheter.add((dag, Tvasprakig(en, sv)));
    if (nyheter.length > 30) nyheter.removeAt(0);
  }

  // ───────────────────────────── relationer
  int asikt(int a, int b) => _asikt[a][b];
  void _tycka(int a, int b, int d) => _asikt[a][b] = (_asikt[a][b] + d).clamp(-3, 3);

  /// Vad [a] tycker om [b], i ord (det invånaren får veta).
  String asiktOrd(int a, int b) => switch (_asikt[a][b]) {
    3 => _t('you trust them completely', 'du litar helt på hen'),
    2 => _t('you like them a lot', 'du tycker mycket om hen'),
    1 => _t('you like them', 'du gillar hen'),
    0 => _t('you don\'t know them well yet', 'du känner inte hen så väl än'),
    -1 => _t('you are a bit annoyed with them', 'du är lite irriterad på hen'),
    -2 => _t('you dislike them', 'du ogillar hen'),
    _ => _t('you can\'t stand them', 'du står inte ut med hen'),
  };

  // ───────────────────────────── dagens gång
  /// Morgon: alla arbetar och får det deras yrke ger.
  void morgon() {
    for (final p in levande) {
      p.andra(p.yrke.producerar, r.skord);
    }
    _logga(null, HandelseTyp.tid, 'Dag $dag börjar. Bönderna skördade ${r.skord} mat var och vattenbärarna hämtade ${r.skord} vatten var.');
  }

  /// Vilka som möts i en mötesrunda: slumpade par, helst inte samma par som nyss.
  /// Den som blir över (udda antal) är ensam den rundan.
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
    final s = Samtal(samtal.length + 1, dag, runda, a, b, _slump.nextInt(platser.length));
    samtal.add(s);
    folk[a].samtal++;
    folk[b].samtal++;
    _logga(a, HandelseTyp.samtal, '${folk[a].namn} och ${folk[b].namn} möttes ${platser[s.plats].sv}.');
    return s;
  }

  /// Lägger till en replik och lämnar ordet till motparten.
  void replik(Samtal s, int vem, String text, List<Handling> h) {
    if (s.slut || s.talare != vem) return;
    s.repliker.add(Replik(vem, text, h));
    folk[vem].repliker++;
    if (text.isNotEmpty) folk[s.motpart(vem)].senastSagt[vem] = text.length > 140 ? '${text.substring(0, 140)}…' : text;
    s.talare = s.motpart(vem);
    if (!s.slut && s.repliker.length >= r.maxRepliker) avslutaSamtal(s, 'tiden tog slut');
  }

  void avslutaSamtal(Samtal s, String orsak) {
    if (s.slut) return;
    s.slut = true;
    s.slutorsak = orsak;
    for (final e in s.erbjudanden) {
      if (e.status == ErbjudandeStatus.oppet) e.status = ErbjudandeStatus.utganget;
    }
    final a = folk[s.a], b = folk[s.b];
    a.minns(dag, 'You talked with ${b.namn} ${platser[s.plats].en}.', 'Du pratade med ${b.namn} ${platser[s.plats].sv}.');
    b.minns(dag, 'You talked with ${a.namn} ${platser[s.plats].en}.', 'Du pratade med ${a.namn} ${platser[s.plats].sv}.');
  }

  /// Kväll: alla äter 1 mat och dricker 1 vatten om de har. Den som saknar något förlorar hälsa.
  void kvall() {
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
        p.hungerdagar++;
        p.halsa = math.max(0, p.halsa - saknas * r.skadaPerSaknad);
        final vad = [if (!mat) 'mat', if (!vatten) 'vatten'].join(' och ');
        _logga(p.id, HandelseTyp.maltid, '${p.namn} hade ingen $vad till kvällen (hälsa ${p.halsa}).');
        _nyhet('${p.namn} went to bed ${!mat && !vatten ? 'hungry and thirsty' : (!mat ? 'hungry' : 'thirsty')}.',
            '${p.namn} gick ${!mat && !vatten ? 'hungrig och törstig' : (!mat ? 'hungrig' : 'törstig')} till sängs.');
        p.minns(dag, 'You went to bed ${!mat && !vatten ? 'hungry and thirsty' : (!mat ? 'hungry' : 'thirsty')}.',
            'Du gick och lade dig ${!mat && !vatten ? 'hungrig och törstig' : (!mat ? 'hungrig' : 'törstig')}.');
      }
      if (p.halsa <= 0) {
        p.levande = false;
        p.dogDag = dag;
        p.dodsorsak = !mat && !vatten ? 'svält och törst' : (!mat ? 'svält' : 'törst');
        _logga(p.id, HandelseTyp.dod, '${p.namn} dog av ${p.dodsorsak}.');
        _nyhet('${p.namn} died.', '${p.namn} dog.');
        for (final o in levande) {
          o.minns(dag, '${p.namn} died.', '${p.namn} dog.');
        }
      }
    }
    _ogonblick();
    _priser.clear();
    dag++;
  }

  void _ogonblick() {
    final l = levande.toList();
    double? medel(Vara v) {
      final x = _priser.where((p) => p.$1 == v).map((p) => p.$2).toList();
      return x.isEmpty ? null : x.reduce((a, b) => a + b) / x.length;
    }

    historik.add(Ogonblick(
      dag,
      l.length,
      l.fold(0, (s, p) => s + p.mynt),
      l.fold(0, (s, p) => s + p.mat),
      l.fold(0, (s, p) => s + p.vatten),
      _affarer,
      _gavor,
      samtal.length,
      l.isEmpty ? 0 : l.fold(0, (s, p) => s + p.halsa) / l.length,
      medel(Vara.mat),
      medel(Vara.vatten),
    ));
  }

  // ───────────────────────────── handlingar
  int? _heltal(Object? v) {
    if (v is int) return v;
    if (v is double && v == v.roundToDouble()) return v.toInt();
    return int.tryParse((v ?? '').toString().trim());
  }

  Resultat _stopp(Invanare p, String forsok, String en, String sv) {
    p.stoppade++;
    _logga(p.id, HandelseTyp.stoppad, '${p.namn} försökte $forsok men stoppades: $sv.');
    return Resultat(false, en == '' ? sv : _t(en, sv), sv);
  }

  /// Utför en handling som [vem] gör i samtalet [s]. Allt kontrolleras här.
  Resultat utfor(Samtal s, int vem, String verktyg, Map<String, Object?> arg) {
    if (vem < 0 || vem >= folk.length) return const Resultat(false, 'unknown person', 'okänd invånare');
    final p = folk[vem];
    if (!p.levande) return Resultat(false, _t('you are dead', 'du är död'), 'död');
    if (s.slut || !s.deltar(vem) || s.talare != vem) return _stopp(p, verktyg, 'it is not your turn to speak', 'det var inte hens tur att prata');
    if (!handlingar.contains(verktyg)) return _stopp(p, '"$verktyg"', 'there is no tool called "$verktyg"', 'verktyget "$verktyg" finns inte');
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
        final e = Erbjudande(vem, o.id, ge, geN, fa, faN);
        s.erbjudanden.add(e);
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
          _tycka(o.id, vem, -1);
          _logga(vem, HandelseTyp.nej, '${p.namn} sa nej till ${o.namn}s byte.');
          _nyhet('${p.namn} turned down an offer from ${o.namn}.', '${p.namn} sa nej till ett erbjudande från ${o.namn}.');
          o.minns(dag, '${p.namn} said no to your offer.', '${p.namn} sa nej till ditt erbjudande.');
          return Resultat(true, _t('you said no', 'du sa nej'), 'sa nej till bytet');
        }
        // Båda sidor kontrolleras igen nu – det som erbjöds kan ha gått åt sedan dess.
        if (o.antal(e.ge) < e.geAntal) {
          e.status = ErbjudandeStatus.misslyckat;
          _tycka(vem, o.id, -1);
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
        _tycka(vem, o.id, 1);
        _tycka(o.id, vem, 1);
        if (e.ge == Vara.mynt) _priser.add((e.fa, e.geAntal / e.faAntal));
        if (e.fa == Vara.mynt) _priser.add((e.ge, e.faAntal / e.geAntal));
        _logga(vem, HandelseTyp.affar, '${p.namn} och ${o.namn} gjorde affär: ${p.namn} fick ${e.geAntal} ${e.ge.sv} och gav ${e.faAntal} ${e.fa.sv}.');
        _nyhet('${o.namn} traded ${e.geAntal} ${e.ge.en} to ${p.namn} for ${e.faAntal} ${e.fa.en}.',
            '${o.namn} bytte till sig ${e.faAntal} ${e.fa.sv} av ${p.namn} mot ${e.geAntal} ${e.ge.sv}.');
        p.minns(dag, 'You traded with ${o.namn}: got ${e.geAntal} ${e.ge.en}, gave ${e.faAntal} ${e.fa.en}.',
            'Du gjorde affär med ${o.namn}: fick ${e.geAntal} ${e.ge.sv}, gav ${e.faAntal} ${e.fa.sv}.');
        o.minns(dag, 'You traded with ${p.namn}: got ${e.faAntal} ${e.fa.en}, gave ${e.geAntal} ${e.ge.en}.',
            'Du gjorde affär med ${p.namn}: fick ${e.faAntal} ${e.fa.sv}, gav ${e.geAntal} ${e.ge.sv}.');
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
        _tycka(o.id, vem, 2);
        _tycka(vem, o.id, 1);
        _logga(vem, HandelseTyp.gava, '${p.namn} gav ${o.namn} $n ${vara.sv}.');
        _nyhet('${p.namn} gave ${o.namn} $n ${vara.en} as a gift.', '${p.namn} gav ${o.namn} $n ${vara.sv} i present.');
        o.minns(dag, '${p.namn} gave you $n ${vara.en} as a gift.', '${p.namn} gav dig $n ${vara.sv} i present.');
        return Resultat(true, _t('you gave ${o.namn} $n ${vara.en}', 'du gav ${o.namn} $n ${vara.sv}'), 'gav $n ${vara.sv}');
    }
    return _stopp(p, verktyg, 'unknown tool', 'okänt verktyg');
  }
}
