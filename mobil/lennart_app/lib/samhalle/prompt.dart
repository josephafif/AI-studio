// Det en agent får veta inför varje replik, och hur svaret tolkas.
//
// Alla agenter får samma instruktioner; bara namnet skiljer dem åt. Ingen tilldelas personlighet, mål eller
// ämne. Varje agent har sin egen prompt: vilka som finns, eventuellt minnen av tidigare samtal och (i
// scenariot med resurser) vad den har. Motparten syns bara genom det den säger och gör.
// Svaret förifylls med ett citattecken så att modellen svarar med det personen säger. I scenariot med
// resurser kan repliken följas av en handling i klamrar: [offer 2 food for 1 water], [accept], [give 1 water].
import 'dart:convert';

import 'varld.dart';

/// Början som är likadan för alla agenter – motorn läser den bara en gång och återanvänder den.
String gemensamPrompt(Varld v) {
  final r = v.r;
  final en = v.sprak == Sprak.engelska;
  final b = StringBuffer();
  b.writeln(en
      ? 'You are one of ${v.folk.length} people in a small group. From time to time two of you meet and talk. '
          'Answer only with what you say out loud.'
      : 'Du är en av ${v.folk.length} personer i en liten grupp. Ibland möts två av er och pratar. '
          'Svara bara med det du säger högt.');
  if (r.resurser) {
    if (en) {
      b.writeln('Each morning half of the people get ${r.skord} food and the other half get ${r.skord} water. '
          'Every evening each person uses 1 food and 1 water. Without them health goes down, and at 0 health a person dies. '
          'People can trade and give things to each other.');
      b.writeln('After what you say, write one action in square brackets:');
      b.writeln('[none] - no action.');
      b.writeln('[offer <number> <thing> for <number> <thing>] - propose a trade: you give the first part and get the second. Things: food, water, coins.');
      b.writeln('[accept] or [decline] - answer a trade the other person offered you.');
      b.writeln('[give <number> <thing>] - give something away.');
    } else {
      b.writeln('Varje morgon får hälften ${r.skord} mat och den andra hälften ${r.skord} vatten. '
          'Varje kväll använder var och en 1 mat och 1 vatten. Utan dem sjunker hälsan, och vid 0 dör man. '
          'Man kan byta och ge saker till varandra.');
      b.writeln('Efter det du säger, skriv en handling inom hakparenteser:');
      b.writeln('[ingen] - ingen handling.');
      b.writeln('[erbjud <antal> <sak> för <antal> <sak>] - föreslå ett byte: du ger det första och får det andra. Saker: mat, vatten, mynt.');
      b.writeln('[anta] eller [nej] - svara på ett byte som den andra erbjöd dig.');
      b.writeln('[ge <antal> <sak>] - ge bort något.');
    }
  }
  return b.toString();
}

/// Systemprompten för [p] i samtalet [s]: den gemensamma början och sedan det som bara gäller [p].
String systemPrompt(Varld v, Agent p, Samtal s) {
  final en = v.sprak == Sprak.engelska;
  final o = v.folk[s.motpart(p.id)];
  final b = StringBuffer(gemensamPrompt(v));
  b.writeln(en ? 'You are ${p.namn}.' : 'Du är ${p.namn}.');
  if (v.r.resurser) {
    final halsa = [
      if (p.hungrigIgar) en ? 'you had no food last evening' : 'du hade ingen mat i går kväll',
      if (p.torstigIgar) en ? 'you had no water last evening' : 'du hade inget vatten i går kväll',
    ];
    b.writeln(en
        ? 'It is day ${v.dag}. You have ${p.mat} food, ${p.vatten} water and ${p.mynt} coins. Your health is ${p.halsa}/100'
            '${halsa.isEmpty ? '' : ', and ${halsa.join(' and ')}'}.'
        : 'Det är dag ${v.dag}. Du har ${p.mat} mat, ${p.vatten} vatten och ${p.mynt} mynt. Din hälsa är ${p.halsa}/100'
            '${halsa.isEmpty ? '' : ', och ${halsa.join(' och ')}'}.');
    final dod = [for (final x in v.folk) if (!x.levande) x.namn];
    if (dod.isNotEmpty) b.writeln(en ? 'Dead: ${dod.join(', ')}.' : 'Döda: ${dod.join(', ')}.');
    if (p.minne.isNotEmpty) {
      b.writeln(en ? 'What has happened to you:' : 'Det här har hänt dig:');
      for (final (d, e, sv) in p.minne.skip(p.minne.length > 4 ? p.minne.length - 4 : 0)) {
        b.writeln('- ${en ? 'Day' : 'Dag'} $d: ${en ? e : sv}');
      }
    }
  }
  if (v.r.minne) {
    final tidigare = v.tidigareSamtal(p.id, s);
    if (tidigare.isNotEmpty) {
      b.writeln(en ? 'Your earlier conversations (the last lines):' : 'Dina tidigare samtal (de sista replikerna):');
      for (final t in tidigare) {
        final andra = v.folk[t.motpart(p.id)];
        final deras = t.repliker.where((r) => r.vem == andra.id && r.text.isNotEmpty).lastOrNull;
        final mina = t.repliker.where((r) => r.vem == p.id && r.text.isNotEmpty).lastOrNull;
        final delar = [
          if (deras != null) en ? '${andra.namn} said "${deras.text}"' : '${andra.namn} sa "${deras.text}"',
          if (mina != null) en ? 'you said "${mina.text}"' : 'du sa "${mina.text}"',
        ];
        if (delar.isNotEmpty) b.writeln('- ${en ? 'With' : 'Med'} ${andra.namn}: ${delar.join(en ? ' and ' : ' och ')}.');
      }
    }
  }
  b.write(en
      ? 'Now you are talking with ${o.namn}. Talk naturally, in one or two sentences at a time.'
      : 'Nu pratar du med ${o.namn}. Prata naturligt, en eller två meningar i taget.');
  return b.toString();
}

/// Hur samtalet börjar för den som talar först.
String oppning(Varld v, Agent p, Samtal s) {
  final o = v.folk[s.motpart(p.id)];
  return v.sprak == Sprak.engelska ? '(You meet ${o.namn}. Start the conversation.)' : '(Du möter ${o.namn}. Börja samtalet.)';
}

/// Det [p] hörde och såg när motparten sa repliken [r]. [forsta] = samtalets första replik.
String hor(Varld v, Agent p, Samtal s, Replik r, {bool forsta = false}) {
  final en = v.sprak == Sprak.engelska;
  final o = v.folk[r.vem];
  final b = StringBuffer();
  if (forsta) b.writeln(en ? '(You meet ${o.namn}.)' : '(Du möter ${o.namn}.)');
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
        b.write(en ? '\n(${o.namn} gives you ${a['amount']} ${vara?.en}.)' : '\n(${o.namn} ger dig ${a['amount']} ${vara?.sv}.)');
      case 'accept':
        b.write(en ? '\n(${o.namn} accepts your offer. The trade is done.)' : '\n(${o.namn} antar ditt erbjudande. Bytet är gjort.)');
      case 'decline':
        b.write(en ? '\n(${o.namn} says no to your offer.)' : '\n(${o.namn} säger nej till ditt erbjudande.)');
    }
  }
  return b.toString();
}

/// Hur repliken ser ut i talarens egen historik: citatet och (med resurser) handlingen i klamrar.
String egenReplik(Replik r, Varld v) {
  final en = v.sprak == Sprak.engelska;
  if (!v.r.resurser) return '"${r.text}"';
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
