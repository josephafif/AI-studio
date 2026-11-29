// Samhället: en by av självständiga invånare som drivs av en LFM-modell. Användaren observerar bara –
// startar, pausar, tar ett steg i taget eller börjar om. Invånarna styrs aldrig härifrån.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/catalog.dart';
import '../core/engine.dart';
import '../samhalle/motorhjarna.dart';
import '../samhalle/prompt.dart';
import '../samhalle/simulering.dart';
import '../samhalle/varld.dart';
import 'theme.dart';

/// Modeller som kan driva invånarna: de behöver kunna anropa verktyg (LFM2-familjen).
bool kanDrivaSamhalle(ModelInfo m) => m.json['arkitektur'] == 'lfm2';

/// Byn lever kvar (pausad) när skärmen stängs, så att man kan gå tillbaka till den.
class _Kvar {
  static Simulering? sim;
  static String? modellId;
}

const _guld = Color(0xFFFFC857);
const _orange = Color(0xFFFF9F5A);

Color _farg(int id) => HSLColor.fromAHSL(1, (id * 67 + 20) % 360, 0.65, 0.6).toColor();

class SamhalleScreen extends StatefulWidget {
  final LennartEngine engine;
  final Catalog catalog;
  final Simulering? sim; // tester: en färdig by med låtsashjärna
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
  int? _vald; // invånaren som visas under Hjärna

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
    _sim.pausa(); // byn står still medan man är någon annanstans
    _sub?.cancel();
    super.dispose();
  }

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

  Future<void> _aterstall() async {
    final svar = await showDialog<(Installningar, ModelInfo?)>(
      context: context,
      builder: (_) => _AterstallDialog(inst: _sim.inst, modeller: _kompatibla, modell: _modell),
    );
    if (svar == null) return;
    setState(() {
      _modell = svar.$2;
      _vald = null;
      _laddfel = null;
    });
    _sim.aterstall(svar.$1);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (_kompatibla.isEmpty && widget.sim == null) return _ingenModell(c);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final flikar = [
      if (!wide) const Tab(text: 'Byn'),
      const Tab(text: 'Händelser'),
      const Tab(text: 'Ekonomi'),
      const Tab(text: 'Samtal'),
      const Tab(text: 'Hjärna'),
    ];
    final vyer = [
      if (!wide) _byn(),
      _HandelseLista(varld: _sim.varld),
      _Ekonomi(varld: _sim.varld),
      _Samtal(varld: _sim.varld),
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
    return DefaultTabController(
      length: flikar.length,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _topp(c),
              _siffror(c),
              if (_laddfel != null || _sim.fel != null) _felruta(c, _laddfel ?? 'Modellen svarade inte: ${_sim.fel}'),
              Expanded(
                child: wide
                    ? Row(
                        children: [
                          SizedBox(width: 400, child: _byn()),
                          VerticalDivider(width: 1, thickness: 1, color: c.stroke),
                          Expanded(
                            child: Column(children: [tabbar, Expanded(child: TabBarView(children: vyer))]),
                          ),
                        ],
                      )
                    : Column(children: [tabbar, Expanded(child: TabBarView(children: vyer))]),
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
            Text('Ingen modell kan driva byn än', style: serif.copyWith(color: c.text, fontSize: 22)),
            const SizedBox(height: 10),
            Text(
              'Invånarna behöver en modell som kan anropa verktyg. Importera LFM2.5-350M som .lennart-fil '
              'under modellerna i chatten och öppna Samhälle igen.',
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
        : _sim.kor
        ? (_sim.tankerNu != null ? '${v.folk[_sim.tankerNu!].namn} tänker…' : 'Pågår')
        : levande == 0
        ? 'Alla har dött'
        : 'Pausad';
    final under = Text(
      '${_versal(v.nu)} · $levande av ${v.folk.length} lever · $status',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: c.muted, fontSize: 12.5),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 10, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Tillbaka',
                icon: Icon(Icons.arrow_back_rounded, color: c.text),
                onPressed: () => Navigator.pop(context),
              ),
              Expanded(
                child: Text('Samhälle', style: serif.copyWith(color: c.text, fontSize: 22, fontWeight: FontWeight.w600)),
              ),
              IconButton(
                tooltip: 'Börja om',
                icon: Icon(Icons.restart_alt_rounded, color: c.text),
                onPressed: _laddar ? null : _aterstall,
              ),
              IconButton(
                tooltip: 'En tur',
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
          Padding(padding: const EdgeInsets.only(left: 48, right: 8), child: under),
        ],
      ),
    );
  }

  Widget _siffror(AppColors c) {
    final v = _sim.varld;
    final l = v.levande;
    final turer = _sim.turer.length;
    final perTur = turer == 0 ? null : _sim.modellSekunder / turer;
    final affarer = v.historik.isEmpty ? 0 : v.historik.last.affarer;
    final stoppade = v.folk.fold(0, (s, p) => s + p.stoppade);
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
          chip(Icons.monetization_on_outlined, _guld, '${l.fold(0, (s, p) => s + p.mynt)}', 'Mynt i byn'),
          chip(Icons.bakery_dining_outlined, _orange, '${l.fold(0, (s, p) => s + p.mat)}', 'Mat i byn'),
          chip(Icons.water_drop_outlined, Palette.cyan, '${l.fold(0, (s, p) => s + p.vatten)}', 'Vatten i byn'),
          chip(Icons.handshake_outlined, Palette.violet, '${affarer + v.folk.fold(0, (s, p) => s + p.gavor)}', 'Byten och gåvor mellan invånare'),
          chip(Icons.block_rounded, Palette.danger, '$stoppade', 'Handlingar som världen stoppade'),
          if (perTur != null) chip(Icons.speed_rounded, c.muted, '${perTur.toStringAsFixed(1)} s/tur', 'Modellens tid per tur'),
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

  Widget _byn() {
    final v = _sim.varld;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
      itemCount: v.folk.length + 1,
      itemBuilder: (_, i) {
        if (i == v.folk.length) return _Regelruta(r: v.r);
        final p = v.folk[i];
        return _InvanarKort(
          p: p,
          tanker: _sim.tankerNu == p.id,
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

String _versal(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _tid(int timme) => Varld.klockslag(timme).replaceFirst('dag ', 'd').replaceFirst(', kl ', ' ');

// ───────────────────────────────────────────── invånarna

class _InvanarKort extends StatelessWidget {
  final Invanare p;
  final bool tanker, vald;
  final VoidCallback onTap;
  const _InvanarKort({required this.p, required this.tanker, required this.vald, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final f = _farg(p.id);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tanker ? c.accent : (vald ? f.withValues(alpha: 0.7) : c.stroke), width: tanker ? 1.6 : 1),
        boxShadow: tanker ? [BoxShadow(color: c.accent.withValues(alpha: 0.18), blurRadius: 16)] : null,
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
                      radius: 17,
                      backgroundColor: f.withValues(alpha: 0.2),
                      child: Text(p.namn[0], style: TextStyle(color: f, fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(p.namn, style: TextStyle(color: c.text, fontWeight: FontWeight.w700, fontSize: 16)),
                              const SizedBox(width: 6),
                              Icon(p.yrke == Yrke.bonde ? Icons.agriculture_rounded : Icons.water_drop_rounded, size: 15, color: c.muted),
                              const SizedBox(width: 3),
                              Text(p.yrke.sv, style: TextStyle(color: c.muted, fontSize: 12.5)),
                            ],
                          ),
                          Text(
                            '${_versal(personligheter[p.personlighet].sv)} · vill ${malLista[p.mal].sv}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: c.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    if (tanker)
                      SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent))
                    else if (!p.levande)
                      Icon(Icons.sentiment_very_dissatisfied_outlined, size: 18, color: c.muted),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _Stapel('Hunger', p.hunger, _orange, darligNarHog: true)),
                    const SizedBox(width: 10),
                    Expanded(child: _Stapel('Törst', p.torst, Palette.cyan, darligNarHog: true)),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(child: _Stapel('Energi', p.energi, Palette.violet)),
                    const SizedBox(width: 10),
                    Expanded(child: _Stapel('Hälsa', p.halsa, Palette.green)),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _Vara(Icons.monetization_on_outlined, _guld, p.mynt),
                    _Vara(Icons.bakery_dining_outlined, _orange, p.mat),
                    _Vara(Icons.water_drop_outlined, Palette.cyan, p.vatten),
                    const Spacer(),
                    if (p.stoppade > 0)
                      Tooltip(
                        message: 'Försök som världen stoppade',
                        child: Row(
                          children: [
                            const Icon(Icons.block_rounded, size: 13, color: Palette.danger),
                            const SizedBox(width: 3),
                            Text('${p.stoppade}', style: const TextStyle(color: Palette.danger, fontSize: 12)),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  p.levande ? 'Senast: ${p.senaste}' : 'Dog ${Varld.klockslag(p.dogVid ?? 0)} av ${p.dodsorsak}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.text.withValues(alpha: 0.85), fontSize: 13),
                ),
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
  final bool darligNarHog;
  const _Stapel(this.namn, this.varde, this.farg, {this.darligNarHog = false});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final illa = darligNarHog ? varde >= 70 : varde <= 30;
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
          child: LinearProgressIndicator(
            value: varde / 100,
            minHeight: 5,
            backgroundColor: c.stroke,
            color: illa ? Palette.danger : farg,
          ),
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

class _Regelruta extends StatelessWidget {
  final Regler r;
  const _Regelruta({required this.r});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = TextStyle(color: c.muted, fontSize: 12.5, height: 1.5);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('Byns regler', style: TextStyle(color: c.text, fontSize: 14, fontWeight: FontWeight.w600)),
          children: [
            Text(
              'Varje timme: hunger +${r.hungerPerTimme}, törst +${r.torstPerTimme}, energi −${r.energiPerTimme}. '
              'Hunger eller törst på 100 kostar ${r.skadaPerBehov} hälsa i timmen; vid 0 hälsa dör man.\n'
              'Äta: −${r.matMotHunger} hunger. Dricka: −${r.vattenMotTorst} törst. Vila: +${r.vilaGerEnergi} energi. '
              'Arbete kostar ${r.arbeteKostar} energi och ger ${r.bondeSkord} mat (bonde) eller ${r.vattenbarareSkord} vatten (vattenbärare).\n'
              'Marknaden säljer mat för ${r.matKop} och vatten för ${r.vattenKop} mynt, och köper för ${r.matSalj} och ${r.vattenSalj}. '
              'Mellan invånare gäller det pris de själva kommer överens om.\n'
              'En handling per tur. Världen kontrollerar varje försök – modellen kan aldrig ändra pengar, varor eller behov själv.',
              style: s,
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────────────────────────── händelser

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
          HandelseTyp.handel => (Icons.handshake_outlined, Palette.violet),
          HandelseTyp.meddelande => (Icons.chat_bubble_outline_rounded, Palette.cyan),
          HandelseTyp.stoppad => (Icons.block_rounded, Palette.danger),
          HandelseTyp.dod => (Icons.local_florist_outlined, c.muted),
          HandelseTyp.tid => (Icons.flag_outlined, c.accent),
          HandelseTyp.handling => (Icons.circle, h.vem == null ? c.muted : _farg(h.vem!)),
        };
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 68,
                child: Text(_tid(h.timme), maxLines: 1, style: mono.copyWith(color: c.muted, fontSize: 11)),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 8),
                child: Icon(ikon, size: h.typ == HandelseTyp.handling ? 9 : 14, color: farg),
              ),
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

// ───────────────────────────────────────────── ekonomi

class _Ekonomi extends StatelessWidget {
  final Varld varld;
  const _Ekonomi({required this.varld});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final h = varld.historik;
    final rubrik = TextStyle(color: c.text, fontWeight: FontWeight.w600, fontSize: 14.5);
    final folk = [...varld.folk]..sort((a, b) => _varde(b, varld.r).compareTo(_varde(a, varld.r)));
    final senasteMat = h.reversed.map((o) => o.matPris).whereType<double>().firstOrNull;
    final senasteVatten = h.reversed.map((o) => o.vattenPris).whereType<double>().firstOrNull;
    final erb = varld.erbjudanden.reversed.take(12).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        Text('Tillgångar i byn', style: rubrik),
        const SizedBox(height: 8),
        _Diagram(
          serier: [
            ('Mynt', _guld, [for (final o in h) o.mynt.toDouble()]),
            ('Mat', _orange, [for (final o in h) o.mat.toDouble()]),
            ('Vatten', Palette.cyan, [for (final o in h) o.vatten.toDouble()]),
          ],
          start: h.isEmpty ? 0 : h.first.timme,
        ),
        const SizedBox(height: 18),
        Text('Behov (medel bland levande)', style: rubrik),
        const SizedBox(height: 8),
        _Diagram(
          serier: [
            ('Hunger', _orange, [for (final o in h) o.medelHunger]),
            ('Törst', Palette.cyan, [for (final o in h) o.medelTorst]),
          ],
          start: h.isEmpty ? 0 : h.first.timme,
          maxY: 100,
        ),
        const SizedBox(height: 18),
        Text('Vem har vad', style: rubrik),
        const SizedBox(height: 4),
        Text('Ordnat efter vad allt är värt om det säljs till marknaden.', style: TextStyle(color: c.muted, fontSize: 12)),
        const SizedBox(height: 8),
        for (final p in folk)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                CircleAvatar(radius: 4, backgroundColor: _farg(p.id)),
                const SizedBox(width: 8),
                SizedBox(
                  width: 70,
                  child: Text(p.namn, style: TextStyle(color: p.levande ? c.text : c.muted, fontWeight: FontWeight.w600)),
                ),
                _Vara(Icons.monetization_on_outlined, _guld, p.mynt),
                _Vara(Icons.bakery_dining_outlined, _orange, p.mat),
                _Vara(Icons.water_drop_outlined, Palette.cyan, p.vatten),
                const Spacer(),
                Text(
                  '${p.arbetspass} arb · ${p.affarer} byten · ${p.gavor} gåvor',
                  style: TextStyle(color: c.muted, fontSize: 11.5),
                ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        Text('Priser mellan invånare', style: rubrik),
        const SizedBox(height: 6),
        Text(
          senasteMat == null && senasteVatten == null
              ? 'Inga byten mot mynt än. Marknaden säljer mat för ${varld.r.matKop} och vatten för ${varld.r.vattenKop} mynt.'
              : [
                  if (senasteMat != null) 'Mat: ${senasteMat.toStringAsFixed(1)} mynt (marknaden ${varld.r.matKop})',
                  if (senasteVatten != null) 'Vatten: ${senasteVatten.toStringAsFixed(1)} mynt (marknaden ${varld.r.vattenKop})',
                ].join('\n'),
          style: TextStyle(color: c.text, fontSize: 13.5, height: 1.5),
        ),
        const SizedBox(height: 18),
        Text('Erbjudanden', style: rubrik),
        const SizedBox(height: 6),
        if (erb.isEmpty) Text('Ingen har föreslagit något byte än.', style: TextStyle(color: c.muted, fontSize: 13)),
        for (final e in erb)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              '${_tid(e.skapad)}  ${varld.folk[e.fran].namn} → ${varld.folk[e.till].namn}: ${e.geAntal} ${e.ge.sv} för ${e.faAntal} ${e.fa.sv} · ${_status(e.status)}',
              style: TextStyle(color: c.text, fontSize: 13),
            ),
          ),
      ],
    );
  }

  static int _varde(Invanare p, Regler r) => p.mynt + p.mat * r.matSalj + p.vatten * r.vattenSalj;

  static String _status(ErbjudandeStatus s) => switch (s) {
    ErbjudandeStatus.oppet => 'öppet',
    ErbjudandeStatus.antaget => 'antaget',
    ErbjudandeStatus.avbojt => 'avböjt',
    ErbjudandeStatus.utganget => 'gick ut',
    ErbjudandeStatus.misslyckat => 'misslyckades',
  };
}

class _Diagram extends StatelessWidget {
  final List<(String, Color, List<double>)> serier;
  final int start;
  final double? maxY;
  const _Diagram({required this.serier, required this.start, this.maxY});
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
                    Text('${s.$1}${s.$3.isEmpty ? '' : ' ${s.$3.last.round()}'}', style: TextStyle(color: c.muted, fontSize: 12)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 140,
            child: n < 2
                ? Center(child: Text('Diagrammet fylls på varje timme.', style: TextStyle(color: c.muted, fontSize: 12.5)))
                : CustomPaint(size: Size.infinite, painter: _Linjer(serier, c, maxY, DefaultTextStyle.of(context).style)),
          ),
          if (n >= 2)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 28),
              child: Row(
                children: [
                  Text(_tid(start), style: mono.copyWith(color: c.muted, fontSize: 10.5)),
                  const Spacer(),
                  Text(_tid(start + n - 1), style: mono.copyWith(color: c.muted, fontSize: 10.5)),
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

// ───────────────────────────────────────────── samtal

class _Samtal extends StatelessWidget {
  final Varld varld;
  const _Samtal({required this.varld});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final m = varld.meddelanden;
    if (m.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Ingen har sagt något än.', style: TextStyle(color: c.muted)),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      itemCount: m.length,
      itemBuilder: (_, i) {
        final x = m[m.length - 1 - i];
        final fran = varld.folk[x.fran];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: _farg(fran.id).withValues(alpha: 0.2),
                child: Text(fran.namn[0], style: TextStyle(color: _farg(fran.id), fontSize: 12, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${fran.namn} → ${x.till == null ? 'alla' : varld.folk[x.till!].namn} · ${_tid(x.timme)}',
                      style: TextStyle(color: c.muted, fontSize: 12),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(color: c.bubble, borderRadius: BorderRadius.circular(12)),
                      child: Text(x.text, style: TextStyle(color: c.text, fontSize: 14)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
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
    final id = vald ?? sim.tankerNu ?? (sim.turer.isEmpty ? 0 : sim.turer.last.vem);
    final p = v.folk[id.clamp(0, v.folk.length - 1)];
    final tur = sim.senasteTur[p.id];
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
          'Det här är allt ${p.namn} får veta och allt modellen svarade under sin senaste tur. '
          'Världen avgör vad som faktiskt händer.',
          style: TextStyle(color: c.muted, fontSize: 12.5),
        ),
        const SizedBox(height: 10),
        if (tur == null)
          Text('${p.namn} har inte haft någon tur än.', style: TextStyle(color: c.muted))
        else ...[
          _Ruta(
            rubrik: 'Turen ${_tid(tur.timme)}${tur.klar ? ' · ${tur.sekunder.toStringAsFixed(1)} s · läste ${tur.lastaTokens} och skrev ${tur.nyaTokens} tokens' : ' · pågår'}',
            text: tur.prompt,
            farg: c.muted,
          ),
          for (final s in tur.steg) _steg(c, s),
        ],
        const SizedBox(height: 8),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('Systemprompten (samma för alla)', style: TextStyle(color: c.text, fontSize: 14)),
            children: [
              SelectableText(
                _kortaVerktyg(systemPrompt(v.r, v.sprak)),
                style: mono.copyWith(color: c.muted, fontSize: 11.5, height: 1.45),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Verktygslistan är lång JSON – visa bara namnen.
  static String _kortaVerktyg(String s) {
    final i = s.indexOf('List of tools: ');
    if (i < 0) return s;
    try {
      final lista = jsonDecode(s.substring(i + 'List of tools: '.length)) as List;
      return '${s.substring(0, i)}List of tools: ${lista.map((v) => (v as Map)['name']).join(', ')} (med beskrivningar och parametrar)';
    } catch (_) {
      return s;
    }
  }

  Widget _steg(AppColors c, TurSteg s) => switch (s.typ) {
    StegTyp.modell => _Ruta(rubrik: 'Modellen skrev', text: s.text.isEmpty ? '(inget)' : s.text, farg: c.text, mono: true),
    StegTyp.anrop => _Ruta(rubrik: 'Anrop', text: s.text, farg: Palette.violet, mono: true),
    StegTyp.resultat => _Ruta(rubrik: 'Världen svarade', text: s.text, farg: Palette.green, mono: true),
    StegTyp.stoppat => _Ruta(rubrik: 'Världen stoppade', text: s.text, farg: Palette.danger, mono: true),
    StegTyp.paminnelse => _Ruta(rubrik: 'Påminnelse', text: s.text, farg: _guld),
  };
}

class _Ruta extends StatelessWidget {
  final String rubrik, text;
  final Color farg;
  final bool mono;
  const _Ruta({required this.rubrik, required this.text, required this.farg, this.mono = false});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: farg, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rubrik, style: TextStyle(color: farg, fontSize: 11.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          SelectableText(
            text,
            style: mono
                ? _monoStil.copyWith(color: c.text, fontSize: 12.5, height: 1.4)
                : TextStyle(color: c.text, fontSize: 13, height: 1.4),
          ),
        ],
      ),
    );
  }
}

const _monoStil = mono;

// ───────────────────────────────────────────── börja om

class _AterstallDialog extends StatefulWidget {
  final Installningar inst;
  final List<ModelInfo> modeller;
  final ModelInfo? modell;
  const _AterstallDialog({required this.inst, required this.modeller, required this.modell});
  @override
  State<_AterstallDialog> createState() => _AterstallDialogState();
}

class _AterstallDialogState extends State<_AterstallDialog> {
  late int _antal = widget.inst.antal;
  late int _fro = widget.inst.fro;
  late Sprak _sprak = widget.inst.sprak;
  late ModelInfo? _modell = widget.modell;
  late final _froText = TextEditingController(text: '$_fro');

  @override
  void dispose() {
    _froText.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AlertDialog(
      backgroundColor: c.surface,
      title: Text('Ny by', style: serif.copyWith(color: c.text)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Allt nuvarande försvinner: invånare, ägodelar och historik.', style: TextStyle(color: c.muted, fontSize: 13)),
            const SizedBox(height: 16),
            Text('Invånare: $_antal', style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
            Slider(value: _antal.toDouble(), min: 2, max: 8, divisions: 6, onChanged: (v) => setState(() => _antal = v.round())),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _froText,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Frö (samma frö ger samma invånare)'),
                    onChanged: (t) => _fro = int.tryParse(t) ?? _fro,
                  ),
                ),
                IconButton(
                  tooltip: 'Slumpa',
                  icon: const Icon(Icons.casino_outlined),
                  onPressed: () => setState(() {
                    _fro = math.Random().nextInt(100000);
                    _froText.text = '$_fro';
                  }),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Språk i invånarnas huvuden', style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            SegmentedButton<Sprak>(
              segments: const [
                ButtonSegment(value: Sprak.engelska, label: Text('Engelska')),
                ButtonSegment(value: Sprak.svenska, label: Text('Svenska')),
              ],
              selected: {_sprak},
              onSelectionChanged: (s) => setState(() => _sprak = s.first),
            ),
            const SizedBox(height: 4),
            Text(
              'LFM2.5 är tränad på engelska och följer reglerna bäst så. Loggen visas alltid på svenska.',
              style: TextStyle(color: c.muted, fontSize: 12),
            ),
            if (widget.modeller.length > 1) ...[
              const SizedBox(height: 16),
              Text('Modell', style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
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
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Avbryt')),
        FilledButton(
          onPressed: () => Navigator.pop(context, (widget.inst.copyWith(antal: _antal, fro: _fro, sprak: _sprak), _modell)),
          child: const Text('Skapa byn'),
        ),
      ],
    );
  }
}
