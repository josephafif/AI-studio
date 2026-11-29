// Kör samtalsbyn med den riktiga motorn i terminalen:
// LD_LIBRARY_PATH=<mapp med liblmengine.so> dart run tool/samhalle_check.dart <modell.lmod> <tok.json> [dagar] [antal] [frö]
import 'dart:io';

import '../lib/core/engine.dart';
import '../lib/samhalle/motorhjarna.dart';
import '../lib/samhalle/simulering.dart';
import '../lib/samhalle/varld.dart';

Future<void> main(List<String> a) async {
  final motor = LennartEngine();
  await motor.load('lfm', a[0], a[1]);
  final dagar = a.length > 2 ? int.parse(a[2]) : 1;
  final sim = Simulering(
    MotorHjarna(motor),
    inst: Installningar(
      antal: a.length > 3 ? int.parse(a[3]) : 4,
      fro: a.length > 4 ? int.parse(a[4]) : 1,
      temperatur: double.parse(Platform.environment['TEMPERATUR'] ?? '0.8'),
    ),
  );
  final v = sim.varld;
  for (final p in v.folk) {
    print('${p.namn} – ${p.yrke.en}, ${personligheter[p.personlighet].en}; ${intressen[p.intresse].en} Mål: ${malLista[p.mal].en}');
  }
  var visade = 0;
  while (sim.varld.dag <= dagar && sim.varld.levande.isNotEmpty) {
    await sim.steg();
    if (sim.fel != null) {
      print('FEL: ${sim.fel}');
      break;
    }
    for (final s in v.samtal) {
      while (s.repliker.length > (_visat[s.id] ?? 0)) {
        if ((_visat[s.id] ?? 0) == 0) stdout.writeln('\n— Dag ${s.dag}: ${v.folk[s.a].namn} och ${v.folk[s.b].namn} ${platser[s.plats].sv}');
        final r = s.repliker[_visat[s.id] ?? 0];
        final h = r.handlingar.map((h) => '${h.ok ? '✓' : '✗'} ${h.namn}${h.arg.isEmpty ? '' : h.arg} → ${h.utfall}').join('; ');
        stdout.writeln('  ${v.folk[r.vem].namn}: ${r.text}${h.isEmpty ? '' : '   [$h]'}');
        _visat[s.id] = (_visat[s.id] ?? 0) + 1;
      }
    }
    while (visade < v.logg.length) {
      final l = v.logg[visade++];
      if (l.typ == HandelseTyp.maltid || l.typ == HandelseTyp.dod || l.typ == HandelseTyp.tid) stdout.writeln('  ** ${l.text}');
    }
  }
  print('\nLäge:');
  for (final p in v.folk) {
    print('  ${p.namn}: ${p.mynt} mynt, ${p.mat} mat, ${p.vatten} vatten, hälsa ${p.halsa}, ${p.affarer} affärer, ${p.gavorGivna} gåvor${p.levande ? '' : ' (död)'}');
  }
  print('Åsikter: ${[for (final p in v.folk) for (final o in v.folk) if (p.id != o.id && v.asikt(p.id, o.id) != 0) '${p.namn}→${o.namn} ${v.asikt(p.id, o.id)}'].join(', ')}');
  print('Modelltid ${sim.modellSekunder.toStringAsFixed(1)} s för ${sim.modellRepliker} repliker');
  exit(0);
}

final _visat = <int, int>{};
