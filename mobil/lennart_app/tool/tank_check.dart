// Provar en resonerande modell genom appens hela chattflöde:
// LD_LIBRARY_PATH=<mapp> dart run tool/tank_check.dart <mapp> <modell-id> [snabb|medel|djup] "fråga" ...
import 'dart:io';

import '../lib/core/engine.dart';
import '../lib/core/tokenizer.dart';

Future<void> main(List<String> a) async {
  final e = LennartEngine();
  await e.load(a[1], '${a[0]}/${a[1]}.lmod', '${a[0]}/${a[1]}.tok.json');
  final effort = Effort.values.firstWhere((x) => x.name == a[2]);
  for (final fraga in a.sublist(3)) {
    final tanke = StringBuffer(), svar = StringBuffer();
    var info = '';
    await for (final h in e.generate([ChatTurn(true, fraga)], GenSettings(temperature: 0.3, maxTokens: 200, effort: effort))) {
      switch (h) {
        case GenTanke(:final text):
          tanke.write(text);
        case GenTankeKlar(:final seconds, :final tokens):
          info = 'resonerade $tokens tokens på ${seconds.toStringAsFixed(1)} s';
        case GenToken(:final text):
          svar.write(text);
        case GenDone():
          info += ' · svar ${h.tokens} tokens på ${h.seconds.toStringAsFixed(1)} s (${h.tokensPerSecond.toStringAsFixed(1)} tok/s)';
        default:
      }
    }
    print('\n### $fraga [$effort] $info');
    if (tanke.isNotEmpty) print('TANKE: ${tanke.toString().trim().replaceAll('\n', ' ⏎ ')}');
    print('SVAR: ${svar.toString().trim()}');
  }
  exit(0);
}
