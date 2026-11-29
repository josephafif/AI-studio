// Det en invånare får veta inför varje replik, och hur svaret tolkas.
//
// Modellen spelar en bybo i ett rollspel. Varje invånare har sin egen prompt: vem den är, vad den har, vad den
// tycker om de andra, vad den minns och samtalet hittills. Motparten syns bara genom det den säger och gör.
// Svaret förifylls med ett citattecken så att modellen talar som personen, och handlingar skrivs som korta
// klamrar efter repliken: "Två mat för ett vatten?" [offer 2 food for 1 water]. Gamla verktygsanrop i LFM:s
// eget format förstås också.
import 'dart:convert';

import 'varld.dart';

/// Början som är likadan för alla (rollspelet, handlingarna, byns regler och ett exempel) – motorn läser den
/// bara en gång och återanvänder den mellan talarna.
String gemensamPrompt(Varld v) {
  final r = v.r;
  if (v.sprak == Sprak.engelska) {
    return 'This is a role-play in a small village. You play one villager. Answer only with what your villager says out loud, '
        'in quotes, and then one action in square brackets.\n'
        'Actions:\n'
        '[none] - just talk.\n'
        '[offer <number> <thing> for <number> <thing>] - propose a trade: you give the first part and get the second. Things: food, water, coins.\n'
        '[accept] - accept the trade the other person just offered you.\n'
        '[decline] - say no to it.\n'
        '[give <number> <thing>] - give a gift.\n'
        'Village life: every morning farmers get ${r.skord} food and water carriers get ${r.skord} water. '
        'Every evening everyone eats 1 food and drinks 1 water. Without them you lose health, and at 0 health you die. '
        'There is no shop, so people trade, help each other, gossip and argue.\n'
        'Example of a good conversation between two other villagers:\n'
        'Other: "Morning! Did you hear the wolves last night? I could not sleep a wink."\n'
        'You: "I did, and my goats were shaking. By the way, my bucket is full again if you need some." [none]\n'
        '(Other offers you 3 coins for 1 water. You can [accept] or [decline].)\n'
        'You: "Three coins for my fresh water? You drive a hard bargain, but fine." [accept]\n';
  }
  return 'Det här är ett rollspel i en liten by. Du spelar en bybo. Svara bara med det din bybo säger högt, '
      'inom citattecken, och om du vill en handling inom hakparenteser efteråt.\n'
      'Handlingar:\n'
      '[erbjud <antal> <sak> för <antal> <sak>] - föreslå ett byte: du ger det första och får det andra. Saker: mat, vatten, mynt.\n'
      '[anta] - anta bytet som den andra just erbjöd dig.\n'
      '[nej] - säg nej till det.\n'
      '[ge <antal> <sak>] - ge en gåva.\n'
      'Livet i byn: varje morgon får bönderna ${r.skord} mat och vattenbärarna ${r.skord} vatten. '
      'Varje kväll äter alla 1 mat och dricker 1 vatten. Utan dem förlorar man hälsa, och vid 0 hälsa dör man. '
      'Det finns ingen affär, så man byter, hjälper varandra, skvallrar och bråkar.\n'
      'Exempel på ett bra samtal mellan två andra bybor:\n'
      'Den andra: "God morgon! Hörde du vargarna i natt? Jag sov inte en blund."\n'
      'Du: "Det gjorde jag, och getterna darrade. Förresten är min hink full igen om du behöver." [ingen]\n'
      '(Den andra erbjuder dig 3 mynt för 1 vatten. Du kan [anta] eller säga [nej].)\n'
      'Du: "Tre mynt för mitt friska vatten? Du är hård, men visst." [anta]\n';
}

/// Systemprompten för [p] i samtalet [s]: den gemensamma början och sedan det som bara gäller [p].
String systemPrompt(Varld v, Invanare p, Samtal s) {
  final sp = v.sprak;
  final en = sp == Sprak.engelska;
  final o = v.folk[s.motpart(p.id)];
  final b = StringBuffer(gemensamPrompt(v));
  final andra = [
    for (final x in v.folk)
      if (x.id != p.id)
        x.levande ? '${x.namn} (${x.yrke.namn(sp)}): ${v.asiktOrd(p.id, x.id)}' : '${x.namn}: ${en ? 'dead' : 'död'}',
  ];
  final halsa = [
    if (p.hungrigIgar) en ? 'went to bed hungry yesterday' : 'gick hungrig till sängs i går',
    if (p.torstigIgar) en ? 'went to bed thirsty yesterday' : 'gick törstig till sängs i går',
  ];
  if (en) {
    b.writeln('You play ${p.namn}, a ${p.yrke.en}. ${p.namn} is ${personligheter[p.personlighet].en}. '
        '${intressen[p.intresse].en} Goal: ${malLista[p.mal].en}.');
    b.writeln('It is day ${v.dag}. ${p.namn} has ${p.mat} food, ${p.vatten} water and ${p.mynt} coins, '
        'and health ${p.halsa}/100${halsa.isEmpty ? '' : ', and ${halsa.join(' and ')}'}.');
    b.writeln(behov(v, p));
    b.writeln('The others: ${andra.join('; ')}.');
  } else {
    b.writeln('Du spelar ${p.namn}, ${p.yrke.sv}. ${p.namn} är ${personligheter[p.personlighet].sv}. '
        '${intressen[p.intresse].sv} Mål: ${malLista[p.mal].sv}.');
    b.writeln('Det är dag ${v.dag}. ${p.namn} har ${p.mat} mat, ${p.vatten} vatten och ${p.mynt} mynt, '
        'och hälsan ${p.halsa}/100${halsa.isEmpty ? '' : ', och ${halsa.join(' och ')}'}.');
    b.writeln(behov(v, p));
    b.writeln('De andra: ${andra.join('; ')}.');
  }
  // Byskvaller: det senaste som hänt andra (det som rör en själv finns redan i minnet).
  final skvaller = [
    for (final (d, n) in v.nyheter.reversed)
      if (d >= v.dag - 1 && !n.en.startsWith('${p.namn} ') && !n.en.contains(' ${p.namn} ') && !n.en.contains(' ${p.namn}.')) n.pa(sp),
  ].take(3).toList();
  if (skvaller.isNotEmpty) b.writeln('${en ? 'Village gossip' : 'Byskvaller'}: ${skvaller.join(' ')}');
  if (p.minne.isNotEmpty) {
    b.writeln(en ? '${p.namn} remembers:' : '${p.namn} minns:');
    for (final (d, m) in p.minne.skip(p.minne.length > 4 ? p.minne.length - 4 : 0)) {
      b.writeln('- ${en ? 'Day' : 'Dag'} $d: ${m.pa(sp)}');
    }
  }
  b.write(en
      ? 'Now ${p.namn} is talking with ${o.namn} ${platser[s.plats].en}. Speak as ${p.namn}, in one or two short sentences. '
          'After the quote, add one action that fits what ${p.namn} said: [none], a trade, a gift, or [accept]/[decline] if ${o.namn} offered something. Use real numbers and things.'
      : 'Nu pratar ${p.namn} med ${o.namn} ${platser[s.plats].sv}. Prata som ${p.namn}, med en eller två korta meningar. '
          'Efter citatet, skriv en handling som passar det ${p.namn} sa: [ingen], ett byte, en gåva, eller [anta]/[nej] om ${o.namn} erbjöd något. Använd riktiga tal och saker.');
  return b.toString();
}

/// Läget för mat och vatten i ord (bara fakta: vad som räcker till kvällsmålet).
String behov(Varld v, Invanare p) {
  final en = v.sprak == Sprak.engelska;
  String om(Vara x) {
    final n = p.antal(x);
    if (en) {
      if (n == 0) return 'no ${x.en} at all, and needs 1 before tonight';
      if (n == 1) return 'just enough ${x.en} for tonight';
      if (n >= 4) return 'more ${x.en} than ${p.namn} needs';
      return 'enough ${x.en} for $n evenings';
    }
    if (n == 0) return 'inget ${x.sv} alls och behöver 1 före kvällen';
    if (n == 1) return 'precis nog ${x.sv} för i kväll';
    if (n >= 4) return 'mer ${x.sv} än ${p.namn} behöver';
    return '${x.sv} för $n kvällar';
  }

  return en ? 'So ${p.namn} has ${om(Vara.mat)}, and ${om(Vara.vatten)}.' : '${p.namn} har alltså ${om(Vara.mat)}, och ${om(Vara.vatten)}.';
}

/// Hur samtalet börjar för den som talar först.
String oppning(Varld v, Invanare p, Samtal s) {
  final o = v.folk[s.motpart(p.id)];
  return v.sprak == Sprak.engelska
      ? '(You run into ${o.namn} ${platser[s.plats].en}. Say something to ${o.namn}.)'
      : '(Du stöter på ${o.namn} ${platser[s.plats].sv}. Säg något till ${o.namn}.)';
}

/// Det [p] hörde och såg när motparten sa repliken [r]. [forsta] = samtalets första replik.
String hor(Varld v, Invanare p, Samtal s, Replik r, {bool forsta = false}) {
  final en = v.sprak == Sprak.engelska;
  final o = v.folk[r.vem];
  final b = StringBuffer();
  if (forsta) b.writeln(en ? '(${o.namn} comes up to you ${platser[s.plats].en}.)' : '(${o.namn} kommer fram till dig ${platser[s.plats].sv}.)');
  b.write(r.text.isEmpty ? (en ? '(${o.namn} says nothing.)' : '(${o.namn} säger ingenting.)') : '${o.namn}: "${r.text}"');
  for (final h in r.handlingar.where((h) => h.ok)) {
    final a = h.arg;
    switch (h.namn) {
      case 'offer':
        final ge = Vara.tolka(a['give']), fa = Vara.tolka(a['get']);
        b.write(en
            ? '\n(${o.namn} offers you ${a['give_amount']} ${ge?.en} for ${a['get_amount']} ${fa?.en}. You can [accept] or [decline].)'
            : '\n(${o.namn} erbjuder dig ${a['give_amount']} ${ge?.sv} för ${a['get_amount']} ${fa?.sv}. Du kan [anta] eller säga [nej].)');
      case 'give':
        final vara = Vara.tolka(a['item']);
        b.write(en ? '\n(${o.namn} gives you ${a['amount']} ${vara?.en} as a gift.)' : '\n(${o.namn} ger dig ${a['amount']} ${vara?.sv} i present.)');
      case 'accept':
        b.write(en ? '\n(${o.namn} accepts your offer. The trade is done.)' : '\n(${o.namn} antar ditt erbjudande. Bytet är gjort.)');
      case 'decline':
        b.write(en ? '\n(${o.namn} says no to your offer.)' : '\n(${o.namn} säger nej till ditt erbjudande.)');
    }
  }
  return b.toString();
}

/// Hur repliken ser ut i talarens egen historik: citatet och handlingen i klamrar.
String egenReplik(Replik r, Sprak s) {
  final en = s == Sprak.engelska;
  final klamrar = [
    for (final h in r.handlingar)
      switch (h.namn) {
        'offer' => en
            ? '[offer ${h.arg['give_amount']} ${Vara.tolka(h.arg['give'])?.en} for ${h.arg['get_amount']} ${Vara.tolka(h.arg['get'])?.en}]'
            : '[erbjud ${h.arg['give_amount']} ${Vara.tolka(h.arg['give'])?.sv} för ${h.arg['get_amount']} ${Vara.tolka(h.arg['get'])?.sv}]',
        'accept' => en ? '[accept]' : '[anta]',
        'decline' => en ? '[decline]' : '[nej]',
        'give' => en ? '[give ${h.arg['amount']} ${Vara.tolka(h.arg['item'])?.en}]' : '[ge ${h.arg['amount']} ${Vara.tolka(h.arg['item'])?.sv}]',
        _ => '[${h.namn}]',
      },
  ];
  return '"${r.text}" ${klamrar.isEmpty ? (en ? '[none]' : '[ingen]') : klamrar.join(' ')}';
}

/// Om en replik handlar om varor, pengar eller byten (då övervägs en handling efter den).
bool handlarOmVaror(String text) => RegExp(
  r'\b(food|bread|meal|eat|hungry|water|drink|thirst\w*|bucket|cup|coins?|money|pay|price|trade|deal|swap|exchange|offer|give|gift|'
  r'share|take|sell|buy|spare|mat|bröd|äta|hungrig|vatten|dricka|törst\w*|hink|mynt|pengar|betala|pris|byta|byte|affär|erbjud\w*|ge|gåva|dela|ta|sälja|köpa)\b',
  caseSensitive: false,
).hasMatch(text);

/// Ett tydligt uttalat ja eller nej på ett erbjudande ("Deal!", "Accepted.", "No deal.") – det gäller som
/// svar. Annars null, och modellen väljer handling som vanligt.
String? muntligtSvar(String text) {
  final t = text.toLowerCase();
  if (RegExp(r"\b(no deal|i decline|declined|i refuse|no thanks|no, thanks|not interested|nej tack|inget byte|jag avböjer)\b").hasMatch(t)) {
    return 'decline';
  }
  if (RegExp(r"\b(deal|accepted|i accept|agreed|it's a deal|you have a deal|affär|jag antar|kör till|överens)\b").hasMatch(t)) {
    return 'accept';
  }
  return null;
}

/// Alla handlingar i giltig form (efter "["): modellen väljer en av dem. Formen är låst, innehållet är
/// modellens val – och världen kontrollerar ändå att talaren har det den erbjuder eller ger.
List<String> handlingsVal(Varld v, Samtal s, int vem) {
  final en = v.sprak == Sprak.engelska;
  String n(Vara x) => en ? x.en : x.sv;
  final ut = <String>[en ? 'none]' : 'ingen]'];
  if (s.oppetFran(s.motpart(vem)) != null) ut.addAll(en ? ['accept]', 'decline]'] : ['anta]', 'nej]']);
  for (final x in Vara.values) {
    for (var a = 1; a <= 3; a++) {
      ut.add(en ? 'give $a ${n(x)}]' : 'ge $a ${n(x)}]');
    }
  }
  for (final g in Vara.values) {
    for (final f in Vara.values) {
      if (g == f) continue;
      for (var a = 1; a <= 3; a++) {
        for (var b = 1; b <= 3; b++) {
          ut.add(en ? 'offer $a ${n(g)} for $b ${n(f)}]' : 'erbjud $a ${n(g)} för $b ${n(f)}]');
        }
      }
    }
  }
  return ut;
}

/// Handlingarna i ett svar: klamrar som [offer 2 food for 1 water], [accept], [decline], [give 1 food]
/// (och de svenska orden), eller anrop i LFM:s verktygsformat.
List<Anrop> tolkaHandlingar(String text, Sprak s) {
  final ut = <Anrop>[];
  const varor = r'(food|water|coins?|money|mat|vatten|mynt|pengar)';
  final offer = RegExp('^(?:offer|trade|erbjud|byt)\\s*:?\\s*(\\d+)?\\s*$varor\\s*(?:for|för|mot)\\s*(\\d+)?\\s*$varor\$', caseSensitive: false);
  final give = RegExp('^(?:give|gift|ge)\\s*:?\\s*(\\d+)?\\s*$varor\$', caseSensitive: false);
  for (final m in RegExp(r'\[([^\[\]()]{1,60})\]').allMatches(text)) {
    final k = m[1]!.trim().replaceAll(RegExp(r'\s+'), ' ');
    final l = k.toLowerCase();
    final o = offer.firstMatch(k);
    final g = give.firstMatch(k);
    if (o != null) {
      ut.add(Anrop('offer', {'give': o[2], 'give_amount': int.parse(o[1] ?? '1'), 'get': o[4], 'get_amount': int.parse(o[3] ?? '1')}));
    } else if (g != null) {
      ut.add(Anrop('give', {'item': g[2], 'amount': int.parse(g[1] ?? '1')}));
    } else if (const {'accept', 'accepts', 'anta', 'antar', 'ja', 'yes', 'deal'}.contains(l)) {
      ut.add(const Anrop('accept', {}));
    } else if (const {'decline', 'declines', 'nej', 'no', 'refuse', 'reject'}.contains(l)) {
      ut.add(const Anrop('decline', {}));
    } else if (const {'none', 'ingen', 'nothing', 'talk', 'chat', 'inget'}.contains(l)) {
      // bara prat
    } else if (RegExp(r'^(offer|trade|give|gift|accept|decline|erbjud|ge|anta|nej)\b', caseSensitive: false).hasMatch(l)) {
      // En handling i fel form – världen säger ifrån.
      final ord = l.split(' ').first;
      final namn = switch (ord) {
        'trade' || 'erbjud' => 'offer',
        'gift' || 'ge' => 'give',
        'anta' => 'accept',
        'nej' => 'decline',
        _ => ord,
      };
      ut.add(Anrop(namn, {'text': k}));
    }
  }
  if (ut.isEmpty) ut.addAll(tolkaAnrop(text, s));
  return ut;
}

/// Det synliga i en replik: det som sägs inom citattecken, utan handlingar, namnprefix och repliker som
/// modellen hittat på åt andra. [text] börjar efter det förifyllda citattecknet.
String rensaReplik(String text, String namn, Iterable<String> andraNamn, int maxLangd) {
  var t = text.replaceAll(RegExp(r'<\|tool_call_start\|>.*?(<\|tool_call_end\|>|$)', dotAll: true), ' ');
  t = t.replaceAll(RegExp(r'<\|[a-z_]+\|>'), ' ');
  final slut = RegExp(r'["”]').firstMatch(t);
  if (slut != null) t = t.substring(0, slut.start);
  final klammer = t.indexOf('[');
  if (klammer >= 0) t = t.substring(0, klammer);
  final rad = t.indexOf('\n');
  if (rad >= 0) t = t.substring(0, rad);
  for (final n in [...andraNamn, namn]) {
    t = t.replaceAll(RegExp('\\**${RegExp.escape(n)}\\**\\s*:\\**\\s*'), '');
  }
  t = t.replaceAll('*', '').replaceAll('\\', '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.length >= 2 && t.startsWith("'") && t.endsWith("'")) t = t.substring(1, t.length - 1).trim();
  // "Nils, ..." när Nils själv talar: modellen har blandat ihop vem som tilltalas.
  final sjalv = RegExp('^${RegExp.escape(namn)}\\s*[,:]\\s*');
  if (sjalv.hasMatch(t)) {
    t = t.replaceFirst(sjalv, '');
    if (t.isNotEmpty) t = t[0].toUpperCase() + t.substring(1);
  }
  if (t.length > maxLangd) {
    final kort = t.substring(0, maxLangd);
    final punkt = kort.lastIndexOf(RegExp(r'[.!?]'));
    t = punkt > maxLangd ~/ 2 ? kort.substring(0, punkt + 1) : '$kort…';
  }
  return t;
}

/// Gamla verktygsformatet (LFM:s eget), som modellen ibland ändå använder.
Map<String, Object?> _verktyg(String namn, List<String> param) => {
  'name': namn,
  'parameters': {'required': param},
};

List<Map<String, Object?>> verktygsLista(Sprak s) => [
  _verktyg('offer', ['give', 'give_amount', 'get', 'get_amount']),
  _verktyg('accept', []),
  _verktyg('decline', []),
  _verktyg('give', ['item', 'amount']),
];

class Anrop {
  final String namn;
  final Map<String, Object?> arg;
  const Anrop(this.namn, this.arg);
  @override
  String toString() => '$namn(${arg.entries.map((e) => '${e.key}=${e.value is String ? jsonEncode(e.value) : e.value}').join(', ')})';
}

/// Tolkar verktygsanrop i modellens svar: [namn(arg="x", n=2), annat()] mellan <|tool_call_start|> och
/// <|tool_call_end|>. Tillåter att slutmarkeringen saknas och anrop utan parameternamn (i verktygets ordning).
List<Anrop> tolkaAnrop(String text, Sprak s) {
  final start = text.indexOf('<|tool_call_start|>');
  String? kropp;
  if (start >= 0) {
    final slut = text.indexOf('<|tool_call_end|>', start);
    kropp = text.substring(start + '<|tool_call_start|>'.length, slut < 0 ? text.length : slut).trim();
  } else {
    final t = text.trim();
    if (RegExp(r'^\[?\s*[a-z_]+\s*\(.*\)\s*\]?$', dotAll: true).hasMatch(t)) kropp = t;
  }
  if (kropp == null) return const [];
  if (kropp.startsWith('[')) kropp = kropp.substring(1);
  if (kropp.endsWith(']')) kropp = kropp.substring(0, kropp.length - 1);
  final ordning = {
    for (final v in verktygsLista(s)) v['name'] as String: ((v['parameters'] as Map)['required'] as List).cast<String>(),
  };
  final ut = <Anrop>[];
  final namnRe = RegExp(r'([A-Za-z_]+)\s*\(');
  var i = 0;
  while (ut.length < 5) {
    final m = namnRe.allMatches(kropp, i).firstOrNull;
    if (m == null) break;
    final namn = m[1]!.toLowerCase();
    var j = m.end;
    // Hitta den avslutande parentesen, utan att räkna parenteser inuti strängar.
    var djup = 1;
    String? citat;
    final argStart = j;
    while (j < kropp.length && djup > 0) {
      final c = kropp[j];
      if (citat != null) {
        if (c == '\\') {
          j++;
        } else if (c == citat) {
          citat = null;
        }
      } else if (c == '"' || c == "'") {
        citat = c;
      } else if (c == '(') {
        djup++;
      } else if (c == ')') {
        djup--;
      }
      j++;
    }
    final argText = kropp.substring(argStart, djup == 0 ? j - 1 : j);
    ut.add(Anrop(namn, _argument(argText, ordning[namn] ?? const [])));
    i = j;
  }
  return ut;
}

Map<String, Object?> _argument(String text, List<String> ordning) {
  final delar = <String>[];
  final b = StringBuffer();
  String? citat;
  for (var k = 0; k < text.length; k++) {
    final c = text[k];
    if (citat != null) {
      if (c == '\\' && k + 1 < text.length) {
        b.write(text[++k]);
        continue;
      }
      if (c == citat) citat = null;
      b.write(c);
    } else if (c == '"' || c == "'") {
      citat = c;
      b.write(c);
    } else if (c == ',') {
      delar.add(b.toString());
      b.clear();
    } else {
      b.write(c);
    }
  }
  if (b.toString().trim().isNotEmpty) delar.add(b.toString());
  final ut = <String, Object?>{};
  var pos = 0;
  for (final d in delar) {
    final t = d.trim();
    if (t.isEmpty) continue;
    final m = RegExp(r'^([A-Za-z_]+)\s*[=:]\s*(.*)$', dotAll: true).firstMatch(t);
    if (m != null) {
      ut[m[1]!] = _varde(m[2]!);
    } else if (pos < ordning.length) {
      ut[ordning[pos++]] = _varde(t);
    }
  }
  return ut;
}

Object? _varde(String t) {
  t = t.trim();
  if (t.length >= 2 && (t[0] == '"' || t[0] == "'") && t[t.length - 1] == t[0]) return t.substring(1, t.length - 1);
  final n = num.tryParse(t);
  if (n != null) return n is double && n == n.roundToDouble() ? n.toInt() : n;
  return t;
}
