// Installerar ett delat paket via appens kod och låter modellen svara:
// LD_LIBRARY_PATH=<mapp> dart run tool/delar_check.dart <tom mapp> <del1> <del2> ...
import 'dart:io';

import '../lib/core/engine.dart';
import '../lib/core/package.dart';
import '../lib/core/tokenizer.dart';

Future<void> main(List<String> a) async {
  final sw = Stopwatch()..start();
  final r = await installPackageParts(ordnaDelar(a.sublist(1).reversed.toList()), a[0]);
  final id = r.entry['id'];
  stdout.writeln('Installerad: ${r.entry['name']} ($id) från ${a.length - 1} delar på ${sw.elapsedMilliseconds} ms');
  final e = LennartEngine();
  await e.load(id, '${a[0]}/$id.lmod', '${a[0]}/$id.tok.json');
  final b = StringBuffer();
  await for (final ev in e.generate([const ChatTurn(true, 'Vad heter Sveriges huvudstad?')],
      const GenSettings(temperature: 0.2, maxTokens: 40, effort: Effort.snabb))) {
    if (ev is GenToken) b.write(ev.text);
  }
  stdout.writeln('Svar (Snabb): ${b.toString().trim()}');
  exit(0);
}
