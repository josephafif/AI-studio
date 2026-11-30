// Samhälle: ett forskningsläge där likadana språkmodellsagenter (LFM2.5) möts två och två och pratar med
// varandra. Användaren observerar och mäter – startar, pausar, tar en replik i taget, börjar ett nytt
// experiment och exporterar datan. Agenterna styrs aldrig härifrån.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/catalog.dart';
import '../core/engine.dart';
import '../samhalle/analys.dart';
import '../samhalle/motorhjarna.dart';
import '../samhalle/simulering.dart';
import '../samhalle/varld.dart';
import 'theme.dart';

/// Modeller som kan driva agenterna (LFM2- och LFM3-familjerna, som följer chattmallen).
bool kanDrivaSamhalle(ModelInfo m) => const {'lfm2', 'lfm3'}.contains(m.json['arkitektur']);

/// Experimentet lever kvar (pausat) när skärmen stängs, så att man kan gå tillbaka till det.
class _Kvar {
  static Simulering? sim;
  static String? modellId;
}

const _guld = Color(0xFFFFC857);
const _orange = Color(0xFFFF9F5A);

Color _farg(int id) => HSLColor.fromAHSL(1, (id * 67 + 20) % 360, 0.65, 0.6).toColor();
String _versal(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String _procent(double x) => '${(x * 100).round()} %';

class SamhalleScreen extends StatefulWidget {
  final LennartEngine engine;
  final Catalog catalog;
  final Simulering? sim; // tester: ett färdigt experiment med låtsashjärna
  const SamhalleScreen({super.key, required this.engine, required this.catalog, this.sim});
  @override
  State<SamhalleScreen> createState() => _SamhalleScreenState();
}

class _SamhalleScreenState extends State<SamhalleScreen> {
  late final List<ModelInfo> _kompatibla = widget.catalog.models.where(kanDrivaSamhalle).toList();
  late Simulering _sim;
  StreamSubscription<void>? _sub;
  ModelInfo? _modell;
  bool _laddar = false;
  String? _laddfel;
  int? _vald; // agenten som visas under Hjärna

  @override
  void initState() {
    super.initState();
    _modell = _kompatibla.where((m) => m.id == _Kvar.modellId).firstOrNull ?? _kompatibla.firstOrNull;
    _sim = widget.sim ?? (_Kvar.sim ??= Simulering(MotorHjarna(widget.engine)));
    _sub = _sim.andringar.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sim.pausa(); // experimentet står still medan man är någon annanstans
    _sub?.cancel();
    super.dispose();
  }

  void _toast(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<bool> _ladda() async {
    final m = _modell;
    if (widget.sim != null) return true;
    if (m == null) return false;
    if (widget.engine.loadedId == m.id) return true;
    setState(() {
      _laddar = true;
      _laddfel = null;
    });
    try {
      await widget.engine.load(m.id, widget.catalog.modelPath(m), widget.catalog.tokenizerPath(m));
      _Kvar.modellId = m.id;
      return true;
    } catch (e) {
      _laddfel = 'Kunde inte läsa in ${m.name}: $e';
      return false;
    } finally {
      if (mounted) setState(() => _laddar = false);
    }
  }

  Future<void> _startaPausa() async {
    if (_sim.kor) {
      _sim.pausa();
      return;
    }
    if (await _ladda()) unawaited(_sim.starta());
  }

  Future<void> _steg() async {
    if (_sim.kor || _sim.upptagen) return;
    if (await _ladda()) await _sim.steg();
  }

  Future<void> _nytt() async {
    final svar = await showDialog<(Installningar, ModelInfo?)>(
      context: context,
      builder: (_) => _NyttExperiment(inst: _sim.inst, modeller: _kompatibla, modell: _modell),
    );
    if (svar == null) return;
    setState(() {
      _modell = svar.$2;
      _vald = null;
      _laddfel = null;
    });
    _sim.aterstall(svar.$1);
  }

  /// Sparar experimentet som JSON (allt) och CSV (en rad per replik).
  Future<void> _exportera() async {
    final json = const JsonEncoder.withIndent('  ').convert(_sim.exportera(modell: _modell?.id));
    final csv = _sim.exporteraCsv();
    final namn = 'samhalle-${DateTime.now().toIso8601String().substring(0, 16).replaceAll(':', '')}';
    try {
      if (Catalog.isDesktop) {
        final plats = await getSaveLocation(
          suggestedName: '$namn.json',
          acceptedTypeGroups: const [XTypeGroup(label: 'JSON', extensions: ['json'])],
        );
        if (plats == null) return;
        final bas = plats.path.replaceFirst(RegExp(r'\.json$', caseSensitive: false), '');
        await File('$bas.json').writeAsString(json);
        await File('$bas.csv').writeAsString(csv);
        _toast('Sparat: $bas.json och .csv');
      } else {
        final rot = Platform.isAndroid ? (await getExternalStorageDirectory()) : null;
        final mapp = Directory('${(rot ?? await getApplicationDocumentsDirectory()).path}${Platform.pathSeparator}Lennart-experiment');
        await mapp.create(recursive: true);
        await File('${mapp.path}${Platform.pathSeparator}$namn.json').writeAsString(json);
        await File('${mapp.path}${Platform.pathSeparator}$namn.csv').writeAsString(csv);
        await Clipboard.setData(ClipboardData(text: json));
        _toast('Sparat i ${mapp.path} och kopierat som JSON');
      }
    } catch (e) {
      _toast('Kunde inte spara: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (_kompatibla.isEmpty && widget.sim == null) return _ingenModell(c);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final resurser = _sim.varld.r.resurser;
    final flikar = [
      const Tab(text: 'Samtal'),
      const Tab(text: 'Analys'),
      const Tab(text: 'Nätverk'),
      if (!wide) const Tab(text: 'Agenter'),
      if (resurser) const Tab(text: 'Resurser'),
      if (resurser) const Tab(text: 'Händelser'),
      const Tab(text: 'Hjärna'),
    ];
    final analys = Analys.av(_sim.varld);
    final vyer = [
      _SamtalsVy(sim: _sim),
      _AnalysVy(varld: _sim.varld, a: analys),
      _Natverksvy(varld: _sim.varld),
      if (!wide) _agenter(),
      if (resurser) _Ekonomi(varld: _sim.varld),
      if (resurser) _HandelseLista(varld: _sim.varld),
      _Hjarnvy(sim: _sim, vald: _vald, onVal: (id) => setState(() => _vald = id)),
    ];
    final tabbar = TabBar(
      tabs: flikar,
      isScrollable: !wide,
      tabAlignment: wide ? TabAlignment.fill : TabAlignment.start,
      labelColor: c.text,
      unselectedLabelColor: c.muted,
      indicatorColor: c.accent,
      dividerColor: c.stroke,
    );
    final flikvy = Column(children: [tabbar, Expanded(child: TabBarView(children: vyer))]);
    return DefaultTabController(
      length: flikar.length,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _topp(c),
              _siffror(c, analys),
              if (_laddfel != null || _sim.fel != null) _felruta(c, _laddfel ?? 'Modellen svarade inte: ${_sim.fel}'),
              Expanded(
                child: wide
                    ? Row(
                        children: [
                          SizedBox(width: 340, child: _agenter()),
                          VerticalDivider(width: 1, thickness: 1, color: c.stroke),
                          Expanded(child: flikvy),
                        ],
                      )
                    : flikvy,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ingenModell(AppColors c) => Scaffold(
    appBar: AppBar(backgroundColor: c.bg, title: const Text('Samhälle')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.groups_2_outlined, size: 48, color: c.muted),
            const SizedBox(height: 16),
            Text('Ingen modell kan driva agenterna än', style: serif.copyWith(color: c.text, fontSize: 22)),
            const SizedBox(height: 10),
            Text(
              'Agenterna drivs av LFM2.5. Importera LFM2.5-350M som .lennart-fil under modellerna i chatten och öppna Samhälle igen.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _topp(AppColors c) {
    final v = _sim.varld;
    final levande = v.levande.length;
    final status = _laddar
        ? 'Läser in ${_modell?.name ?? 'modellen'}…'
        : (_sim.kor || _sim.upptagen ? _sim.lage : (levande == 0 ? 'Alla har dött' : 'Pausad · ${_sim.lage}'));
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 10, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(tooltip: 'Tillbaka', icon: Icon(Icons.arrow_back_rounded, color: c.text), onPressed: () => Navigator.pop(context)),
              Expanded(child: Text('Samhälle', style: serif.copyWith(color: c.text, fontSize: 22, fontWeight: FontWeight.w600))),
              IconButton(
                tooltip: 'Exportera data (JSON och CSV)',
                icon: Icon(Icons.download_rounded, color: c.text),
                onPressed: v.samtal.isEmpty ? null : _exportera,
              ),
              IconButton(tooltip: 'Nytt experiment', icon: Icon(Icons.restart_alt_rounded, color: c.text), onPressed: _laddar ? null : _nytt),
              IconButton(
                tooltip: 'En replik',
                icon: Icon(Icons.skip_next_rounded, color: c.text),
                onPressed: _laddar || _sim.kor || _sim.upptagen || levande == 0 ? null : _steg,
              ),
              const SizedBox(width: 4),
              FilledButton.icon(
                onPressed: _laddar || (levande == 0 && !_sim.kor) ? null : _startaPausa,
                style: FilledButton.styleFrom(backgroundColor: c.accent, foregroundColor: Palette.ink),
                icon: Icon(_sim.kor ? Icons.pause_rounded : Icons.play_arrow_rounded),
                label: Text(_sim.kor ? 'Pausa' : 'Starta'),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 48, right: 8),
            child: Text(
              '${v.r.scenario.namn} · ${v.folk.length} agenter · frö ${v.fro} · $status',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.muted, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _siffror(AppColors c, Analys a) {
    final v = _sim.varld;
    final perReplik = _sim.modellRepliker == 0 ? null : _sim.modellSekunder / _sim.modellRepliker;
    Widget chip(IconData i, Color f, String t, String tip) => Tooltip(
      message: tip,
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: c.bubble, borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(i, size: 15, color: f),
            const SizedBox(width: 6),
            Text(t, style: TextStyle(color: c.text, fontSize: 13, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        children: [
          chip(Icons.forum_outlined, c.accent, '${v.samtal.length} samtal', 'Antal samtal'),
          chip(Icons.chat_bubble_outline_rounded, Palette.cyan, '${a.repliker} repliker', 'Antal repliker'),
          chip(Icons.short_text_rounded, Palette.violet, '${a.repliker == 0 ? 0 : (a.ord / a.repliker).toStringAsFixed(1)} ord/replik', 'Medellängd'),
          chip(Icons.repeat_rounded, _orange, 'eko ${_procent(a.eko)}', 'Andel repliker där minst hälften av innehållsorden finns i motpartens förra replik'),
          if (v.r.resurser) ...[
            chip(Icons.handshake_outlined, Palette.violet, '${v.folk.fold(0, (s, p) => s + p.affarer) ~/ 2} byten', 'Genomförda byten'),
            chip(Icons.block_rounded, Palette.danger, '${v.folk.fold(0, (s, p) => s + p.stoppade)} stoppade', 'Handlingar som världen stoppade'),
          ],
          if (perReplik != null) chip(Icons.speed_rounded, c.muted, '${perReplik.toStringAsFixed(1)} s/replik', 'Modellens tid per replik'),
        ],
      ),
    );
  }

  Widget _felruta(AppColors c, String text) => Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(14, 4, 14, 4),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: Palette.danger.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
    child: Text(text, style: const TextStyle(color: Palette.danger, fontSize: 13)),
  );

  Widget _agenter() {
    final v = _sim.varld;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
      itemCount: v.folk.length + 1,
      itemBuilder: (_, i) {
        if (i == v.folk.length) return _OmExperimentet(r: v.r, inst: _sim.inst);
        final p = v.folk[i];
        return _AgentKort(
          p: p,
          varld: v,
          pratar: _sim.talarNu == p.id,
          vald: _vald == p.id,
          onTap: () {
            setState(() => _vald = p.id);
            final tc = DefaultTabController.maybeOf(context);
            tc?.animateTo(tc.length - 1);
          },
        );
      },
    );
  }
}

// ───────────────────────────────────────────── samtalen

class _SamtalsVy extends StatelessWidget {
  final Simulering sim;
  const _SamtalsVy({required this.sim});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final v = sim.varld;
    final lista = v.samtal.reversed.take(80).toList();
    if (lista.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Text(
            'Tryck på Starta. I varje runda möts agenterna två och två och pratar med varandra. '
            'De har samma instruktioner och inga tilldelade roller – bara namnen skiljer dem åt.',
            textAlign: TextAlign.center,
            style: TextStyle(color: c.muted),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      itemCount: lista.length,
      itemBuilder: (_, i) => _SamtalsKort(s: lista[i], varld: v, pratar: identical(lista[i], sim.aktivt) ? sim.talarNu : null),
    );
  }
}

class _SamtalsKort extends StatelessWidget {
  final Samtal s;
  final Varld varld;
  final int? pratar;
  const _SamtalsKort({required this.s, required this.varld, required this.pratar});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final a = varld.folk[s.a], b = varld.folk[s.b];
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pratar != null ? c.accent.withValues(alpha: 0.6) : c.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${varld.r.resurser ? 'Dag' : 'Runda'} ${s.dag} · samtal ${s.id} · ${a.namn} och ${b.namn}',
            style: TextStyle(color: c.muted, fontSize: 12.5),
          ),
          const SizedBox(height: 8),
          for (final r in s.repliker) _Bubbla(r: r, varld: varld, hoger: r.vem == s.b),
          if (pratar != null) _Skriver(namn: varld.folk[pratar!].namn, farg: _farg(pratar!), hoger: pratar == s.b),
          if (s.slut && s.repliker.isEmpty) Text('Inget sades.', style: TextStyle(color: c.muted, fontSize: 13)),
        ],
      ),
    );
  }
}

class _Bubbla extends StatelessWidget {
  final Replik r;
  final Varld varld;
  final bool hoger;
  const _Bubbla({required this.r, required this.varld, required this.hoger});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final p = varld.folk[r.vem];
    final f = _farg(p.id);
    final avatar = CircleAvatar(
      radius: 13,
      backgroundColor: f.withValues(alpha: 0.2),
      child: Text(p.namn[0], style: TextStyle(color: f, fontSize: 12, fontWeight: FontWeight.w700)),
    );
    final innehall = Flexible(
      child: Column(
        crossAxisAlignment: hoger ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Text(p.namn, style: TextStyle(color: f, fontSize: 11.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: f.withValues(alpha: c.dark ? 0.13 : 0.1),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(hoger ? 14 : 4),
                topRight: Radius.circular(hoger ? 4 : 14),
                bottomLeft: const Radius.circular(14),
                bottomRight: const Radius.circular(14),
              ),
            ),
            child: Text(r.text.isEmpty ? '…' : r.text, style: TextStyle(color: c.text, fontSize: 14.5, height: 1.35)),
          ),
          for (final h in r.handlingar) _HandlingsChip(h: h),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: hoger ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: hoger
            ? [const SizedBox(width: 36), innehall, const SizedBox(width: 8), avatar]
            : [avatar, const SizedBox(width: 8), innehall, const SizedBox(width: 36)],
      ),
    );
  }
}

class _HandlingsChip extends StatelessWidget {
  final Handling h;
  const _HandlingsChip({required this.h});
  @override
  Widget build(BuildContext context) {
    final (ikon, farg, text) = !h.ok
        ? (Icons.block_rounded, Palette.danger, 'Stoppad: ${h.utfall}')
        : switch (h.namn) {
            'offer' => (Icons.swap_horiz_rounded, Palette.violet, _versal(h.utfall)),
            'accept' => (Icons.handshake_outlined, Palette.green, 'Byte: ${h.utfall.replaceFirst('antog: ', '')}'),
            'decline' => (Icons.do_not_disturb_alt_rounded, _orange, 'Sa nej'),
            'give' => (Icons.redeem_outlined, _guld, _versal(h.utfall)),
            _ => (Icons.circle_outlined, context.c.muted, h.utfall),
          };
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: farg.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(8)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(ikon, size: 14, color: farg),
            const SizedBox(width: 5),
            Flexible(child: Text(text, style: TextStyle(color: farg, fontSize: 12.5, fontWeight: FontWeight.w600))),
          ],
        ),
      ),
    );
  }
}

class _Skriver extends StatelessWidget {
  final String namn;
  final Color farg;
  final bool hoger;
  const _Skriver({required this.namn, required this.farg, required this.hoger});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      mainAxisAlignment: hoger ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: [
        SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: farg)),
        const SizedBox(width: 8),
        Text('$namn skriver…', style: TextStyle(color: context.c.muted, fontSize: 12.5, fontStyle: FontStyle.italic)),
      ],
    ),
  );
}

// ───────────────────────────────────────────── analys

class _AnalysVy extends StatelessWidget {
  final Varld varld;
  final Analys a;
  const _AnalysVy({required this.varld, required this.a});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final rubrik = TextStyle(color: c.text, fontWeight: FontWeight.w600, fontSize: 14.5);
    if (a.repliker == 0) {
      return Center(child: Text('Mätningarna visas när agenterna har börjat prata.', style: TextStyle(color: c.muted)));
    }
    Widget matt(String namn, String varde, String forklaring) => Container(
      width: 170,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.stroke)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(varde, style: TextStyle(color: c.text, fontSize: 22, fontWeight: FontWeight.w700)),
          Text(namn, style: TextStyle(color: c.text, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(forklaring, style: TextStyle(color: c.muted, fontSize: 11.5, height: 1.3)),
        ],
      ),
    );
    final rundor = a.rundor;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            matt('Ord per replik', (a.ord / a.repliker).toStringAsFixed(1), 'Medellängd på det som sägs.'),
            matt('Ordvariation', _procent(a.variation), 'Olika ord delat med alla ord (lägre = mer upprepning av samma ord).'),
            matt('Eko', _procent(a.eko), 'Repliker där minst hälften av innehållsorden (i den kortare av de två) finns i motpartens förra replik.'),
            matt('Upprepning', _procent(a.upprepning), 'Repliker som på samma sätt liknar något som redan sagts tidigare i experimentet.'),
            matt('Säger sitt eget namn', _procent(a.sjalvnamn), 'Ett tecken på att modellen blandar ihop vem som talar.'),
            matt('Nämner en tredje person', _procent(a.tredjePart), 'Pratar om någon som inte är med i samtalet.'),
          ],
        ),
        const SizedBox(height: 20),
        Text('Per runda', style: rubrik),
        const SizedBox(height: 8),
        _Diagram(
          serier: [
            ('Ord per replik', Palette.violet, [for (final r in rundor) r.medelOrd]),
          ],
          etiketter: (rundor.isEmpty ? 1 : rundor.first.runda, rundor.isEmpty ? 1 : rundor.last.runda),
          tom: 'Diagrammet visas efter två rundor.',
        ),
        const SizedBox(height: 10),
        _Diagram(
          serier: [
            ('Eko %', _orange, [for (final r in rundor) r.ekoAndel * 100]),
            ('Upprepning %', Palette.cyan, [for (final r in rundor) r.upprepningsAndel * 100]),
          ],
          etiketter: (rundor.isEmpty ? 1 : rundor.first.runda, rundor.isEmpty ? 1 : rundor.last.runda),
          maxY: 100,
          tom: 'Diagrammet visas efter två rundor.',
        ),
        const SizedBox(height: 20),
        Text('Per agent', style: rubrik),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingTextStyle: TextStyle(color: c.muted, fontSize: 12, fontWeight: FontWeight.w600),
            dataTextStyle: TextStyle(color: c.text, fontSize: 13),
            columnSpacing: 18,
            headingRowHeight: 34,
            dataRowMinHeight: 32,
            dataRowMaxHeight: 36,
            columns: const [
              DataColumn(label: Text('Agent')),
              DataColumn(label: Text('Repliker'), numeric: true),
              DataColumn(label: Text('Ord/replik'), numeric: true),
              DataColumn(label: Text('Variation'), numeric: true),
              DataColumn(label: Text('Frågor'), numeric: true),
              DataColumn(label: Text('Eko'), numeric: true),
              DataColumn(label: Text('Upprepning'), numeric: true),
              DataColumn(label: Text('Eget namn'), numeric: true),
            ],
            rows: [
              for (final m in a.agenter)
                DataRow(cells: [
                  DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                    CircleAvatar(radius: 4, backgroundColor: _farg(m.id)),
                    const SizedBox(width: 6),
                    Text(varld.folk[m.id].namn),
                  ])),
                  DataCell(Text('${m.repliker}')),
                  DataCell(Text(m.medelOrd.toStringAsFixed(1))),
                  DataCell(Text(_procent(m.variation))),
                  DataCell(Text(_procent(m.andel(m.fragor)))),
                  DataCell(Text(_procent(m.andel(m.eko)))),
                  DataCell(Text(_procent(m.andel(m.upprepningar)))),
                  DataCell(Text(_procent(m.andel(m.sjalvnamn)))),
                ]),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text('Vanligaste orden', style: rubrik),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (o, n) in a.vanligaOrd)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: c.bubble, borderRadius: BorderRadius.circular(12)),
                child: Text('$o  $n', style: TextStyle(color: c.text, fontSize: 12.5)),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Text('Uttryck som spreds', style: rubrik),
        const SizedBox(height: 4),
        Text('Tre ord i följd som en agent sa först och som andra agenter sedan också sa.', style: TextStyle(color: c.muted, fontSize: 12)),
        const SizedBox(height: 8),
        if (a.spridning.isEmpty) Text('Inga än.', style: TextStyle(color: c.muted, fontSize: 13)),
        for (final s in a.spridning)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: '"${s.fras}"  ', style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
                TextSpan(
                  text: '${varld.folk[s.forst].namn} → ${s.sedan.map((i) => varld.folk[i].namn).join(', ')}',
                  style: TextStyle(color: c.muted),
                ),
              ]),
              style: const TextStyle(fontSize: 13),
            ),
          ),
      ],
    );
  }
}

// ───────────────────────────────────────────── nätverk

class _Natverksvy extends StatelessWidget {
  final Varld varld;
  const _Natverksvy({required this.varld});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final v = varld;
    final n = v.folk.length;
    final repliker = List.generate(n, (_) => List.filled(n, 0));
    final samtal = List.generate(n, (_) => List.filled(n, 0));
    for (final s in v.samtal) {
      samtal[s.a][s.b]++;
      samtal[s.b][s.a]++;
      repliker[s.a][s.b] += s.repliker.length;
      repliker[s.b][s.a] += s.repliker.length;
    }
    final par = [
      for (var a = 0; a < n; a++)
        for (var b = a + 1; b < n; b++)
          if (samtal[a][b] > 0) (a, b),
    ]..sort((x, y) => repliker[y.$1][y.$2].compareTo(repliker[x.$1][x.$2]));
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        AspectRatio(
          aspectRatio: 1.25,
          child: Container(
            decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.stroke)),
            child: CustomPaint(painter: _Natverk(v, repliker, c, DefaultTextStyle.of(context).style)),
          ),
        ),
        const SizedBox(height: 8),
        Text('Tjockare linje = fler repliker mellan dem.', style: TextStyle(color: c.muted, fontSize: 12)),
        const SizedBox(height: 16),
        for (final (a, b) in par)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              '${v.folk[a].namn} – ${v.folk[b].namn}: ${samtal[a][b]} samtal, ${repliker[a][b]} repliker',
              style: TextStyle(color: c.text, fontSize: 13.5),
            ),
          ),
      ],
    );
  }
}

class _Natverk extends CustomPainter {
  final Varld v;
  final List<List<int>> repliker;
  final AppColors c;
  final TextStyle stil;
  _Natverk(this.v, this.repliker, this.c, this.stil);

  @override
  void paint(Canvas canvas, Size size) {
    final n = v.folk.length;
    final mitt = size.center(Offset.zero);
    final radie = math.min(size.width, size.height) * 0.36;
    Offset pos(int i) => mitt + Offset(math.cos(-math.pi / 2 + 2 * math.pi * i / n), math.sin(-math.pi / 2 + 2 * math.pi * i / n)) * radie;
    var mest = 1;
    for (final rad in repliker) {
      for (final x in rad) {
        mest = math.max(mest, x);
      }
    }
    for (var a = 0; a < n; a++) {
      for (var b = a + 1; b < n; b++) {
        final x = repliker[a][b];
        canvas.drawLine(
          pos(a),
          pos(b),
          Paint()
            ..color = x == 0 ? c.stroke : c.accent.withValues(alpha: 0.35 + 0.5 * x / mest)
            ..strokeWidth = x == 0 ? 1 : 1.5 + 6 * x / mest
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    final tp = TextPainter(textDirection: TextDirection.ltr, textAlign: TextAlign.center);
    for (var i = 0; i < n; i++) {
      final p = v.folk[i];
      final f = _farg(i);
      final o = pos(i);
      canvas.drawCircle(o, 22, Paint()..color = c.surface);
      canvas.drawCircle(o, 22, Paint()..color = f.withValues(alpha: p.levande ? 0.25 : 0.08));
      canvas.drawCircle(
        o,
        22,
        Paint()
          ..color = f.withValues(alpha: p.levande ? 1 : 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      tp.text = TextSpan(text: p.namn[0], style: stil.copyWith(color: f, fontSize: 16, fontWeight: FontWeight.w700));
      tp.layout();
      tp.paint(canvas, o - Offset(tp.width / 2, tp.height / 2));
      tp.text = TextSpan(text: p.namn, style: stil.copyWith(color: c.text, fontSize: 12.5, fontWeight: FontWeight.w600));
      tp.layout();
      final under = o.dy > mitt.dy + 1 || (o.dy - mitt.dy).abs() < 1;
      tp.paint(canvas, Offset(o.dx - tp.width / 2, under ? o.dy + 26 : o.dy - 26 - tp.height));
    }
  }

  @override
  bool shouldRepaint(covariant _Natverk old) => true;
}

// ───────────────────────────────────────────── agenterna

class _AgentKort extends StatelessWidget {
  final Agent p;
  final Varld varld;
  final bool pratar, vald;
  final VoidCallback onTap;
  const _AgentKort({required this.p, required this.varld, required this.pratar, required this.vald, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final f = _farg(p.id);
    final ord = varld.samtal.expand((s) => s.repliker).where((r) => r.vem == p.id).fold(0, (n, r) => n + ordenI(r.text).length);
    final resurser = varld.r.resurser;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pratar ? c.accent : (vald ? f.withValues(alpha: 0.7) : c.stroke), width: pratar ? 1.6 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Opacity(
          opacity: p.levande ? 1 : 0.5,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 15,
                      backgroundColor: f.withValues(alpha: 0.2),
                      child: Text(p.namn[0], style: TextStyle(color: f, fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(p.namn, style: TextStyle(color: c.text, fontWeight: FontWeight.w700, fontSize: 16))),
                    if (pratar) SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent)),
                  ],
                ),
                const SizedBox(height: 8),
                Text('${p.samtal} samtal · ${p.repliker} repliker · $ord ord', style: TextStyle(color: c.muted, fontSize: 12.5)),
                if (resurser) ...[
                  const SizedBox(height: 10),
                  _Stapel('Hälsa', p.halsa, Palette.green),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _Vara(Icons.monetization_on_outlined, _guld, p.mynt),
                      _Vara(Icons.bakery_dining_outlined, _orange, p.mat),
                      _Vara(Icons.water_drop_outlined, Palette.cyan, p.vatten),
                      const Spacer(),
                      Text('får ${p.yrke.sv}', style: TextStyle(color: c.muted, fontSize: 11.5)),
                    ],
                  ),
                  if (!p.levande) ...[
                    const SizedBox(height: 6),
                    Text('Dog dag ${p.dogDag} (${p.dodsorsak})', style: TextStyle(color: c.text, fontSize: 13)),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Stapel extends StatelessWidget {
  final String namn;
  final int varde;
  final Color farg;
  const _Stapel(this.namn, this.varde, this.farg);
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final illa = varde <= 50;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(namn, style: TextStyle(color: c.muted, fontSize: 11.5)),
            const Spacer(),
            Text('$varde', style: TextStyle(color: illa ? Palette.danger : c.text, fontSize: 11.5, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 3),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(value: varde / 100, minHeight: 5, backgroundColor: c.stroke, color: illa ? Palette.danger : farg),
        ),
      ],
    );
  }
}

class _Vara extends StatelessWidget {
  final IconData ikon;
  final Color farg;
  final int antal;
  const _Vara(this.ikon, this.farg, this.antal);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 14),
    child: Row(
      children: [
        Icon(ikon, size: 16, color: farg),
        const SizedBox(width: 4),
        Text('$antal', style: TextStyle(color: context.c.text, fontWeight: FontWeight.w600, fontSize: 14)),
      ],
    ),
  );
}

class _OmExperimentet extends StatelessWidget {
  final Regler r;
  final Installningar inst;
  const _OmExperimentet({required this.r, required this.inst});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('Om experimentet', style: TextStyle(color: c.text, fontSize: 14, fontWeight: FontWeight.w600)),
          children: [
            Text(
              'Alla agenter är samma modell med samma instruktioner; bara namnen skiljer dem åt. Ingen har tilldelad '
              'personlighet, mål eller ämne. I varje runda paras de slumpvis två och två (helst inte samma par igen) och '
              'pratar högst ${r.maxRepliker} repliker. '
              '${r.minne ? 'Var och en ser de sista replikerna från sina tre senaste samtal. ' : 'De minns inte tidigare samtal. '}'
              '${r.resurser ? 'Med resurser får hälften ${r.skord} mat och hälften ${r.skord} vatten varje morgon, alla behöver 1 av varje på kvällen, och efter varje replik kan agenten föreslå ett byte, svara på ett eller ge bort något. Världen kontrollerar allt. ' : 'Det finns inga varor, behov eller handlingar – bara samtal. '}'
              'Temperatur ${inst.temperatur.toStringAsFixed(2)}. Varje replik har ett eget frö som bestäms av experimentets frö, '
              'så samma inställningar och samma modell ger samma samtal.',
              style: TextStyle(color: c.muted, fontSize: 12.5, height: 1.5),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────────────────────────── resurser

class _HandelseLista extends StatelessWidget {
  final Varld varld;
  const _HandelseLista({required this.varld});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final l = varld.logg;
    final n = math.min(l.length, 400);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      itemCount: n,
      itemBuilder: (_, i) {
        final h = l[l.length - 1 - i];
        final (ikon, farg) = switch (h.typ) {
          HandelseTyp.affar => (Icons.handshake_outlined, Palette.violet),
          HandelseTyp.gava => (Icons.redeem_outlined, _guld),
          HandelseTyp.nej => (Icons.do_not_disturb_alt_rounded, _orange),
          HandelseTyp.samtal => (Icons.forum_outlined, Palette.cyan),
          HandelseTyp.stoppad => (Icons.block_rounded, Palette.danger),
          HandelseTyp.maltid => (Icons.no_meals_outlined, Palette.danger),
          HandelseTyp.dod => (Icons.remove_circle_outline_rounded, c.muted),
          HandelseTyp.tid => (Icons.schedule_rounded, c.accent),
        };
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 46, child: Text('dag ${h.dag}', style: TextStyle(color: c.muted, fontSize: 11.5))),
              Padding(padding: const EdgeInsets.only(top: 1, right: 8), child: Icon(ikon, size: 15, color: farg)),
              Expanded(
                child: Text(
                  h.text,
                  style: TextStyle(color: h.typ == HandelseTyp.stoppad ? Palette.danger.withValues(alpha: 0.9) : c.text, fontSize: 13.5),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Ekonomi extends StatelessWidget {
  final Varld varld;
  const _Ekonomi({required this.varld});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final h = varld.historik;
    final rubrik = TextStyle(color: c.text, fontWeight: FontWeight.w600, fontSize: 14.5);
    final erb = [
      for (final s in varld.samtal.reversed)
        for (final e in s.erbjudanden.reversed) (s.dag, e),
    ].take(14).toList();
    final etiketter = (h.isEmpty ? 0 : h.first.dag - 1, h.isEmpty ? 0 : h.last.dag - 1);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        Text('Varor i omlopp (vid dagens slut)', style: rubrik),
        const SizedBox(height: 8),
        _Diagram(
          serier: [
            ('Mynt', _guld, [for (final o in h) o.mynt.toDouble()]),
            ('Mat', _orange, [for (final o in h) o.mat.toDouble()]),
            ('Vatten', Palette.cyan, [for (final o in h) o.vatten.toDouble()]),
          ],
          etiketter: etiketter,
          tom: 'Diagrammet fylls på varje kväll.',
        ),
        const SizedBox(height: 18),
        Text('Medelhälsa', style: rubrik),
        const SizedBox(height: 8),
        _Diagram(serier: [('Hälsa', Palette.green, [for (final o in h) o.medelHalsa])], etiketter: etiketter, maxY: 100, tom: 'Diagrammet fylls på varje kväll.'),
        const SizedBox(height: 18),
        Text('Senaste erbjudanden', style: rubrik),
        const SizedBox(height: 6),
        if (erb.isEmpty) Text('Ingen har föreslagit något byte än.', style: TextStyle(color: c.muted, fontSize: 13)),
        for (final (dag, e) in erb)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              'Dag $dag · ${varld.folk[e.fran].namn} → ${varld.folk[e.till].namn}: ${e.geAntal} ${e.ge.sv} för ${e.faAntal} ${e.fa.sv} · ${_status(e.status)}',
              style: TextStyle(color: c.text, fontSize: 13),
            ),
          ),
      ],
    );
  }

  static String _status(ErbjudandeStatus s) => switch (s) {
    ErbjudandeStatus.oppet => 'öppet',
    ErbjudandeStatus.antaget => 'antaget',
    ErbjudandeStatus.avbojt => 'nej',
    ErbjudandeStatus.ersatt => 'ersatt av nytt bud',
    ErbjudandeStatus.misslyckat => 'gick inte',
    ErbjudandeStatus.utganget => 'inget svar',
  };
}

class _Diagram extends StatelessWidget {
  final List<(String, Color, List<double>)> serier;
  final (int, int) etiketter; // första och sista rundan/dagen
  final double? maxY;
  final String tom;
  const _Diagram({required this.serier, required this.etiketter, required this.tom, this.maxY});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final n = serier.isEmpty ? 0 : serier.first.$3.length;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 12, 8),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.stroke)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 14,
            children: [
              for (final s in serier)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 10, height: 3, color: s.$2),
                    const SizedBox(width: 5),
                    Text('${s.$1}${s.$3.isEmpty ? '' : ' ${s.$3.last.toStringAsFixed(s.$3.last < 10 ? 1 : 0)}'}', style: TextStyle(color: c.muted, fontSize: 12)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 120,
            child: n < 2
                ? Center(child: Text(tom, style: TextStyle(color: c.muted, fontSize: 12.5)))
                : CustomPaint(size: Size.infinite, painter: _Linjer(serier, c, maxY, DefaultTextStyle.of(context).style)),
          ),
          if (n >= 2)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 28),
              child: Row(
                children: [
                  Text('${etiketter.$1}', style: TextStyle(color: c.muted, fontSize: 10.5)),
                  const Spacer(),
                  Text('${etiketter.$2}', style: TextStyle(color: c.muted, fontSize: 10.5)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Linjer extends CustomPainter {
  final List<(String, Color, List<double>)> serier;
  final AppColors c;
  final double? maxY;
  final TextStyle stil;
  _Linjer(this.serier, this.c, this.maxY, this.stil);

  @override
  void paint(Canvas canvas, Size size) {
    const vanster = 28.0;
    final bredd = size.width - vanster;
    var hogst = maxY ?? 1;
    if (maxY == null) {
      for (final s in serier) {
        for (final y in s.$3) {
          hogst = math.max(hogst, y);
        }
      }
      hogst = (hogst * 1.1).ceilToDouble();
    }
    final grid = Paint()
      ..color = c.stroke
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var k = 0; k <= 2; k++) {
      final y = size.height * k / 2;
      canvas.drawLine(Offset(vanster, y), Offset(size.width, y), grid);
      tp.text = TextSpan(text: '${(hogst * (1 - k / 2)).round()}', style: stil.copyWith(color: c.muted, fontSize: 10));
      tp.layout();
      tp.paint(canvas, Offset(0, (y - tp.height / 2).clamp(0, size.height - tp.height)));
    }
    for (final s in serier) {
      final v = s.$3;
      if (v.length < 2) continue;
      final path = Path();
      for (var i = 0; i < v.length; i++) {
        final x = vanster + bredd * i / (v.length - 1);
        final y = size.height * (1 - (v[i] / hogst).clamp(0, 1));
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = s.$2
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _Linjer old) => true;
}

// ───────────────────────────────────────────── hjärna

class _Hjarnvy extends StatelessWidget {
  final Simulering sim;
  final int? vald;
  final void Function(int) onVal;
  const _Hjarnvy({required this.sim, required this.vald, required this.onVal});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final v = sim.varld;
    final id = vald ?? sim.talarNu ?? (sim.tankar.isEmpty ? 0 : sim.tankar.last.vem);
    final p = v.folk[id.clamp(0, v.folk.length - 1)];
    final t = sim.senasteTanke[p.id];
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final x in v.folk)
              ChoiceChip(
                label: Text(x.namn),
                selected: x.id == p.id,
                onSelected: (_) => onVal(x.id),
                avatar: CircleAvatar(backgroundColor: _farg(x.id), radius: 5),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Exakt vad ${p.namn} fick se inför sin senaste replik och vad modellen svarade. Var och en har sin egen prompt; '
          'de andra syns bara genom det de säger.',
          style: TextStyle(color: c.muted, fontSize: 12.5),
        ),
        const SizedBox(height: 10),
        if (t == null)
          Text('${p.namn} har inte sagt något än.', style: TextStyle(color: c.muted))
        else ...[
          _Ruta(rubrik: 'Systemprompt', text: t.system, farg: c.muted, kod: true),
          for (final (roll, text) in t.meddelanden)
            _Ruta(rubrik: roll == 'user' ? 'Hörde' : '${p.namn} sa tidigare', text: text, farg: roll == 'user' ? Palette.cyan : c.muted),
          _Ruta(
            rubrik: t.klar
                ? 'Modellen svarade · ${t.sekunder.toStringAsFixed(1)} s · läste ${t.lastaTokens} och skrev ${t.nyaTokens} tokens'
                : 'Modellen skriver…',
            text: t.klar ? '"${t.svar}' : '…',
            farg: c.accent,
            kod: true,
          ),
          for (final h in t.handlingar)
            _Ruta(rubrik: h.ok ? 'Världen sa ja' : 'Världen stoppade', text: '${h.namn} ${h.arg} → ${h.utfall}', farg: h.ok ? Palette.green : Palette.danger, kod: true),
        ],
      ],
    );
  }
}

class _Ruta extends StatelessWidget {
  final String rubrik, text;
  final Color farg;
  final bool kod;
  const _Ruta({required this.rubrik, required this.text, required this.farg, this.kod = false});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12), border: Border(left: BorderSide(color: farg, width: 3))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rubrik, style: TextStyle(color: farg, fontSize: 11.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          SelectableText(
            text,
            style: kod ? mono.copyWith(color: c.text, fontSize: 12, height: 1.4) : TextStyle(color: c.text, fontSize: 13, height: 1.4),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────────────────────────── nytt experiment

class _NyttExperiment extends StatefulWidget {
  final Installningar inst;
  final List<ModelInfo> modeller;
  final ModelInfo? modell;
  const _NyttExperiment({required this.inst, required this.modeller, required this.modell});
  @override
  State<_NyttExperiment> createState() => _NyttExperimentState();
}

class _NyttExperimentState extends State<_NyttExperiment> {
  late Installningar _i = widget.inst;
  late ModelInfo? _modell = widget.modell;
  late final _froText = TextEditingController(text: '${widget.inst.fro}');

  @override
  void dispose() {
    _froText.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final etikett = TextStyle(color: c.text, fontWeight: FontWeight.w600);
    final hjalp = TextStyle(color: c.muted, fontSize: 12);
    return AlertDialog(
      backgroundColor: c.surface,
      title: Text('Nytt experiment', style: serif.copyWith(color: c.text)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Scenario', style: etikett),
              const SizedBox(height: 6),
              SegmentedButton<Scenario>(
                segments: const [
                  ButtonSegment(value: Scenario.samtal, label: Text('Fritt samtal')),
                  ButtonSegment(value: Scenario.resurser, label: Text('Med resurser')),
                ],
                selected: {_i.scenario},
                onSelectionChanged: (s) => setState(() => _i = _i.copyWith(scenario: s.first)),
              ),
              const SizedBox(height: 4),
              Text(
                _i.scenario == Scenario.samtal
                    ? 'Agenterna pratar bara med varandra. Inga varor, behov eller handlingar.'
                    : 'Agenterna har mat, vatten och mynt, behöver mat och vatten varje kväll och kan byta och ge.',
                style: hjalp,
              ),
              const SizedBox(height: 14),
              Text('Agenter: ${_i.antal}', style: etikett),
              Slider(value: _i.antal.toDouble(), min: 2, max: 8, divisions: 6, onChanged: (v) => setState(() => _i = _i.copyWith(antal: v.round()))),
              Text('Repliker per samtal: ${_i.repliker}', style: etikett),
              Slider(value: _i.repliker.toDouble(), min: 2, max: 12, divisions: 10, onChanged: (v) => setState(() => _i = _i.copyWith(repliker: v.round()))),
              Text('Temperatur: ${_i.temperatur.toStringAsFixed(2)}', style: etikett),
              Slider(value: _i.temperatur, min: 0.2, max: 1.2, divisions: 20, onChanged: (v) => setState(() => _i = _i.copyWith(temperatur: v))),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Minne av tidigare samtal', style: etikett),
                subtitle: Text('Agenten ser de sista replikerna från sina tre senaste samtal.', style: hjalp),
                value: _i.minne,
                onChanged: (b) => setState(() => _i = _i.copyWith(minne: b)),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _froText,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Frö (samma frö = samma körning)'),
                      onChanged: (t) => _i = _i.copyWith(fro: int.tryParse(t) ?? _i.fro),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Slumpa',
                    icon: const Icon(Icons.casino_outlined),
                    onPressed: () => setState(() {
                      _i = _i.copyWith(fro: math.Random().nextInt(100000));
                      _froText.text = '${_i.fro}';
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text('Språk', style: etikett),
              const SizedBox(height: 6),
              SegmentedButton<Sprak>(
                segments: const [
                  ButtonSegment(value: Sprak.engelska, label: Text('Engelska')),
                  ButtonSegment(value: Sprak.svenska, label: Text('Svenska')),
                ],
                selected: {_i.sprak},
                onSelectionChanged: (s) => setState(() => _i = _i.copyWith(sprak: s.first)),
              ),
              const SizedBox(height: 4),
              Text('LFM2.5 är mycket bättre på engelska.', style: hjalp),
              if (widget.modeller.length > 1) ...[
                const SizedBox(height: 14),
                Text('Modell', style: etikett),
                DropdownButton<ModelInfo>(
                  value: _modell,
                  isExpanded: true,
                  items: [for (final m in widget.modeller) DropdownMenuItem(value: m, child: Text(m.name))],
                  onChanged: (m) => setState(() => _modell = m),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Avbryt')),
        FilledButton(onPressed: () => Navigator.pop(context, (_i, _modell)), child: const Text('Starta nytt')),
      ],
    );
  }
}
