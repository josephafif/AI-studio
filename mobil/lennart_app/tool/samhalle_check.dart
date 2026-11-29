// Kör samhällssimuleringen med den riktiga motorn i terminalen:
// LD_LIBRARY_PATH=<mapp med liblmengine.so> dart run tool/samhalle_check.dart <modell.lmod> <tok.json> [turer] [antal] [frö]
import 'dart:io';

import '../lib/core/engine.dart';
import '../lib/samhalle/motorhjarna.dart';
import '../lib/samhalle/simulering.dart';
import '../lib/samhalle/varld.dart';

Future<void> main(List<String> a) async {
  final motor = LennartEngine();
  await motor.load('lfm', a[0], a[1]);
  final turer = a.length > 2 ? int.parse(a[2]) : 6;
  final sim = Simulering(
    MotorHjarna(motor),
    inst: Installningar(antal: a.length > 3 ? int.parse(a[3]) : 4, fro: a.length > 4 ? int.parse(a[4]) : 1, temperatur: double.parse(Platform.environment['TEMPERATUR'] ?? '0.3')),
  );
  final v0 = sim.varld;
  for (final p in v0.folk) {
    print('${p.namn} – ${p.yrke.en}, ${personligheter[p.personlighet].en}; mål: ${malLista[p.mal].en}');
  }
  for (var i = 0; i < turer; i++) {
    final timme = sim.varld.timme;
    await sim.steg();
    final t = sim.turer.isEmpty ? null : sim.turer.last;
    if (t == null) continue;
    final p = sim.varld.folk[t.vem];
    final kort = Platform.environment['KORT'] != null;
    if (kort) {
      final anrop = [for (final s in t.steg) if (s.typ == StegTyp.anrop) s.text else if (s.typ == StegTyp.stoppat) '✗${s.text}' else if (s.typ == StegTyp.paminnelse) '(påminnelse)'];
      stdout.writeln('[$timme] ${p.namn.padRight(7)} ${anrop.join(' → ')}');
    } else {
      stdout.writeln('\n== ${p.namn} (timme $timme) ${t.sekunder.toStringAsFixed(1)} s, läste ${t.lastaTokens}, skrev ${t.nyaTokens}');
      for (final s in t.steg) {
        stdout.writeln('  ${s.typ.name.padRight(10)} ${s.text.replaceAll('\n', ' ⏎ ')}');
      }
    }
    if (sim.fel != null) {
      print('FEL: ${sim.fel}');
      break;
    }
  }
  print('\nLoggen:');
  for (final h in Platform.environment['KORT'] != null ? <Handelse>[] : sim.varld.logg) {
    print('  [${h.timme}] ${h.text}');
  }
  print('\nLäge:');
  for (final p in sim.varld.folk) {
    print('  ${p.namn}: ${p.mynt} mynt, ${p.mat} mat, ${p.vatten} vatten, hunger ${p.hunger}, törst ${p.torst}, energi ${p.energi}, hälsa ${p.halsa}${p.levande ? '' : ' (död)'}');
  }
  print('Modelltid ${sim.modellSekunder.toStringAsFixed(1)} s, ${sim.modellTokens} nya tokens');
  exit(0);
}
