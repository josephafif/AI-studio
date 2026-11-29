// Det invånarna får veta, och hur deras svar tolkas.
//
// Systemprompten (regler + verktyg) är exakt likadan för alla invånare, så att motorn kan återanvända den
// och bara läsa den korta tur-prompten för varje ny invånare. Verktygen beskrivs i LFM2.5:s eget format
// (JSON i systemprompten), och modellen svarar med Python-liknande anrop:
//   <|tool_call_start|>[eat()]<|tool_call_end|>
// Allt hålls kort, så att en liten modell behåller sammanhanget.
import 'dart:convert';

import 'varld.dart';

Map<String, Object?> _verktyg(String namn, String beskrivning, [Map<String, (String, String)> param = const {}]) => {
  'name': namn,
  'description': beskrivning,
  'parameters': {
    'type': 'object',
    'properties': {
      for (final e in param.entries) e.key: {'type': e.value.$1, 'description': e.value.$2},
    },
    'required': param.keys.toList(),
  },
};

/// Verktygen i den ordning modellen ser dem. Parametrarnas ordning används också för anrop utan namn.
List<Map<String, Object?>> verktygsLista(Sprak s) {
  final en = s == Sprak.engelska;
  String t(String e, String v) => en ? e : v;
  return [
    _verktyg('status', t('Your coins, food, water, hunger, thirst, energy and health.', 'Dina mynt, mat, vatten, hunger, törst, energi och hälsa.')),
    _verktyg('inbox', t('Messages and trade offers sent to you.', 'Meddelanden och erbjudanden till dig.')),
    _verktyg('market', t('Market prices.', 'Marknadens priser.')),
    _verktyg('people', t('The other villagers.', 'De andra i byn.')),
    _verktyg('eat', t('Eat 1 food.', 'Ät 1 mat.')),
    _verktyg('drink', t('Drink 1 water.', 'Drick 1 vatten.')),
    _verktyg('rest', t('Rest to get energy.', 'Vila för att få energi.')),
    _verktyg('work', t('Work at your job to make goods.', 'Arbeta och tillverka varor.')),
    _verktyg('buy', t('Buy from the market.', 'Köp av marknaden.'), {
      'item': ('string', t('food or water', 'mat eller vatten')),
      'amount': ('integer', ''),
    }),
    _verktyg('sell', t('Sell to the market.', 'Sälj till marknaden.'), {
      'item': ('string', t('food or water', 'mat eller vatten')),
      'amount': ('integer', ''),
    }),
    _verktyg('offer', t('Offer a trade to a villager.', 'Erbjud någon ett byte.'), {
      'to': ('string', t('name', 'namn')),
      'give': ('string', t('food, water or coins', 'mat, vatten eller mynt')),
      'give_amount': ('integer', ''),
      'get': ('string', t('food, water or coins', 'mat, vatten eller mynt')),
      'get_amount': ('integer', ''),
    }),
    _verktyg('accept', t('Accept an offer from your inbox.', 'Anta ett erbjudande ur inkorgen.'), {'offer_id': ('integer', '')}),
    _verktyg('decline', t('Decline an offer.', 'Avböj ett erbjudande.'), {'offer_id': ('integer', '')}),
    _verktyg('give', t('Give something away.', 'Ge bort något.'), {
      'to': ('string', t('name', 'namn')),
      'item': ('string', t('food, water or coins', 'mat, vatten eller mynt')),
      'amount': ('integer', ''),
    }),
    _verktyg('say', t('Say something to one villager or to everyone.', 'Säg något till en person eller till alla.'), {
      'to': ('string', t('name or everyone', 'namn eller alla')),
      'text': ('string', t('short message', 'kort meddelande')),
    }),
  ];
}

/// Reglerna och verktygen – samma för alla invånare.
String systemPrompt(Regler r, Sprak s) {
  final lista = jsonEncode(verktygsLista(s));
  if (s == Sprak.engelska) {
    return 'You live in a small village. Every villager is a separate person who makes their own choices.\n'
        'How the village works:\n'
        '- Every hour you get hungrier (+${r.hungerPerTimme}) and thirstier (+${r.torstPerTimme}) and lose ${r.energiPerTimme} energy. '
        'Hunger or thirst at 100 hurts your health. At 0 health you die.\n'
        '- eat uses 1 food (hunger -${r.matMotHunger}). drink uses 1 water (thirst -${r.vattenMotTorst}). rest gives ${r.vilaGerEnergi} energy. '
        'work costs ${r.arbeteKostar} energy: a farmer makes ${r.bondeSkord} food, a water carrier makes ${r.vattenbarareSkord} water.\n'
        '- The market sells food for ${r.matKop} and water for ${r.vattenKop} coins, and buys food for ${r.matSalj} and water for ${r.vattenSalj} coin. '
        'Villagers can trade with each other at any price they agree on.\n'
        '- On your turn you may look with status, inbox, market and people, then you do exactly ONE action: '
        'eat, drink, rest, work, buy, sell, offer, accept, decline, give or say.\n'
        '- The village checks every action. Only actions can change your coins, goods and needs.\n'
        'List of tools: $lista';
  }
  return 'Du bor i en liten by. Varje invånare är en egen person som fattar egna beslut.\n'
      'Så fungerar byn:\n'
      '- Varje timme blir du hungrigare (+${r.hungerPerTimme}) och törstigare (+${r.torstPerTimme}) och förlorar ${r.energiPerTimme} energi. '
      'Hunger eller törst på 100 skadar hälsan. Vid hälsa 0 dör du.\n'
      '- eat tar 1 mat (hunger -${r.matMotHunger}). drink tar 1 vatten (törst -${r.vattenMotTorst}). rest ger ${r.vilaGerEnergi} energi. '
      'work kostar ${r.arbeteKostar} energi: en bonde får ${r.bondeSkord} mat, en vattenbärare får ${r.vattenbarareSkord} vatten.\n'
      '- Marknaden säljer mat för ${r.matKop} och vatten för ${r.vattenKop} mynt, och köper mat för ${r.matSalj} och vatten för ${r.vattenSalj} mynt. '
      'Invånarna kan byta med varandra till vilket pris de kommer överens om.\n'
      '- På din tur får du titta med status, inbox, market och people, och sedan gör du exakt EN handling: '
      'eat, drink, rest, work, buy, sell, offer, accept, decline, give eller say.\n'
      '- Byn kontrollerar varje handling. Bara handlingar kan ändra dina mynt, varor och behov.\n'
      'List of tools: $lista';
}

/// Den korta prompten för en invånares tur: vem hen är, vad som hänt nyss och vad som väntar.
String turPrompt(Varld v, Invanare p) {
  final s = v.sprak;
  final en = s == Sprak.engelska;
  final minne = p.minne.length > 4 ? p.minne.sublist(p.minne.length - 4) : p.minne;
  final olasta = v.olastaMeddelanden(p.id), erb = v.oppnaErbjudandenTill(p.id);
  final b = StringBuffer();
  if (en) {
    b.writeln('You are ${p.namn}, a ${p.yrke.en}. Personality: ${personligheter[p.personlighet].en}. Your goal: ${malLista[p.mal].en}.');
    b.writeln('Now: ${Varld.clock(v.timme)}.');
    if (minne.isNotEmpty) {
      b.writeln('Recently:');
      for (final (t, m) in minne) {
        b.writeln('- ${Varld.clock(t).split(', ').last} ${m.en}');
      }
    }
    if (olasta > 0 || erb > 0) {
      b.writeln('You have ${olasta == 1 ? '1 new message' : '$olasta new messages'} and ${erb == 1 ? '1 trade offer' : '$erb trade offers'} (use inbox).');
    }
    b.write('It is your turn. Look at your situation with tools, then do one action.');
  } else {
    b.writeln('Du är ${p.namn}, ${p.yrke.sv}. Personlighet: ${personligheter[p.personlighet].sv}. Ditt mål: ${malLista[p.mal].sv}.');
    b.writeln('Nu: ${Varld.klockslag(v.timme)}.');
    if (minne.isNotEmpty) {
      b.writeln('Nyss:');
      for (final (t, m) in minne) {
        b.writeln('- kl ${((t + 8) % 24).toString().padLeft(2, '0')}.00 ${m.sv}');
      }
    }
    if (olasta > 0 || erb > 0) b.writeln('Du har $olasta nya meddelanden och $erb erbjudanden (använd inbox).');
    b.write('Det är din tur. Se efter hur du har det med verktygen och gör sedan en handling.');
  }
  return b.toString();
}

/// Påminnelsen när modellen svarar utan att använda något verktyg.
String paminnelse(Sprak s) => s == Sprak.engelska ? 'Use a tool now to do one action.' : 'Använd ett verktyg nu och gör en handling.';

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
