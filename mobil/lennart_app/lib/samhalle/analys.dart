// Mätningar på samtalen: hur långt och varierat agenterna pratar, hur mycket de härmar varandra, om de
// blandar ihop namn och hur uttryck sprids mellan dem. Allt räknas fram ur texten – inget kommer från modellen.
import 'varld.dart';

const _stoppord = {
  // engelska
  'the', 'a', 'an', 'and', 'or', 'but', 'to', 'of', 'in', 'on', 'at', 'for', 'with', 'is', 'are', 'was', 'were', 'be', 'been',
  'it', 'its', "it's", 'this', 'that', 'these', 'those', 'i', "i'm", "i've", "i'll", 'me', 'my', 'you', "you're", 'your', 'we',
  "we'll", "let's", 'us', 'our', 'he', 'she', 'they', 'them', 'their', 'his', 'her', 'so', 'if', 'as', 'do', 'does', 'did', 'have',
  'has', 'had', 'will', 'would', 'can', 'could', 'should', 'just', 'not', 'no', 'yes', 'what', 'how', 'about', 'from', 'up',
  'out', 'there', 'here', 'all', 'some', 'more', 'too', 'very', 'really', 'like', 'get', 'got', 'by', 'that’s', 'it’s',
  'i’m', 'i’ve', 'let’s', 'you’re', 'one', 'also', 'any', 'now', 'then', 'than', 'when', 'well',
  // svenska
  'och', 'att', 'det', 'som', 'en', 'ett', 'är', 'på', 'för', 'med', 'av', 'till', 'jag', 'du', 'vi', 'ni', 'han', 'hon', 'hen',
  'de', 'dem', 'den', 'detta', 'så', 'om', 'men', 'eller', 'har', 'hade', 'kan', 'ska', 'vill', 'inte', 'ja', 'nej', 'mig',
  'dig', 'oss', 'min', 'din', 'vår', 'sin', 'var', 'vad', 'hur', 'här', 'där', 'nu', 'bara', 'också', 'lite', 'mycket',
};

/// Orden i en text, i gemener, utan skiljetecken.
/// Genitiv-s tas bort ("Frida's" → "frida") så att namn räknas oavsett form.
List<String> ordenI(String text) => RegExp(r"[\p{L}\p{N}'’]+", unicode: true)
    .allMatches(text.toLowerCase())
    .map((m) => m[0]!.replaceFirst(RegExp(r"['’]s$"), '').replaceAll(RegExp(r"^['’]+|['’]+$"), ''))
    .where((w) => w.isNotEmpty)
    .toList();

Set<String> _innehall(String text) => ordenI(text).where((w) => w.length > 2 && !_stoppord.contains(w)).toSet();

/// Överlapp mellan innehållsorden i två repliker: andelen av den kortare replikens innehållsord som också
/// finns i den andra (0 = inget gemensamt, 1 = alla). Repliker med färre än två innehållsord räknas inte.
double likhet(String a, String b) {
  final x = _innehall(a), y = _innehall(b);
  if (x.length < 2 || y.length < 2) return 0;
  return x.intersection(y).length / (x.length < y.length ? x.length : y.length);
}

class AgentMatning {
  final int id;
  int repliker = 0, ord = 0, fragor = 0, eko = 0, upprepningar = 0, sjalvnamn = 0, tredjePart = 0;
  final Set<String> unika = {};
  AgentMatning(this.id);
  double get medelOrd => repliker == 0 ? 0 : ord / repliker;
  double get variation => ord == 0 ? 0 : unika.length / ord;
  double andel(int n) => repliker == 0 ? 0 : n / repliker;
}

class RundMatning {
  final int runda;
  int repliker = 0, ord = 0, eko = 0, upprepningar = 0;
  RundMatning(this.runda);
  double get medelOrd => repliker == 0 ? 0 : ord / repliker;
  double get ekoAndel => repliker == 0 ? 0 : eko / repliker;
  double get upprepningsAndel => repliker == 0 ? 0 : upprepningar / repliker;
}

/// Ett uttryck (tre ord i följd) som först sades av [forst] och sedan av andra agenter.
class Spridning {
  final String fras;
  final int forst;
  final List<int> sedan;
  const Spridning(this.fras, this.forst, this.sedan);
}

class Analys {
  final List<AgentMatning> agenter;
  final List<RundMatning> rundor;
  final List<(String, int)> vanligaOrd;
  final List<Spridning> spridning;
  final int repliker, ord;
  final double eko, upprepning, sjalvnamn, tredjePart, variation;
  Analys._(this.agenter, this.rundor, this.vanligaOrd, this.spridning, this.repliker, this.ord, this.eko, this.upprepning,
      this.sjalvnamn, this.tredjePart, this.variation);

  /// Gränsen för att en replik ska räknas som eko eller upprepning.
  static const grans = 0.5;

  factory Analys.av(Varld v) {
    final ag = [for (final p in v.folk) AgentMatning(p.id)];
    final rundor = <int, RundMatning>{};
    final tidigare = <String>[]; // alla repliker hittills, för upprepning
    final ordRakning = <String, int>{};
    final allaUnika = <String>{};
    final fraser = <String, (int, List<int>)>{};
    var totalOrd = 0, totalRepliker = 0, totalEko = 0, totalUpp = 0, totalSjalv = 0, totalTredje = 0;
    final namn = [for (final p in v.folk) p.namn.toLowerCase()];
    for (final s in v.samtal) {
      String? forra;
      for (final r in s.repliker) {
        if (r.text.isEmpty) continue;
        final a = ag[r.vem];
        final rm = rundor.putIfAbsent(s.dag, () => RundMatning(s.dag));
        final w = ordenI(r.text);
        a.repliker++;
        a.ord += w.length;
        a.unika.addAll(w);
        rm.repliker++;
        rm.ord += w.length;
        totalRepliker++;
        totalOrd += w.length;
        allaUnika.addAll(w);
        if (r.text.contains('?')) a.fragor++;
        final ekoNu = forra != null && likhet(r.text, forra) >= grans;
        if (ekoNu) {
          a.eko++;
          rm.eko++;
          totalEko++;
        }
        if (tidigare.any((t) => likhet(r.text, t) >= grans)) {
          a.upprepningar++;
          rm.upprepningar++;
          totalUpp++;
        }
        final egen = namn[r.vem], motpart = namn[s.motpart(r.vem)];
        if (w.contains(egen)) {
          a.sjalvnamn++;
          totalSjalv++;
        }
        if (namn.any((n) => n != egen && n != motpart && w.contains(n))) {
          a.tredjePart++;
          totalTredje++;
        }
        for (final x in w) {
          if (x.length > 2 && !_stoppord.contains(x) && !namn.contains(x)) ordRakning[x] = (ordRakning[x] ?? 0) + 1;
        }
        for (var i = 0; i + 3 <= w.length; i++) {
          final tri = w.sublist(i, i + 3);
          if (tri.every((x) => _stoppord.contains(x) || namn.contains(x))) continue;
          final f = tri.join(' ');
          final e = fraser[f];
          if (e == null) {
            fraser[f] = (r.vem, []);
          } else if (e.$1 != r.vem && !e.$2.contains(r.vem)) {
            e.$2.add(r.vem);
          }
        }
        tidigare.add(r.text);
        forra = r.text;
      }
    }
    final vanliga = ordRakning.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final sprid = [
      for (final e in fraser.entries)
        if (e.value.$2.isNotEmpty) Spridning(e.key, e.value.$1, e.value.$2),
    ]..sort((a, b) => b.sedan.length.compareTo(a.sedan.length));
    double andel(int n) => totalRepliker == 0 ? 0 : n / totalRepliker;
    return Analys._(
      ag,
      rundor.values.toList()..sort((a, b) => a.runda.compareTo(b.runda)),
      [for (final e in vanliga.take(20)) (e.key, e.value)],
      sprid.take(12).toList(),
      totalRepliker,
      totalOrd,
      andel(totalEko),
      andel(totalUpp),
      andel(totalSjalv),
      andel(totalTredje),
      totalOrd == 0 ? 0 : allaUnika.length / totalOrd,
    );
  }

  /// Samma mätningar som JSON (följer med exporten).
  Map<String, Object?> get json => {
    'repliker': repliker,
    'ord': ord,
    'medelord_per_replik': repliker == 0 ? 0 : ord / repliker,
    'lexikal_variation': variation,
    'eko_andel': eko,
    'upprepnings_andel': upprepning,
    'sjalvnamn_andel': sjalvnamn,
    'tredje_part_andel': tredjePart,
    'grans_for_likhet': grans,
    'per_runda': [
      for (final r in rundor)
        {'runda': r.runda, 'repliker': r.repliker, 'medelord': r.medelOrd, 'eko_andel': r.ekoAndel, 'upprepnings_andel': r.upprepningsAndel},
    ],
    'vanligaste_ord': [for (final (o, n) in vanligaOrd) {'ord': o, 'antal': n}],
  };
}
