// Delade modellpaket: en stor .lennart-fil i flera delar ("<namn>.del<k>av<n>.lennart") som appen sätter ihop.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lennart_app/core/package.dart';

/// Ett litet paket: LENPKG01 | längd | JSON | utfyllnad till 4096 | modelldata som börjar med LMOD0001.
Uint8List paket(Uint8List data, {bool medStorlek = true}) {
  final head = utf8.encode(jsonEncode({
    'entry': {'id': 'test-modell', 'name': 'Test', if (medStorlek) 'lmod_storlek': data.length},
    'tokenizer': {'format': 'test'},
  }));
  final b = BytesBuilder()
    ..add(ascii.encode('LENPKG01'))
    ..add((ByteData(4)..setUint32(0, head.length, Endian.little)).buffer.asUint8List())
    ..add(head);
  b.add(Uint8List((4096 - b.length % 4096) % 4096));
  b.add(data);
  return b.toBytes();
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('delat'));
  tearDown(() => tmp.deleteSync(recursive: true));

  final data = Uint8List.fromList([...ascii.encode('LMOD0001'), for (var i = 0; i < 20000; i++) i % 251]);

  List<String> dela(Uint8List hel, int n, {String namn = 'test-modell'}) {
    final storlek = (hel.length / n).ceil();
    return [
      for (var k = 0; k < n; k++)
        (File('${tmp.path}/$namn.del${k + 1}av$n.lennart')
              ..writeAsBytesSync(hel.sublist(k * storlek, ((k + 1) * storlek).clamp(0, hel.length))))
            .path,
    ];
  }

  test('delarna sätts ihop till samma modell, i vilken ordning de än väljs', () async {
    final delar = dela(paket(data), 3);
    final ut = Directory('${tmp.path}/modeller')..createSync();
    final r = await installPackageParts(ordnaDelar(delar.reversed.toList()), ut.path);
    expect(r.entry['id'], 'test-modell');
    expect(File('${ut.path}/test-modell.lmod').readAsBytesSync(), data);
    expect(File('${ut.path}/test-modell.tok.json').existsSync(), isTrue);
  });

  test('ett vanligt paket fungerar som förut', () async {
    final f = File('${tmp.path}/hel.lennart')..writeAsBytesSync(paket(data));
    final r = await installPackageParts(ordnaDelar([f.path]), tmp.path);
    expect(r.entry['name'], 'Test');
    expect(File('${tmp.path}/test-modell.lmod').lengthSync(), data.length);
  });

  test('saknade delar och delar från olika paket avvisas', () {
    final delar = dela(paket(data), 4);
    expect(() => ordnaDelar([delar[0], delar[1], delar[3]]), throwsA(isA<FormatException>().having((e) => e.message, 'text', contains('Del 3 av 4 saknas'))));
    final andra = dela(paket(data), 4, namn: 'annan');
    expect(() => ordnaDelar([delar[0], andra[1], delar[2], delar[3]]), throwsFormatException);
    expect(() => ordnaDelar([delar[0], '${tmp.path}/vanlig.lennart']), throwsFormatException);
  });

  test('en del som blivit kortare upptäcks på storleken', () async {
    final delar = dela(paket(data), 3);
    final sista = File(delar[2]);
    sista.writeAsBytesSync(sista.readAsBytesSync().sublist(0, 100));
    expect(() => installPackageParts(ordnaDelar(delar), tmp.path), throwsFormatException);
    expect(File('${tmp.path}/test-modell.lmod').existsSync(), isFalse);
  });
}
