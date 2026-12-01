import 'package:flutter/material.dart';

import 'package:file_selector/file_selector.dart';

import '../agent/verktyg.dart';
import '../core/catalog.dart';
import '../core/prefs.dart';
import '../core/engine.dart';
import 'ascii.dart';
import 'glass.dart';
import 'theme.dart';

bool _isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 860;

/// Telefonen: ark som glider upp underifrån. Datorn: en dialog mitt på skärmen.
Future<T?> _present<T>(BuildContext context, WidgetBuilder builder, {bool scrollControlled = false, double maxWidth = 500}) {
  if (_isWide(context)) {
    return showDialog<T>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: builder(ctx),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(context: context, isScrollControlled: scrollControlled, builder: builder);
}

Widget _sheet(BuildContext context, {String? title, required List<Widget> children}) {
  final c = context.c;
  final wide = _isWide(context);
  // Material (inte en dekorerad Container) så att tryck- och hovringseffekter syns på raderna.
  return Container(
    margin: wide ? EdgeInsets.zero : const EdgeInsets.fromLTRB(8, 0, 8, 8),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(28),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: c.dark ? 0.45 : 0.14), blurRadius: 30)],
    ),
    child: Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: c.stroke),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(8, 10, 8, 12 + MediaQuery.of(context).padding.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!wide)
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: c.stroke, borderRadius: BorderRadius.circular(4)),
                ),
              ),
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
                child: Text(
                  title,
                  style: TextStyle(color: c.text, fontSize: 17, fontWeight: FontWeight.w700),
                ),
              )
            else
              const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    ),
  );
}

Widget _section(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
  child: Text(
    text.toUpperCase(),
    style: TextStyle(color: context.c.muted, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.8),
  ),
);

/// Resultat från modellväljaren.
sealed class ModelPick {}

class PickModel extends ModelPick {
  final ModelInfo model;
  PickModel(this.model);
}

class PickImport extends ModelPick {}

/// Modellväljaren i inmatningsfältet (som i Claude-appen): modeller överst, tänkande under.
/// Effortnivån ändras direkt via [onEffort]; att välja en modell stänger arket.
Future<ModelPick?> pickModel(
  BuildContext context, {
  required List<ModelInfo> models,
  required String currentId,
  required Effort effort,
  required void Function(Effort) onEffort,
}) {
  var current = effort;
  return _present<ModelPick>(
    context,
    scrollControlled: true,
    maxWidth: 860,
    (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = ctx.c;
        // Kompakt: en tät rad per modell, tänkandet som en rad med fyra knappar (beskrivningen av den valda under).
        final modelRows = [
          _section(ctx, 'Modell'),
          for (final m in models.reversed)
            _Row(
              tat: true,
              leading: ModelIcon(size: 28, color: m.color, label: m.badge),
              title: m.name,
              meta: m.paramsLabel,
              badge: m == models.last ? 'nyast' : null,
              subtitle: m.description,
              selected: m.id == currentId,
              onTap: () => Navigator.pop(ctx, PickModel(m)),
            ),
        ];
        // En resonerande modell (t.ex. Lennart 5.0) tänker i ord före svaret i stället för att skriva utkast.
        final resonerar = models.where((m) => m.id == currentId).firstOrNull?.json['tanker'] == true;
        String beskrivning(Effort e) => !resonerar
            ? e.description
            : switch (e) {
                Effort.snabb => 'Svarar direkt, utan att resonera först',
                Effort.medel => 'Resonerar en stund innan svaret',
                Effort.djup => 'Resonerar längre innan svaret',
                Effort.djupPlus => 'Resonerar så länge det behövs (upp till 1 024 tokens)',
              };
        final effortRows = [
          _section(ctx, 'Tänkande'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                for (final e in Effort.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: _EffortKnapp(
                        effort: e,
                        selected: e == current,
                        onTap: () {
                          setState(() => current = e);
                          onEffort(e);
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              child: Text(
                beskrivning(current),
                key: ValueKey(current),
                maxLines: 2,
                style: TextStyle(color: c.muted, fontSize: 12.5),
              ),
            ),
          ),
        ];
        final importRow = Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: TextButton.icon(
            onPressed: () => Navigator.pop(ctx, PickImport()),
            style: TextButton.styleFrom(foregroundColor: c.text, visualDensity: VisualDensity.compact),
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Lägg till modell från fil', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
        );
        final hojd = MediaQuery.of(ctx).size.height;
        // Datorn: modeller till vänster, tänkande till höger. Telefonen: modellerna rullar, tänkandet står kvar under.
        if (_isWide(ctx)) {
          return _sheet(
            ctx,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: hojd * 0.82),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: modelRows),
                        ),
                      ),
                      Container(width: 1, margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 14), color: c.stroke),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [...effortRows, const Spacer(), importRow]),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        return _sheet(
          ctx,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: hojd * 0.5),
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: modelRows),
              ),
            ),
            Divider(color: c.stroke, height: 12, indent: 14, endIndent: 14),
            ...effortRows,
            importRow,
          ],
        );
      },
    ),
  );
}

/// En av fyra knappar för tänkandet: staplar och namn.
class _EffortKnapp extends StatelessWidget {
  final Effort effort;
  final bool selected;
  final VoidCallback onTap;
  const _EffortKnapp({required this.effort, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: selected ? c.accent.withValues(alpha: 0.14) : c.bubble.withValues(alpha: 0.6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? c.accent.withValues(alpha: 0.7) : Colors.transparent),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _EffortBars(level: effort.index, color: c.accent, liten: true),
              const SizedBox(height: 3),
              Text(
                effort.label,
                maxLines: 1,
                style: TextStyle(color: selected ? c.text : c.muted, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tre staplar som visar hur mycket modellen tänker.
class _EffortBars extends StatelessWidget {
  final int level;
  final Color color;
  final bool liten;
  const _EffortBars({required this.level, required this.color, this.liten = false});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: liten ? 26 : 36,
    height: liten ? 18 : 36,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 4; i++)
          Container(
            width: liten ? 3.5 : 4.5,
            height: liten ? 5.0 + i * 4 : 7.0 + i * 5,
            margin: EdgeInsets.symmetric(horizontal: liten ? 1.1 : 1.3, vertical: liten ? 0 : 7),
            decoration: BoxDecoration(color: i <= level ? color : context.c.stroke, borderRadius: BorderRadius.circular(2)),
          ),
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  final Widget leading;
  final String title;
  final String? subtitle, badge, meta;
  final bool selected, tat;
  final VoidCallback onTap;
  const _Row({
    required this.leading,
    required this.title,
    this.subtitle,
    this.badge,
    this.meta,
    this.selected = false,
    this.tat = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: tat ? 5 : 9),
        child: Row(
          children: [
            SizedBox(width: tat ? 32 : 40, child: Center(child: leading)),
            SizedBox(width: tat ? 10 : 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: TextStyle(color: c.text, fontSize: tat ? 15 : 15.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (meta != null) ...[
                        const SizedBox(width: 6),
                        Text(meta!, style: TextStyle(color: c.muted, fontSize: 12)),
                      ],
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
                          child: Text(
                            badge!,
                            style: TextStyle(color: c.accent, fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.muted, fontSize: tat ? 12 : 12.5),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: 28,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: selected ? 1 : 0,
                child: Icon(Icons.check_rounded, color: c.accent, size: 22),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Vad plusknappen i inmatningsfältet kan göra.
enum PlusAction { importModel, settings, agent, newChat }

Future<PlusAction?> plusMenu(BuildContext context) => _present<PlusAction>(context, (ctx) {
  final c = ctx.c;
  return _sheet(
    ctx,
    children: [
      _Row(
        leading: Icon(Icons.download_rounded, color: c.text),
        title: 'Importera modell',
        subtitle: 'Installera ett .lennart-paket',
        onTap: () => Navigator.pop(ctx, PlusAction.importModel),
      ),
      _Row(
        leading: Icon(Icons.tune_rounded, color: c.text),
        title: 'Inställningar',
        subtitle: 'Temperatur, svarslängd och utseende',
        onTap: () => Navigator.pop(ctx, PlusAction.settings),
      ),
      _Row(
        leading: Icon(Icons.handyman_outlined, color: c.text),
        title: 'Agent och verktyg',
        subtitle: Prefs.agent ? 'På · /hjälp visar kommandona' : 'Av · förhandsvisning',
        onTap: () => Navigator.pop(ctx, PlusAction.agent),
      ),
      _Row(
        leading: Icon(Icons.edit_outlined, color: c.text),
        title: 'Nytt samtal',
        onTap: () => Navigator.pop(ctx, PlusAction.newChat),
      ),
    ],
  );
});

/// Agentläge, arbetsmapp och verktygen.
Future<void> agentSettings(BuildContext context) => _present<void>(
  context,
  scrollControlled: true,
  (ctx) => StatefulBuilder(
    builder: (ctx, setState) {
      final c = ctx.c;
      final mapp = Prefs.arbetsmapp;
      return _sheet(
        ctx,
        title: 'Agent och verktyg',
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    value: Prefs.agent,
                    onChanged: (v) => setState(() => Prefs.agent = v),
                    title: Text(
                      'Agentläge',
                      style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      'Lennart använder verktygen själv när du frågar, t.ex. "vad är klockan?" eller "hur många km är 3 mil?". '
                      'Dagens modeller får hjälp av appens verktygssinne att känna igen frågorna; Lennart 4 tränas att välja själv. '
                      'Du kan också köra verktygen direkt med kommandon, t.ex. /räkna 12*7.',
                      style: TextStyle(color: c.muted, fontSize: 12.5),
                    ),
                  ),
                  if (Catalog.isDesktop)
                    _Row(
                      leading: Icon(Icons.folder_open_rounded, color: c.text),
                      title: 'Arbetsmapp',
                      subtitle: mapp ?? 'Lennart-anteckningar i Dokument. Tryck för att välja en annan mapp.',
                      onTap: () async {
                        final d = await getDirectoryPath(confirmButtonText: 'Välj mapp');
                        if (d != null) setState(() => Prefs.arbetsmapp = d);
                      },
                    )
                  else
                    _Row(
                      leading: Icon(Icons.sticky_note_2_outlined, color: c.text),
                      title: 'Anteckningar',
                      subtitle: 'Sparas i appen. Filverktygen arbetar bara där.',
                      onTap: () {},
                    ),
                  _section(ctx, 'Verktyg'),
                  for (final v in standardVerktyg())
                    _Row(
                      leading: Icon(
                        v.andrar ? Icons.lock_outline_rounded : Icons.build_outlined,
                        color: v.andrar ? Palette.danger : c.text,
                        size: 20,
                      ),
                      title: kommandoFor(v.namn),
                      subtitle: v.beskrivning,
                      onTap: () {},
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
                    child: Text(
                      'Kommandon du skriver körs direkt. När Lennart själv vill använda ett verktyg som ändrar något (låset), '
                      't.ex. skriva en anteckning eller lägga till på en lista, frågar appen dig först. '
                      'Inga verktyg kör program eller går ut på internet.',
                      style: TextStyle(color: c.muted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  ),
);

/// Kommandot som kör ett verktyg direkt från inmatningsfältet.
String kommandoFor(String verktyg) => switch (verktyg) {
  'klocka' => '/klocka',
  'dagar_till' => '/dagar',
  'anteckna' => '/anteckna',
  'raknare' => '/räkna',
  'kalender' => '/vecka',
  'helgdagar' => '/helgdagar',
  'omvandla' => '/omvandla',
  'slumpa' => '/slumpa',
  'losenord' => '/lösenord',
  'att_gora' => '/attgöra',
  'textinfo' => '/ord',
  'lista_mapp' => '/lista',
  'las_fil' => '/läs',
  'sok_i_filer' => '/sök',
  'skriv_fil' => '/skriv',
  _ => '/$verktyg',
};

/// Temperatur, längd, top-k – och utseende.
Future<GenSettings?> editSettings(BuildContext context, GenSettings current, ModelInfo model, {LennartEngine? engine}) {
  var s = current;
  final gpuFore = Prefs.gpu;
  String gpuText() {
    if (!Prefs.gpu && Prefs.gpuKrasch != null) return 'Av efter en krasch (vid: ${Prefs.gpuKrasch}). Slå på för att prova igen.';
    if (!Prefs.gpu) {
      return Catalog.isDesktop
          ? 'Av. Allt räknas på processorn.'
          : 'Av. Grafikkortet är nytt på telefoner – slå på för att prova. Kraschar appen stängs det av automatiskt.';
    }
    if (Prefs.gpu != gpuFore) return 'Gäller från nästa svar (modellen läses in igen).';
    if (engine?.gpu != null) return 'Används: ${engine!.gpu}';
    if (engine?.gpuOrsak != null) return engine!.gpuOrsak!;
    return 'Lennart 5.x körs på grafikkortet när det räknar rätt och är snabbare än processorn. Det provas när modellen läses in.';
  }

  return _present<GenSettings>(
    context,
    scrollControlled: true,
    (ctx) => StatefulBuilder(
      builder: (ctx, setState) => _sheet(
        ctx,
        title: 'Inställningar',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              children: [
                _slider(
                  ctx,
                  'Temperatur',
                  s.temperature.toStringAsFixed(2),
                  'Lågt = säkra, upprepande svar. Högt = mer variation.',
                  Slider(
                    value: s.temperature,
                    min: 0,
                    max: 1.5,
                    divisions: 30,
                    onChanged: (v) => setState(() => s = s.copyWith(temperature: v)),
                  ),
                ),
                _slider(
                  ctx,
                  'Max längd',
                  '${s.maxTokens} tokens',
                  'Hur långt svaret högst får bli.',
                  Slider(
                    value: s.maxTokens.toDouble(),
                    min: 20,
                    max: 500,
                    divisions: 48,
                    onChanged: (v) => setState(() => s = s.copyWith(maxTokens: v.round())),
                  ),
                ),
                _slider(
                  ctx,
                  'Top-k',
                  s.topK == 0 ? 'av' : '${s.topK}',
                  'Väljer bara bland de k mest sannolika orden.',
                  Slider(
                    value: s.topK.toDouble(),
                    min: 0,
                    max: 100,
                    divisions: 20,
                    onChanged: (v) => setState(() => s = s.copyWith(topK: v.round())),
                  ),
                ),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  value: Prefs.gpu,
                  onChanged: (v) => setState(() => Prefs.gpu = v),
                  title: Text('Grafikkort (GPU)', style: TextStyle(color: ctx.c.text, fontWeight: FontWeight.w600)),
                  subtitle: Text(gpuText(), style: TextStyle(color: ctx.c.muted, fontSize: 12.5)),
                ),
                const SizedBox(height: 4),
                const AppearancePicker(),
                const SizedBox(height: 8),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => setState(
                        () =>
                            s = GenSettings(temperature: model.temperature, maxTokens: model.maxTokens, topK: model.topK, effort: s.effort),
                      ),
                      child: const Text('Återställ'),
                    ),
                    const Spacer(),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: ctx.c.text, foregroundColor: ctx.c.bg),
                      onPressed: () => Navigator.pop(ctx, s),
                      child: const Text('Klar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _slider(BuildContext ctx, String label, String value, String hint, Widget slider) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Glass(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(fontWeight: FontWeight.w600, color: ctx.c.text),
            ),
            const Spacer(),
            Text(
              value,
              style: mono.copyWith(color: ctx.c.accent, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        Text(hint, style: Theme.of(ctx).textTheme.bodySmall),
        slider,
      ],
    ),
  ),
);

/// System / Ljust / Mörkt.
class AppearancePicker extends StatelessWidget {
  final bool compact; // smal sidopanel: bara ikoner
  final bool utanEtikett; // bara de tre knapparna (i en rad med annat)
  const AppearancePicker({super.key, this.compact = false, this.utanEtikett = false});
  @override
  Widget build(BuildContext context) {
    if (compact) {
      return ValueListenableBuilder<ThemeMode>(
        valueListenable: appearance,
        builder: (ctx, mode, _) => Row(
          mainAxisSize: utanEtikett ? MainAxisSize.min : MainAxisSize.max,
          children: [
            if (!utanEtikett) ...[
              Text(
                'Utseende',
                style: TextStyle(fontWeight: FontWeight.w600, color: ctx.c.text, fontSize: 13),
              ),
              const Spacer(),
            ],
            for (final (m, icon, tip) in [
              (ThemeMode.system, Icons.brightness_auto_rounded, 'Som systemet'),
              (ThemeMode.light, Icons.light_mode_rounded, 'Ljust'),
              (ThemeMode.dark, Icons.dark_mode_rounded, 'Mörkt'),
            ])
              IconButton(
                tooltip: tip,
                visualDensity: VisualDensity.compact,
                style: IconButton.styleFrom(backgroundColor: mode == m ? ctx.c.bubble : Colors.transparent),
                icon: Icon(icon, size: 18, color: mode == m ? ctx.c.accent : ctx.c.muted),
                onPressed: () => appearance.set(m),
              ),
          ],
        ),
      );
    }
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: appearance,
      builder: (ctx, mode, _) => Glass(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Utseende',
              style: TextStyle(fontWeight: FontWeight.w600, color: ctx.c.text),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto_rounded, size: 18), label: Text('System')),
                  ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_rounded, size: 18), label: Text('Ljust')),
                  ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_rounded, size: 18), label: Text('Mörkt')),
                ],
                selected: {mode},
                onSelectionChanged: (v) => appearance.set(v.first),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
