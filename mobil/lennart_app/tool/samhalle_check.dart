// Kör ett samtalsexperiment med den riktiga motorn i terminalen:
// LD_LIBRARY_PATH=<mapp med liblmengine.so> dart run tool/samhalle_check.dart <modell.lmod> <tok.json> [rundor] [antal] [frö] [samtal|resurser] [export.json]
import 'dart:convert';
import 'dart:io';

import '../lib/core/engine.dart';
import '../lib/samhalle/motorhjarna.dart';
import '../lib/samhalle/simulering.dart';
import '../lib/samhalle/varld.dart';

Future<void> main(List<String> a) async {
  final motor = LennartEngine();
  await motor.load('lfm', a[0], a[1]);
  final rundor = a.length > 2 ? int.parse(a[2]) : 2;
  final sim = Simulering(
    MotorHjarna(motor),
    inst: Installningar(
      antal: a.length > 3 ? int.parse(a[3]) : 4,
      fro: a.length > 4 ? int.parse(a[4]) : 1,
      scenario: a.length > 5 && a[5] == 'resurser' ? Scenario.resurser : Scenario.samtal,
      temperatur: double.parse(Platform.environment['TEMPERATUR'] ?? '0.8'),
      minne: Platform.environment['MINNE'] != '0',
    ),
  );
  final v = sim.varld;
  final visat = <int, int>{};
  var logg = 0;
  while (v.dag <= rundor && v.levande.isNotEmpty) {
    await sim.steg();
    if (sim.fel != null) {
      print('FEL: ${sim.fel}');
      break;
    }
    for (final s in v.samtal) {
      while (s.repliker.length > (visat[s.id] ?? 0)) {
        if ((visat[s.id] ?? 0) == 0) stdout.writeln('\n— ${v.r.resurser ? 'Dag' : 'Runda'} ${s.dag}: ${v.folk[s.a].namn} och ${v.folk[s.b].namn}');
        final r = s.repliker[visat[s.id] ?? 0];
        final h = r.handlingar.map((h) => '${h.ok ? '✓' : '✗'} ${h.namn} → ${h.utfall}').join('; ');
        stdout.writeln('  ${v.folk[r.vem].namn}: ${r.text}${h.isEmpty ? '' : '   [$h]'}');
        visat[s.id] = (visat[s.id] ?? 0) + 1;
      }
    }
    while (logg < v.logg.length) {
      final l = v.logg[logg++];
      if (l.typ == HandelseTyp.maltid || l.typ == HandelseTyp.dod) stdout.writeln('  ** ${l.text}');
    }
  }
  print('\nModelltid ${sim.modellSekunder.toStringAsFixed(1)} s för ${sim.modellRepliker} repliker');
  if (a.length > 6) File(a[6]).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(sim.exportera(modell: 'lfm2-5-350m')));
  exit(0);
}
