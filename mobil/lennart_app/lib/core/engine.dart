// Kör modellen i en egen isolat så att gränssnittet aldrig fryser medan Lennart tänker.
import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path_provider/path_provider.dart';

import 'ffi.dart';
import 'generering.dart';
import 'prefs.dart';
import 'tokenizer.dart';

/// Hur mycket Lennart får "tänka" innan svaret visas.
///
/// En liten språkmodell kan inte resonera i flera steg, men den kan skriva flera utkast och
/// bedöma dem själv: varje utkast poängsätts efter hur säker modellen är på sina egna ord
/// (medel-logsannolikhet), hur mycket det upprepar sig och om det avslutades naturligt.
/// Utkast som tidigt ser sämre ut än det bästa hittills avbryts för att spara tid.
enum Effort {
  snabb('Snabb', 'Svarar direkt med första utkastet', 1),
  medel('Medel', 'Skriver 3 utkast och väljer det bästa', 3),
  djup('Djup', 'Skriver upp till 6 utkast, sållar bort svaga tidigt', 6),
  djupPlus('Djup+', 'Bygger svaret mening för mening ur upp till 20 utkast', 20);

  /// Djup+ väljer per mening i stället för hela svar.
  bool get sentenceWise => this == Effort.djupPlus;

  final String label, description;
  final int drafts;
  const Effort(this.label, this.description, this.drafts);
}

class GenSettings {
  final double temperature;
  final int maxTokens;
  final int topK;
  final Effort effort;
  const GenSettings({this.temperature = 0.7, this.maxTokens = 200, this.topK = 40, this.effort = Effort.medel});
  GenSettings copyWith({double? temperature, int? maxTokens, int? topK, Effort? effort}) => GenSettings(
    temperature: temperature ?? this.temperature,
    maxTokens: maxTokens ?? this.maxTokens,
    topK: topK ?? this.topK,
    effort: effort ?? this.effort,
  );
}

sealed class GenEvent {}

/// En bit av det slutliga svaret (bara på nivån Snabb strömmas svaret direkt).
class GenToken extends GenEvent {
  final String text;
  GenToken(this.text);
}

/// En bit av ett utkast medan Lennart tänker.
class GenDraft extends GenEvent {
  final int index, total;
  final int segment; // mening (bara Djup+), annars -1
  final String text;
  GenDraft(this.index, this.total, this.text, {this.segment = -1});
}

/// Djup+: en mening är vald (utkast [index]) och läggs till i svaret.
class GenSegment extends GenEvent {
  final int segment, index;
  final String text;
  GenSegment(this.segment, this.index, this.text);
}

/// Ett utkast är klart (eller avbrutet för att det såg sämre ut än det bästa).
class GenDraftEnd extends GenEvent {
  final int index;
  final double score;
  final bool pruned;
  GenDraftEnd(this.index, this.score, this.pruned);
}

/// En bit av resonemanget före svaret (resonerande modeller, t.ex. Lennart 5.0).
class GenTanke extends GenEvent {
  final String text;
  GenTanke(this.text);
}

/// Resonemanget är klart; svaret kommer nu som [GenToken].
class GenTankeKlar extends GenEvent {
  final double seconds;
  final int tokens;
  GenTankeKlar(this.seconds, this.tokens);
}

/// Det utkast som valdes som svar.
class GenChosen extends GenEvent {
  final int index;
  final String text;
  GenChosen(this.index, this.text);
}

class GenDone extends GenEvent {
  final int tokens;
  final double seconds;
  final int promptTokens;
  final int drafts;
  final int passes; // framåtpass för svaret (färre än tokens när ekodekodningen träffar)
  final double? score; // modellens egen säkerhet för svaret (se _Draft.score i generering.dart)
  GenDone(this.tokens, this.seconds, this.promptTokens, this.drafts, {this.passes = 0, this.score});

  /// Lennart är osäker: i mätningar (forskning/tankeskalning) var bara ~11–21 % av svaren under
  /// den här gränsen rätt, mot ~70 % över den.
  bool get uncertain => score != null && score! < -0.5;
  double get tokensPerSecond => seconds > 0 ? tokens / seconds : 0;
}

class GenError extends GenEvent {
  final String message;
  GenError(this.message);
}

/// Styr modellisolaten. En modell är inläst åt gången.
class LennartEngine {
  SendPort? _cmd;
  final _events = StreamController<Map>.broadcast();
  final Pointer<Int32> _stop = calloc<Int32>();
  String? loadedId;
  int context = 0;

  /// Grafikkortet modellen körs på (namn och fart), eller null när den körs på processorn.
  String? gpu;

  /// Varför modellen inte körs på grafikkortet (när det inte gör det).
  String? gpuOrsak;

  /// Sant en gång efter att grafikkortet fått appen att krascha förra gången (appen visar [gpuOrsak]).
  bool nyKrasch = false;

  /// Skyddsnätet: filen finns medan grafikkortet provas. Finns den när appen startar kraschade förra försöket.
  static Future<File?> _gpuLoggfil() async {
    try {
      return File('${(await getApplicationSupportDirectory()).path}/gpu-provar.txt');
    } catch (_) {
      return null; // t.ex. i tester
    }
  }
  int _rawNr = 0;

  Future<void> _ensure() async {
    if (_cmd != null) return;
    final rp = ReceivePort();
    await Isolate.spawn(_main, rp.sendPort, debugName: 'lennart-motor');
    final ready = Completer<SendPort>();
    rp.listen((msg) {
      if (msg is SendPort) {
        ready.complete(msg);
      } else if (msg is Map) {
        _events.add(msg);
      }
    });
    _cmd = await ready.future;
  }

  Future<void> load(String id, String modelPath, String tokenizerPath) async {
    if (loadedId == id) return;
    await _ensure();
    final reply = _events.stream.firstWhere((m) => m['type'] == 'loaded' || m['type'] == 'loadError');
    final threads = (Platform.numberOfProcessors - 1).clamp(1, 8);
    loadedId = null; // den förra modellen släpps i isolaten innan den nya läses in
    final logg = await _gpuLoggfil();
    if (logg != null && await logg.exists()) {
      final rader = (await logg.readAsString()).trim().split('\n');
      final steg = rader.isEmpty ? 'okänt steg' : rader.last;
      try {
        await logg.delete();
      } catch (_) {}
      Prefs.gpu = false;
      Prefs.gpuKrasch = steg;
      nyKrasch = true;
    }
    _cmd!.send({
      'cmd': 'load',
      'model': modelPath,
      'tok': tokenizerPath,
      'threads': threads,
      'gpu': Prefs.gpu,
      if (logg != null) 'gpuLogg': logg.path,
    });
    final m = await reply;
    if (m['type'] == 'loadError') throw StateError((m['message'] as String).replaceFirst('Bad state: ', ''));
    loadedId = id;
    context = m['context'] as int;
    gpu = m['gpu'] as String?;
    gpuOrsak = m['orsak'] as String?;
    if (nyKrasch) {
      gpuOrsak = 'Grafikkortet fick appen att stänga förra gången (vid: ${Prefs.gpuKrasch}). Lennart körs nu på processorn; '
          'du kan prova igen under Inställningar.';
    }
  }

  /// Strömmar svaret på samtalet. Avbryt med [stop].
  Stream<GenEvent> generate(List<ChatTurn> turns, GenSettings s) async* {
    await _ensure();
    _stop.value = 0;
    final out = StreamController<GenEvent>();
    late StreamSubscription sub;
    sub = _events.stream.listen((m) {
      switch (m['type']) {
        case 'token':
          out.add(GenToken(m['text'] as String));
        case 'draft':
          out.add(GenDraft(m['i'] as int, m['n'] as int, m['text'] as String, segment: (m['seg'] as int?) ?? -1));
        case 'segment':
          out.add(GenSegment(m['seg'] as int, m['i'] as int, m['text'] as String));
        case 'draftEnd':
          out.add(GenDraftEnd(m['i'] as int, (m['score'] as num).toDouble(), m['pruned'] as bool));
        case 'chosen':
          out.add(GenChosen(m['i'] as int, m['text'] as String));
        case 'tanke':
          out.add(GenTanke(m['text'] as String));
        case 'tankeKlar':
          out.add(GenTankeKlar((m['seconds'] as num).toDouble(), m['tokens'] as int));
        case 'done':
          out.add(
            GenDone(
              m['tokens'] as int,
              (m['seconds'] as num).toDouble(),
              m['prompt'] as int,
              m['drafts'] as int,
              passes: (m['passes'] as int?) ?? 0,
              score: (m['score'] as num?)?.toDouble(),
            ),
          );
          sub.cancel();
          out.close();
        case 'genError':
          out.add(GenError(m['message'] as String));
          sub.cancel();
          out.close();
      }
    });
    _cmd!.send({
      'cmd': 'generate',
      'turns': [
        for (final t in turns) [t.fromUser, t.text],
      ],
      'temperature': s.temperature,
      'maxTokens': s.maxTokens,
      'topK': s.topK,
      'drafts': s.effort.drafts,
      'plus': s.effort.sentenceWise,
      // Resonerande modeller: Snabb svarar direkt, övriga nivåer resonerar först (längre på Djup och Djup+).
      'tanka': s.effort != Effort.snabb,
      'tankeBudget': switch (s.effort) {
        Effort.snabb => 0,
        Effort.medel => 256,
        Effort.djup => 512,
        Effort.djupPlus => 1024,
      },
      'stop': _stop.address,
    });
    yield* out.stream;
  }

  void stop() => _stop.value = 1;

  /// Rå generering för samhällssimuleringen: prompten byggs av delar ({'t': text}, {'s': 'bos'|'start'|'slut'}
  /// eller {'ids': [...]}) och modellen fortsätter tills den skriver <|im_end|> eller når [maxTokens].
  /// Det som redan finns i modellens cache och stämmer med början av prompten läses inte om.
  /// [minstText]: så många tokens måste vara vanliga ord (inga citattecken, klamrar eller verktygsanrop)
  /// innan modellen får sluta.
  /// [val]: svaret måste bli exakt en av de här texterna. Modellen väljer token för token bland de
  /// fortsättningar som fortfarande leder till något alternativ, efter sina egna sannolikheter.
  /// [straff] > 1 gör det mindre troligt att modellen upprepar tokens ur [straffText] eller sitt eget svar.
  Future<Map> raw(List<Map<String, Object?>> delar,
      {int maxTokens = 80, double temperature = 0.3, int topK = 40, int minstText = 0, double straff = 1, String? straffText,
      List<String> stopp = const [], List<String>? val, List<Map<String, Object?>>? neutral, String? skona, int? fro}) async {
    await _ensure();
    _stop.value = 0;
    final nr = ++_rawNr; // svar på ett avbrutet äldre anrop får inte tas för det här
    final reply = _events.stream.firstWhere((m) => (m['type'] == 'raw' || m['type'] == 'rawError') && m['nr'] == nr);
    _cmd!.send({'cmd': 'raw', 'nr': nr, 'delar': delar, 'maxTokens': maxTokens, 'temperature': temperature, 'topK': topK, 'minstText': minstText, 'straff': straff, 'straffText': straffText, 'stopp': stopp, 'val': val, 'neutral': neutral, 'skona': skona, 'fro': fro, 'stop': _stop.address});
    final m = await reply;
    if (m['type'] == 'rawError') throw StateError(m['message'] as String);
    return m;
  }
}

var _slump = math.Random();

/// Styrd generering: väljer token för token bland fortsättningarna som leder till något av [val].
/// Med [neutral] (logits från en neutral prompt) väljs det första steget efter skillnaden mot dem, så att
/// modellens allmänna förkärlek för ett visst alternativ inte avgör.
void valjBland(Motor model, BpeTokenizer tok, List<String> val, double temperatur, List<int> out, List<int> cache,
    {Float32List? neutral}) {
  final seq = [for (final v in val) tok.encode(v)];
  var kvar = [for (var i = 0; i < seq.length; i++) if (seq[i].isNotEmpty) i];
  for (var steg = 0; kvar.isNotEmpty; steg++) {
    final barn = <int, List<int>>{};
    for (final i in kvar) {
      if (seq[i].length > steg) barn.putIfAbsent(seq[i][steg], () => []).add(i);
    }
    if (barn.isEmpty) break;
    final int t;
    if (barn.length == 1) {
      t = barn.keys.first;
    } else {
      final l = model.logits;
      final ids = barn.keys.toList();
      final temp = temperatur <= 0.05 ? 0.05 : temperatur;
      double poang(int id) => steg == 0 && neutral != null ? l[id] - neutral[id] : l[id];
      var hogst = double.negativeInfinity;
      for (final id in ids) {
        if (poang(id) > hogst) hogst = poang(id);
      }
      final w = [for (final id in ids) math.exp((poang(id) - hogst) / temp)];
      var r = _slump.nextDouble() * w.fold(0.0, (a, b) => a + b);
      var k = 0;
      while (k < ids.length - 1 && (r -= w[k]) > 0) {
        k++;
      }
      t = ids[k];
    }
    out.add(t);
    model.eval([t]);
    cache.add(t);
    kvar = barn[t]!;
    if (kvar.length == 1 && seq[kvar.first].length == steg + 1) break;
  }
}

/// Gör om promptdelar till token-id:n (används av [LennartEngine.raw]).
List<int> delarTillIds(BpeTokenizer tok, List delar) {
  final ids = <int>[];
  for (final d in delar) {
    final m = d as Map;
    if (m['t'] != null) {
      ids.addAll(tok.encode(m['t'] as String));
    } else if (m['ids'] != null) {
      ids.addAll((m['ids'] as List).cast<int>());
    } else if (m['s'] == 'tomtanke') {
      // Resonerande modell utan resonemang: <think></think>. Andra modeller: ingenting.
      final t = tok.tanke;
      if (t != null) ids.addAll([t.$1, t.$2]);
    } else {
      final id = switch (m['s']) {
        'bos' => tok.bosId,
        'start' => tok.userId,
        'slut' => tok.endId,
        _ => throw ArgumentError('okänt specialtecken ${m['s']}'),
      };
      if (id >= 0) ids.add(id);
    }
  }
  return ids;
}

/// Kör en rå generering och återanvänder cachen ([cache] är de token som modellen redan har läst).
Map<String, Object?> koraRa(Motor model, BpeTokenizer tok, Map m, List<int> cache, bool Function() stoppad, int Function(double, int, List<int>) sample,
    {void Function(int)? seedFn}) {
  final sw = Stopwatch()..start();
  final fro = m['fro'] as int?;
  if (fro != null) {
    seedFn?.call(fro);
    _slump = math.Random(fro);
  }
  final ids = delarTillIds(tok, m['delar'] as List);
  final maxTokens = m['maxTokens'] as int;
  if (ids.isEmpty) throw ArgumentError('tom prompt');
  if (ids.length + maxTokens > model.context) {
    throw StateError('Prompten (${ids.length} tokens) får inte plats i modellens kontext (${model.context}).');
  }
  var lasta = 0;
  // Läser in [ids] och återanvänder det som redan finns i cachen.
  void lasIn(List<int> ids) {
    var lcp = 0;
    final n = cache.length < ids.length ? cache.length : ids.length;
    while (lcp < n && cache[lcp] == ids[lcp]) {
      lcp++;
    }
    if (lcp == ids.length) lcp--; // minst en token måste läsas för att få nya logits
    if (lcp < model.pos) {
      model.rewind(lcp);
    } else if (lcp > model.pos) {
      lcp = model.pos; // cachen och modellen är osynkade; läs om från modellens position
    }
    if (lcp == 0) model.reset();
    final rest = ids.sublist(lcp);
    cache
      ..clear()
      ..addAll(ids.sublist(0, lcp));
    model.eval(rest);
    cache.addAll(rest);
    lasta += rest.length;
  }

  // Kalibrering: modellens grundpreferens mellan alternativen mäts med en neutral prompt och dras av.
  Float32List? neutral;
  if (m['neutral'] != null && m['val'] != null) {
    lasIn(delarTillIds(tok, m['neutral'] as List));
    neutral = Float32List.fromList(model.logits);
  }
  lasIn(ids);
  final banned = tok.banned.toList();
  final minstText = (m['minstText'] as int?) ?? 0;
  final anrop = minstText > 0 ? tok.idAv('<|tool_call_start|>') : null;
  // Under de första tokens: inget slut, inget verktygsanrop, inga citattecken eller klamrar – bara ord.
  final forstText = minstText > 0 ? [...banned, ?anrop, tok.endId, ...tok.idsMed('"“”[')] : banned;
  final straff = (m['straff'] as num?)?.toDouble() ?? 1;
  final straffText = m['straffText'] as String?;
  final stopp = ((m['stopp'] as List?) ?? const []).cast<String>();
  // Bara innehållsord straffas – att straffa mellanslag och skiljetecken ger hopskrivna ord, och att
  // straffa namn ([skona]) ger förvrängda namn.
  final skona = <int>{
    for (final ord in ((m['skona'] as String?) ?? '').split(' '))
      if (ord.isNotEmpty) ...[...tok.encode(ord), ...tok.encode(' $ord')],
  };
  bool straffbar(int id) => !skona.contains(id) && tok.decode([id]).trim().length >= 3;
  final straffIds = <int>{
    if (straff > 1 && straffText != null)
      for (final id in tok.encode(straffText))
        if (straffbar(id)) id,
  };
  final out = <int>[];
  final val = (m['val'] as List?)?.cast<String>();
  if (val != null && val.isNotEmpty) {
    valjBland(model, tok, val, (m['temperature'] as num).toDouble(), out, cache, neutral: neutral);
  }
  for (var i = 0; i < (val == null ? maxTokens : 0) && !stoppad(); i++) {
    if (model.pos >= model.context) break;
    if (straff > 1) {
      final l = model.logits;
      for (final id in {...straffIds, ...out.where(straffbar)}) {
        final x = l[id];
        l[id] = x > 0 ? x / straff : x * straff;
      }
    }
    final t = sample((m['temperature'] as num).toDouble(), m['topK'] as int, i < minstText ? forstText : banned);
    if (t == tok.endId) break;
    out.add(t);
    model.eval([t]);
    cache.add(t);
    if (stopp.isNotEmpty) {
      final bit = tok.decode(out.length > 4 ? out.sublist(out.length - 4) : out);
      if (stopp.any(bit.contains)) break;
    }
  }
  return {
    'type': 'raw',
    'text': tok.decode(out),
    'ids': out,
    'lasta': lasta,
    'nya': out.length,
    'sekunder': sw.elapsedMicroseconds / 1e6,
    'stoppad': stoppad(),
  };
}

// ───────────────────────────────────────────── i modellisolaten
void _main(SendPort toUi) {
  final rp = ReceivePort();
  toUi.send(rp.sendPort);
  NativeModel? model;
  BpeTokenizer? tok;
  final cache = <int>[]; // det som modellen har läst (bara för rå generering)
  rp.listen((msg) {
    final m = msg as Map;
    if (m['cmd'] != 'raw') cache.clear();
    if (m['cmd'] == 'load') {
      try {
        model?.dispose();
        model = null;
        tok = BpeTokenizer.fromJson(File(m['tok'] as String).readAsStringSync());
        model = NativeModel.load(m['model'] as String, m['threads'] as int);
        String? gpu, orsak;
        if (m['gpu'] == true) {
          // Skyddsnätet: filen skrivs innan och tas bort efter. Kraschar en drivrutin finns den kvar.
          final loggVag = m['gpuLogg'] as String?;
          if (loggVag != null) {
            File(loggVag).writeAsStringSync('provar grafikkortet\n', flush: true);
            NativeModel.gpuLogg(loggVag);
          }
          final (ok, text) = model!.startGpu();
          if (loggVag != null) {
            NativeModel.gpuLogg('');
            try {
              File(loggVag).deleteSync();
            } catch (_) {}
          }
          if (ok) {
            gpu = text;
          } else {
            orsak = text;
          }
        }
        toUi.send({'type': 'loaded', 'context': model!.info.context, 'gpu': gpu, 'orsak': orsak});
      } catch (e) {
        toUi.send({'type': 'loadError', 'message': '$e'});
      }
    } else if (m['cmd'] == 'generate') {
      try {
        final stop = Pointer<Int32>.fromAddress(m['stop'] as int);
        if (model == null || tok == null) {
          toUi.send({'type': 'genError', 'message': 'Ingen modell är inläst. Välj en modell som fungerar, eller uppdatera appen om modellen är nyare än den.'});
          return;
        }
        generera(model!, tok!, m, toUi.send, () => stop.value != 0);
      } catch (e) {
        toUi.send({'type': 'genError', 'message': '$e'});
      }
    } else if (m['cmd'] == 'raw') {
      try {
        final stop = Pointer<Int32>.fromAddress(m['stop'] as int);
        if (model == null || tok == null) throw StateError('Ingen modell är inläst.');
        final mod = model!;
        toUi.send({...koraRa(mod, tok!, m, cache, () => stop.value != 0, mod.sample, seedFn: mod.seed), 'nr': m['nr']});
      } catch (e) {
        cache.clear();
        toUi.send({'type': 'rawError', 'nr': m['nr'], 'message': '$e'.replaceFirst('Bad state: ', '')});
      }
    }
  });
}
