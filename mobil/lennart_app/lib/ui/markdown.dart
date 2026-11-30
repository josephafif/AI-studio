// Formaterad text från modellerna (Markdown): rubriker, listor, citat, kodblock, tabeller, linjer och i
// texten fet, kursiv, `kod`, genomstruken och länkar. Egen tolkning i stället för ett paket: den tål text som
// strömmar in (en ofullständig ** visas som den är tills den stängs), följer appens tema och kan skriva fram
// texten tecken för tecken utan att layouten hoppar ([MarkdownText.andel]).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

// ───────────────────────────────────────────── modellen

/// En bit text med sina stilar.
class Bit {
  final String text;
  final bool fet, kursiv, kod, genom, lank;
  const Bit(this.text, {this.fet = false, this.kursiv = false, this.kod = false, this.genom = false, this.lank = false});
  Bit med(String t) => Bit(t, fet: fet, kursiv: kursiv, kod: kod, genom: genom, lank: lank);
}

sealed class Block {}

class Stycke extends Block {
  final List<Bit> bitar;
  Stycke(this.bitar);
}

class Rubrik extends Block {
  final int niva;
  final List<Bit> bitar;
  Rubrik(this.niva, this.bitar);
}

class Punkt {
  final int niva;
  final String? nummer; // "1." för numrerade listor, annars null
  final List<Bit> bitar;
  Punkt(this.niva, this.nummer, this.bitar);
}

class Lista extends Block {
  final List<Punkt> punkter;
  Lista(this.punkter);
}

class Citat extends Block {
  final List<Block> block;
  Citat(this.block);
}

class Kodblock extends Block {
  final String sprak, kod;
  Kodblock(this.sprak, this.kod);
}

class Tabell extends Block {
  final List<List<Bit>> huvud;
  final List<List<List<Bit>>> rader;
  final List<TextAlign> justering;
  Tabell(this.huvud, this.rader, this.justering);
}

class Linje extends Block {}

// ───────────────────────────────────────────── tolkning

final _rubrik = RegExp(r'^(#{1,6})\s+(.*?)\s*#*\s*$');
final _linje = RegExp(r'^\s{0,3}([-*_])(\s*\1){2,}\s*$');
final _punkt = RegExp(r'^(\s*)([-*+•]|\d{1,3}[.)])\s+(.*)$');
final _staket = RegExp(r'^\s*(```|~~~)\s*([\w+#.-]*)');
final _tabellSkiljare = RegExp(r'^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$');

/// Delar texten i block.
List<Block> tolkaMarkdown(String text) {
  final rader = text.replaceAll('\r\n', '\n').split('\n');
  final ut = <Block>[];
  var i = 0;
  final stycke = <String>[];
  void avslutaStycke() {
    if (stycke.isEmpty) return;
    ut.add(Stycke(tolkaRad(stycke.join('\n'))));
    stycke.clear();
  }

  while (i < rader.length) {
    final rad = rader[i];
    final s = _staket.firstMatch(rad);
    if (s != null) {
      avslutaStycke();
      final stang = s[1]!;
      final kod = <String>[];
      i++;
      while (i < rader.length && !rader[i].trimLeft().startsWith(stang)) {
        kod.add(rader[i]);
        i++;
      }
      i++; // stängande staket (saknas det medan texten strömmar in tas resten som kod)
      ut.add(Kodblock(s[2] ?? '', kod.join('\n')));
      continue;
    }
    if (rad.trim().isEmpty) {
      avslutaStycke();
      i++;
      continue;
    }
    final r = _rubrik.firstMatch(rad);
    if (r != null) {
      avslutaStycke();
      ut.add(Rubrik(r[1]!.length, tolkaRad(r[2]!)));
      i++;
      continue;
    }
    if (_linje.hasMatch(rad) && stycke.isEmpty) {
      ut.add(Linje());
      i++;
      continue;
    }
    if (rad.contains('|') && i + 1 < rader.length && _tabellSkiljare.hasMatch(rader[i + 1]) && rader[i + 1].contains('-')) {
      avslutaStycke();
      final huvud = _celler(rad);
      final just = [
        for (final c in _celler(rader[i + 1]))
          c.startsWith(':') && c.endsWith(':')
              ? TextAlign.center
              : c.endsWith(':')
              ? TextAlign.right
              : TextAlign.left,
      ];
      i += 2;
      final kropp = <List<List<Bit>>>[];
      while (i < rader.length && rader[i].contains('|') && rader[i].trim().isNotEmpty) {
        kropp.add([for (final c in _celler(rader[i])) tolkaRad(c)]);
        i++;
      }
      ut.add(Tabell([for (final c in huvud) tolkaRad(c)], kropp, just));
      continue;
    }
    if (rad.trimLeft().startsWith('>')) {
      avslutaStycke();
      final inne = <String>[];
      while (i < rader.length && rader[i].trimLeft().startsWith('>')) {
        inne.add(rader[i].trimLeft().substring(1).replaceFirst(RegExp(r'^ '), ''));
        i++;
      }
      ut.add(Citat(tolkaMarkdown(inne.join('\n'))));
      continue;
    }
    final p = _punkt.firstMatch(rad);
    if (p != null && !(stycke.isNotEmpty && RegExp(r'^\d').hasMatch(p[2]!))) {
      avslutaStycke();
      final punkter = <Punkt>[];
      final basIndrag = p[1]!.length;
      while (i < rader.length) {
        final q = _punkt.firstMatch(rader[i]);
        if (q != null) {
          final indrag = (q[1]!.replaceAll('\t', '    ').length - basIndrag).clamp(0, 12);
          final tecken = q[2]!;
          punkter.add(Punkt(indrag ~/ 2, RegExp(r'^\d').hasMatch(tecken) ? tecken.replaceAll(')', '.') : null, tolkaRad(q[3]!)));
          i++;
        } else if (rader[i].trim().isNotEmpty && rader[i].startsWith(RegExp(r'\s{2,}')) && punkter.isNotEmpty) {
          // fortsättning på föregående punkt
          final forra = punkter.removeLast();
          punkter.add(Punkt(forra.niva, forra.nummer, [...forra.bitar, const Bit('\n'), ...tolkaRad(rader[i].trim())]));
          i++;
        } else {
          break;
        }
      }
      ut.add(Lista(punkter));
      continue;
    }
    stycke.add(rad);
    i++;
  }
  avslutaStycke();
  return ut;
}

List<String> _celler(String rad) {
  var t = rad.trim();
  if (t.startsWith('|')) t = t.substring(1);
  if (t.endsWith('|')) t = t.substring(0, t.length - 1);
  return [for (final c in t.split('|')) c.trim()];
}

bool _ordtecken(String c) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(c);

/// Tolkar stilarna i en rad (eller ett stycke): **fet**, *kursiv*, `kod`, ~~genomstruken~~ och [länk](url).
/// En markering utan slut visas som vanlig text.
List<Bit> tolkaRad(String text, [Bit stil = const Bit('')]) {
  final ut = <Bit>[];
  final b = StringBuffer();
  void spara() {
    if (b.isNotEmpty) {
      ut.add(stil.med(b.toString()));
      b.clear();
    }
  }

  var i = 0;
  while (i < text.length) {
    final c = text[i];
    final rest = text.substring(i);
    // Kod: `…` (allt inuti är bokstavligt)
    if (c == '`') {
      final n = RegExp(r'^`+').firstMatch(rest)![0]!.length;
      final slut = text.indexOf('`' * n, i + n);
      if (slut > i + n - 1 && slut > i) {
        spara();
        ut.add(Bit(text.substring(i + n, slut).trim(), fet: stil.fet, kursiv: stil.kursiv, kod: true, genom: stil.genom));
        i = slut + n;
        continue;
      }
    }
    // Fet: **…** eller __…__
    if ((rest.startsWith('**') || rest.startsWith('__')) && i + 2 < text.length && text[i + 2].trim().isNotEmpty) {
      final m = rest.substring(0, 2);
      var slut = text.indexOf(m, i + 2);
      // "***" stänger en kursiv inuti fetstilen först: fetstilen tar de två sista.
      while (slut >= 0 && slut + 2 < text.length && text[slut + 2] == m[0]) {
        slut++;
      }
      if (slut > i + 2 && text[slut - 1].trim().isNotEmpty && (m == '**' || slut + 2 >= text.length || !_ordtecken(text[slut + 2]))) {
        spara();
        ut.addAll(tolkaRad(text.substring(i + 2, slut),
            Bit('', fet: true, kursiv: stil.kursiv, genom: stil.genom, lank: stil.lank)));
        i = slut + 2;
        continue;
      }
    }
    // Genomstruken: ~~…~~
    if (rest.startsWith('~~')) {
      final slut = text.indexOf('~~', i + 2);
      if (slut > i + 2) {
        spara();
        ut.addAll(tolkaRad(text.substring(i + 2, slut),
            Bit('', fet: stil.fet, kursiv: stil.kursiv, genom: true, lank: stil.lank)));
        i = slut + 2;
        continue;
      }
    }
    // Kursiv: *…* eller _…_ (understreck bara utanför ord, så att filnamn_med_understreck klarar sig)
    if ((c == '*' || c == '_') && i + 1 < text.length && text[i + 1].trim().isNotEmpty && text[i + 1] != c &&
        (c == '*' || i == 0 || !_ordtecken(text[i - 1]))) {
      var slut = i + 1;
      while (true) {
        slut = text.indexOf(c, slut);
        if (slut < 0) break;
        final dubbel = slut + 1 < text.length && text[slut + 1] == c;
        if (!dubbel && text[slut - 1].trim().isNotEmpty && (c == '*' || slut + 1 >= text.length || !_ordtecken(text[slut + 1]))) break;
        slut += dubbel ? 2 : 1;
      }
      if (slut > i + 1) {
        spara();
        ut.addAll(tolkaRad(text.substring(i + 1, slut),
            Bit('', fet: stil.fet, kursiv: true, genom: stil.genom, lank: stil.lank)));
        i = slut + 1;
        continue;
      }
    }
    // Länk: [text](url)
    if (c == '[') {
      final m = RegExp(r'^\[([^\]\n]+)\]\(([^)\s]+)\)').firstMatch(rest);
      if (m != null) {
        spara();
        ut.addAll(tolkaRad(m[1]!, Bit('', fet: stil.fet, kursiv: stil.kursiv, genom: stil.genom, lank: true)));
        i += m[0]!.length;
        continue;
      }
    }
    // Escapade tecken: \* \_ \` osv.
    if (c == '\\' && i + 1 < text.length && r'\`*_{}[]()#+-.!~|>'.contains(text[i + 1])) {
      b.write(text[i + 1]);
      i += 2;
      continue;
    }
    b.write(c);
    i++;
  }
  spara();
  return ut;
}

/// Antal synliga tecken i blocken (för framskrivningen).
int synligLangd(List<Block> block) {
  var n = 0;
  int bitar(List<Bit> l) => l.fold(0, (s, b) => s + b.text.length);
  for (final b in block) {
    n += switch (b) {
      Stycke(:final bitar) || Rubrik(:final bitar) => bitar.fold(0, (s, x) => s + x.text.length),
      Lista(:final punkter) => punkter.fold(0, (s, p) => s + bitar(p.bitar) + 2),
      Citat(:final block) => synligLangd(block),
      Kodblock(:final kod) => kod.length,
      Tabell(:final huvud, :final rader) =>
        huvud.fold(0, (s, c) => s + bitar(c)) + rader.fold(0, (s, r) => s + r.fold(0, (t, c) => t + bitar(c))),
      Linje() => 1,
    };
  }
  return n;
}

// ───────────────────────────────────────────── visning

class MarkdownText extends StatelessWidget {
  final String text;
  final TextStyle style;

  /// Framskrivning: hur stor andel av texten som syns (0–1). Resten tar plats men är osynlig. null = allt.
  final double? andel;

  /// Visas direkt efter sista tecknet (t.ex. markören medan svaret skrivs).
  final Widget? svans;

  /// Tätare (tänkrutan).
  final bool kompakt;

  const MarkdownText({super.key, required this.text, required this.style, this.andel, this.svans, this.kompakt = false});

  @override
  Widget build(BuildContext context) {
    final (block, total) = _tolkad(text);
    final r = _Ritare(context, style, andel == null ? null : (total * andel!.clamp(0.0, 1.0)).round(), kompakt);
    final barn = <Widget>[];
    for (var i = 0; i < block.length; i++) {
      if (i > 0) barn.add(SizedBox(height: kompakt ? 6 : 10));
      barn.add(r.block(block[i], sista: i == block.length - 1 ? svans : null));
    }
    if (block.isEmpty && svans != null) barn.add(svans!);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: barn);
  }
}

// Framskrivningen och strömmen bygger om samma text många gånger i sekunden: spara de senaste tolkningarna.
final _minne = <String, (List<Block>, int)>{};
(List<Block>, int) _tolkad(String text) {
  final hit = _minne.remove(text);
  if (hit != null) return _minne[text] = hit;
  final block = tolkaMarkdown(text);
  final r = (block, synligLangd(block));
  _minne[text] = r;
  if (_minne.length > 48) _minne.remove(_minne.keys.first);
  return r;
}

class _Ritare {
  final BuildContext context;
  final TextStyle bas;
  final int? synliga;
  final bool kompakt;
  int _skrivna = 0;
  _Ritare(this.context, this.bas, this.synliga, this.kompakt);

  AppColors get c => context.c;

  TextStyle _stil(Bit b, TextStyle s) {
    var t = s;
    if (b.fet) t = t.copyWith(fontWeight: FontWeight.w700);
    if (b.kursiv) t = t.copyWith(fontStyle: FontStyle.italic);
    if (b.genom) t = t.copyWith(decoration: TextDecoration.lineThrough);
    if (b.lank) t = t.copyWith(color: c.accent, decoration: TextDecoration.underline, decorationColor: c.accent);
    if (b.kod) {
      t = mono.copyWith(
        fontSize: (s.fontSize ?? 15) * 0.88,
        color: s.color,
        fontWeight: t.fontWeight,
        backgroundColor: c.bubble,
      );
    }
    return t;
  }

  /// Texten, uppdelad i synligt och osynligt (framskrivning).
  List<InlineSpan> _text(String text, TextStyle s) {
    final kvar = synliga == null ? text.length : (synliga! - _skrivna).clamp(0, text.length);
    _skrivna += text.length;
    if (kvar >= text.length) return [TextSpan(text: text, style: s)];
    return [
      if (kvar > 0) TextSpan(text: text.substring(0, kvar), style: s),
      TextSpan(text: text.substring(kvar), style: s.copyWith(color: Colors.transparent, backgroundColor: Colors.transparent)),
    ];
  }

  Widget _rad(List<Bit> bitar, TextStyle s, {Widget? sista, TextAlign justering = TextAlign.start}) => Text.rich(
    TextSpan(children: [
      for (final b in bitar) ..._text(b.text, _stil(b, s)),
      if (sista != null) WidgetSpan(alignment: PlaceholderAlignment.middle, child: sista),
    ]),
    textAlign: justering,
  );

  Widget block(Block b, {Widget? sista}) {
    final storlek = bas.fontSize ?? 15;
    switch (b) {
      case Stycke(:final bitar):
        return _rad(bitar, bas, sista: sista);
      case Rubrik(:final niva, :final bitar):
        final f = switch (niva) {
          1 => 1.4,
          2 => 1.25,
          3 => 1.12,
          _ => 1.0,
        };
        return Padding(
          padding: EdgeInsets.only(top: kompakt ? 2 : 4),
          child: _rad(bitar, (niva <= 2 ? serif : bas).copyWith(
            color: bas.color,
            fontSize: storlek * f,
            fontWeight: FontWeight.w700,
            height: 1.3,
          ), sista: sista),
        );
      case Lista(:final punkter):
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < punkter.length; i++)
              Padding(
                padding: EdgeInsets.only(left: 4.0 + punkter[i].niva * 18, top: i == 0 ? 0 : (kompakt ? 2 : 4)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: punkter[i].nummer != null ? 26 : 16,
                      child: Text.rich(
                        TextSpan(children: _text(
                          punkter[i].nummer ?? const ['•', '–', '·'][punkter[i].niva % 3],
                          bas.copyWith(color: punkter[i].nummer != null ? bas.color : c.muted, fontWeight: FontWeight.w600),
                        )),
                      ),
                    ),
                    Expanded(child: _rad(punkter[i].bitar, bas, sista: i == punkter.length - 1 ? sista : null)),
                  ],
                ),
              ),
          ],
        );
      case Citat(:final block):
        final inne = _Ritare(context, bas.copyWith(color: c.muted), synliga == null ? null : synliga! - _skrivna, kompakt);
        final w = Container(
          padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: c.accent.withValues(alpha: 0.6), width: 3))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < block.length; i++) ...[
                if (i > 0) const SizedBox(height: 6),
                inne.block(block[i], sista: i == block.length - 1 ? sista : null),
              ],
            ],
          ),
        );
        _skrivna += inne._skrivna;
        return w;
      case Kodblock(:final sprak, :final kod):
        final spans = _text(kod, mono.copyWith(color: bas.color, fontSize: storlek * 0.86, height: 1.45));
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(color: c.bubble, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.stroke)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 2, 0),
                child: Row(
                  children: [
                    Text(sprak.isEmpty ? 'kod' : sprak, style: TextStyle(color: c.muted, fontSize: 12)),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Kopiera koden',
                      visualDensity: VisualDensity.compact,
                      iconSize: 16,
                      icon: Icon(Icons.copy_rounded, color: c.muted),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: kod));
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Koden är kopierad')));
                      },
                    ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Text.rich(TextSpan(children: [
                  ...spans,
                  if (sista != null) WidgetSpan(alignment: PlaceholderAlignment.middle, child: sista),
                ])),
              ),
            ],
          ),
        );
      case Tabell(:final huvud, :final rader, :final justering):
        final n = huvud.length;
        TextAlign just(int k) => k < justering.length ? justering[k] : TextAlign.left;
        Widget cell(List<Bit> bitar, int k, {bool fet = false, Widget? sist}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: _rad(bitar, fet ? bas.copyWith(fontWeight: FontWeight.w700) : bas, justering: just(k), sista: sist),
        );
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder.all(color: c.stroke, borderRadius: BorderRadius.circular(8)),
            children: [
              TableRow(
                decoration: BoxDecoration(color: c.bubble),
                children: [for (var k = 0; k < n; k++) cell(huvud[k], k, fet: true)],
              ),
              for (var r = 0; r < rader.length; r++)
                TableRow(children: [
                  for (var k = 0; k < n; k++)
                    cell(k < rader[r].length ? rader[r][k] : const [], k,
                        sist: r == rader.length - 1 && k == n - 1 ? sista : null),
                ]),
            ],
          ),
        );
      case Linje():
        _skrivna += 1;
        return Divider(color: c.stroke, height: 12, thickness: 1);
    }
  }
}
