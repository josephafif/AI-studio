// Mäter var tiden går per token: motorn (eval) och arbetet i Dart med logits (128 000 tal för LFM).
// LD_LIBRARY_PATH=<mapp med liblmengine.so> dart run tool/fart_check.dart <modell.lmod> [trådar]
import 'dart:math' as math;
import 'dart:typed_data';

import '../lib/core/ffi.dart';

void main(List<String> a) {
  print('ny motor: ${NativeModel.lib.providesSymbol('lm_set_snabb')}');
  final m = NativeModel.load(a[0], a.length > 1 ? int.parse(a[1]) : 3);
  m.eval([1, 2, 3, 4, 5]);
  final n = 30;
  var sw = Stopwatch()..start();
  for (var i = 0; i < n; i++) {
    m.eval([100 + i]);
  }
  final evalMs = sw.elapsedMicroseconds / 1000 / n;
  final banned = <int>{5, 6, 7};
  final pen = <int, double>{for (var i = 0; i < 64; i++) i * 37: 1.0};
  sw = Stopwatch()..start();
  var dummy = 0.0;
  for (var i = 0; i < n; i++) {
    final cur = Float32List.fromList(m.logits);
    double val(int i) => banned.contains(i) ? double.negativeInfinity : (pen[i] ?? cur[i]);
    for (var j = 0; j < cur.length; j++) {
      dummy += val(j);
    }
  }
  final distMs = sw.elapsedMicroseconds / 1000 / n;
  sw = Stopwatch()..start();
  for (var i = 0; i < n; i++) {
    final row = m.logits;
    var mx = double.negativeInfinity;
    for (var j = 0; j < row.length; j++) {
      if (row[j] > mx) mx = row[j];
    }
    var s = 0.0;
    for (var j = 0; j < row.length; j++) {
      s += math.exp(row[j] - mx);
    }
    dummy += s;
  }
  final lseMs = sw.elapsedMicroseconds / 1000 / n;
  print('eval ${evalMs.toStringAsFixed(1)} ms (${(1000 / evalMs).toStringAsFixed(1)} tok/s) · kopiera+fördelning ${distMs.toStringAsFixed(1)} ms · logsumexp ${lseMs.toStringAsFixed(1)} ms  ($dummy)'.replaceAll(RegExp(r'\(\-?[\d.e+-]+\)$'), ''));
}
