// Läser ett modellpaket (.lennart) från tools/exportera_mobil.py --paket:
//   "LENPKG01" | uint32 längd | JSON {"entry": {...}, "tokenizer": {...}} | utfyllnad till 4096 | .lmod-data
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class PackageResult {
  final Map<String, dynamic> entry;
  PackageResult(this.entry);
}

/// Ett delat paket heter "<namn>.del<k>av<n>.lennart" (delarna är bitar av samma .lennart-fil i ordning).
final delMonster = RegExp(r'^(.*)\.del(\d+)av(\d+)\.lennart$', caseSensitive: false);

String _filnamn(String path) => path.split(RegExp(r'[/\\]')).last;

/// Ordnar delarna i ett delat paket och kontrollerar att alla finns. Ett vanligt paket returneras som det är.
List<String> ordnaDelar(List<String> paths) {
  final delar = <int, String>{};
  String? bas;
  int? antal;
  for (final p in paths) {
    final m = delMonster.firstMatch(_filnamn(p));
    if (m == null) {
      if (paths.length == 1) return paths;
      throw const FormatException('Välj antingen ett .lennart-paket eller alla delar av ett delat paket');
    }
    final b = m[1]!.toLowerCase(), k = int.parse(m[2]!), n = int.parse(m[3]!);
    if ((bas != null && b != bas) || (antal != null && n != antal) || k < 1 || k > n) {
      throw const FormatException('Delarna hör inte till samma paket');
    }
    bas = b;
    antal = n;
    delar[k] = p;
  }
  final saknas = [for (var k = 1; k <= antal!; k++) if (!delar.containsKey(k)) k];
  if (saknas.isNotEmpty) {
    throw FormatException('Del ${saknas.join(', ')} av $antal saknas. Välj alla $antal delarna på en gång.');
  }
  return [for (var k = 1; k <= antal; k++) delar[k]!];
}

/// Installerar ett paket. [paths] är en .lennart-fil eller alla delar av ett delat paket, i ordning.
Future<PackageResult> installPackage(String path, String modelsDir) => installPackageParts([path], modelsDir);

Future<PackageResult> installPackageParts(List<String> paths, String modelsDir) async {
  final raf = await File(paths.first).open();
  try {
    final head = await raf.read(12);
    if (head.length < 12 || ascii.decode(head.sublist(0, 8), allowInvalid: true) != 'LENPKG01') {
      throw const FormatException('Filen är inte ett Lennart-modellpaket (.lennart)');
    }
    final len = ByteData.sublistView(Uint8List.fromList(head), 8, 12).getUint32(0, Endian.little);
    final meta = jsonDecode(utf8.decode(await raf.read(len))) as Map<String, dynamic>;
    final entry = Map<String, dynamic>.from(meta['entry'] as Map);
    final id = entry['id'] as String;
    if (!RegExp(r'^[a-z0-9-]{1,60}$').hasMatch(id)) throw const FormatException('Ogiltigt modell-id i paketet');
    final dataStart = ((12 + len) + 4095) ~/ 4096 * 4096;
    await File('$modelsDir/$id.tok.json').writeAsString(jsonEncode(meta['tokenizer']));
    final tmp = File('$modelsDir/$id.lmod.tmp');
    final ut = tmp.openWrite();
    try {
      await ut.addStream(File(paths.first).openRead(dataStart));
      for (final p in paths.skip(1)) {
        await ut.addStream(File(p).openRead());
      }
    } finally {
      await ut.close();
    }
    final check = await tmp.open();
    final magic = ascii.decode(await check.read(8), allowInvalid: true);
    await check.close();
    final storlek = entry['lmod_storlek'];
    if (magic != 'LMOD0001' || (storlek is int && await tmp.length() != storlek)) {
      await tmp.delete();
      throw FormatException(paths.length > 1
          ? 'Modelldata är skadade eller ofullständiga – är alla delar hela?'
          : 'Modelldata i paketet är skadade');
    }
    await tmp.rename('$modelsDir/$id.lmod');
    return PackageResult(entry);
  } finally {
    await raf.close();
  }
}
