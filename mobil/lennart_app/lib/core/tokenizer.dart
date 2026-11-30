// Byte-nivå BPE-tokenizer, samma algoritm som i AI Control Center och Lennart 3-träningen.
// Läser <id>.tok.json från tools/exportera_mobil.py eller tools/exportera_lfm2.py.
//
// Två samtalsmallar: Lennarts egen (<|user|>…<|assistant|>…<|end|>) och ChatML för LFM2-modellerna
// (<|startoftext|><|im_start|>user\n…<|im_end|>\n<|im_start|>assistant\n).
//
// Nycklarna för sammanslagningar räknas med multiplikation, inte bitskift: i webbversionen (dart2js) är
// bitoperationer 32-bitars, och a << 20 skulle få par med stora token-id att krocka.
import 'dart:convert';
import 'dart:typed_data';

class ChatTurn {
  final bool fromUser;
  final String text;
  const ChatTurn(this.fromUser, this.text);
}

class BpeTokenizer {
  final RegExp _pattern;
  final List<int> _byteToId;
  final Map<int, int> _rank = {}; // a * 2^20 + b -> rang
  final List<int> _result = [];
  final List<Uint8List> _tokens;
  final bool _escape;
  final Map<String, List<int>> _cache = {};

  /// Ord som finns i vokabulären blir en token direkt (tokeniserare med ignore_merges, t.ex. LFM2.5-2.6B).
  bool _helaOrd = false;
  final Map<String, int> _ordId = {};
  late final int padId, userId, assistantId, endId;

  /// Samtalsmall: 'lennart' eller 'chatml'.
  String chat = 'lennart';

  /// Starttecken före samtalet (ChatML), annars -1.
  int bosId = -1;

  /// Resonerande modell: tecknen för <think> och </think>, annars null.
  (int, int)? tanke;

  /// Tidigare svar i samtalet skrivs som <think></think>svar (LFM3:s mall).
  bool tomTankeIHistorik = false;
  final Set<int> _bannedExtra = {};

  /// Tokens som aldrig får skrivas i ett svar.
  Set<int> get banned => {padId, userId, assistantId, if (bosId >= 0) bosId, ..._bannedExtra};

  BpeTokenizer._(this._pattern, this._byteToId, this._tokens, this._escape);

  factory BpeTokenizer.fromJson(String source) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    final tokens = [for (final t in j['tokens'] as List) base64Decode(t as String)];
    final tok = BpeTokenizer._(
      RegExp(j['pattern'] as String, unicode: true),
      (j['byte_to_id'] as List).cast<int>(),
      tokens,
      j['escape_specials'] == true,
    );
    final merges = j['merges'] as List;
    for (var i = 0; i < merges.length; i++) {
      final m = (merges[i] as List).cast<int>();
      tok._rank[m[0] * 1048576 + m[1]] = i;
      tok._result.add(m[2]);
    }
    final s = j['special'] as Map<String, dynamic>;
    tok.padId = s['pad'] as int;
    tok.userId = s['user'] as int;
    tok.assistantId = s['assistant'] as int;
    tok.endId = s['end'] as int;
    tok.bosId = (s['bos'] as int?) ?? -1;
    tok.chat = (j['chat'] as String?) ?? 'lennart';
    final t = j['tanke'] as List?;
    if (t != null && t.length == 2) tok.tanke = (t[0] as int, t[1] as int);
    tok.tomTankeIHistorik = j['tom_tanke_i_historik'] == true;
    tok._bannedExtra.addAll(((j['banned'] as List?) ?? const []).cast<int>());
    if (j['hela_ord'] == true) {
      tok._helaOrd = true;
      for (var i = 0; i < tokens.length; i++) {
        if (tokens[i].isNotEmpty) tok._ordId.putIfAbsent(String.fromCharCodes(tokens[i]), () => i);
      }
    }
    return tok;
  }

  List<int> _bpe(String word) {
    final bytes = utf8.encode(word);
    if (_helaOrd) {
      final hel = _ordId[String.fromCharCodes(bytes)];
      if (hel != null) return [hel];
    }
    var ids = [for (final b in bytes) _byteToId[b]];
    while (ids.length > 1) {
      var bestRank = -1, bestA = 0, bestB = 0;
      for (var i = 0; i < ids.length - 1; i++) {
        final r = _rank[ids[i] * 1048576 + ids[i + 1]];
        if (r != null && (bestRank < 0 || r < bestRank)) {
          bestRank = r;
          bestA = ids[i];
          bestB = ids[i + 1];
        }
      }
      if (bestRank < 0) break;
      final merged = _result[bestRank];
      final out = <int>[];
      var i = 0;
      while (i < ids.length) {
        if (i < ids.length - 1 && ids[i] == bestA && ids[i + 1] == bestB) {
          out.add(merged);
          i += 2;
        } else {
          out.add(ids[i]);
          i += 1;
        }
      }
      ids = out;
    }
    return ids;
  }

  List<int> encode(String text) {
    if (_escape) text = text.replaceAll('<|', '< |');
    final out = <int>[];
    for (final m in _pattern.allMatches(text)) {
      final word = m.group(0)!;
      final ids = _cache[word] ??= _bpe(word);
      out.addAll(ids);
    }
    return out;
  }

  /// <|user|>fråga<|assistant|>svar<|end|> … och till sist <|assistant|> för nästa svar.
  /// ChatML: <|startoftext|><|im_start|>user\nfråga<|im_end|>\n … <|im_start|>assistant\n
  List<int> encodeChat(List<ChatTurn> turns) {
    if (chat == 'chatml') {
      final out = <int>[if (bosId >= 0) bosId];
      final radbyte = encode('\n');
      final tt = tanke;
      for (final t in turns) {
        out
          ..add(userId) // <|im_start|>
          ..addAll(encode(t.fromUser ? 'user\n' : 'assistant\n'));
        if (!t.fromUser && tomTankeIHistorik && tt != null) out.addAll([tt.$1, tt.$2]);
        out
          ..addAll(encode(t.text.trim()))
          ..add(endId) // <|im_end|>
          ..addAll(radbyte);
      }
      return out
        ..add(assistantId)
        ..addAll(encode('assistant\n'));
    }
    final out = <int>[];
    for (final t in turns) {
      if (t.fromUser) {
        out
          ..add(userId)
          ..addAll(encode(t.text.trim()));
      } else {
        out
          ..add(assistantId)
          ..addAll(encode(t.text.trim()))
          ..add(endId);
      }
    }
    out.add(assistantId);
    return out;
  }

  final Map<String, int?> _idCache = {};

  /// Id:t för en token med exakt den här texten (t.ex. "<|tool_call_start|>"), eller null.
  int? idAv(String text) => _idCache.putIfAbsent(text, () {
    final b = utf8.encode(text);
    for (var i = 0; i < _tokens.length; i++) {
      final t = _tokens[i];
      if (t.length != b.length) continue;
      var lika = true;
      for (var k = 0; k < b.length && lika; k++) {
        lika = t[k] == b[k];
      }
      if (lika) return i;
    }
    return null;
  });

  final Map<String, List<int>> _medCache = {};

  /// Alla tokens som innehåller något av tecknen i [tecken] (t.ex. citattecken).
  List<int> idsMed(String tecken) => _medCache.putIfAbsent(tecken, () {
    final sok = [for (final r in tecken.runes) utf8.encode(String.fromCharCode(r))];
    final ut = <int>[];
    for (var i = 0; i < _tokens.length; i++) {
      final t = _tokens[i];
      for (final b in sok) {
        var hit = false;
        for (var k = 0; k + b.length <= t.length && !hit; k++) {
          var lika = true;
          for (var j = 0; j < b.length && lika; j++) {
            lika = t[k + j] == b[j];
          }
          hit = lika;
        }
        if (hit) {
          ut.add(i);
          break;
        }
      }
    }
    return ut;
  });

  Uint8List bytesOf(int id) => id >= 0 && id < _tokens.length ? _tokens[id] : Uint8List(0);

  String decode(List<int> ids) => utf8.decode([for (final i in ids) ...bytesOf(i)], allowMalformed: true);
}

/// Avkodar token för token och väntar när ett tecken är delat över flera tokens.
class StreamDecoder {
  final BpeTokenizer tok;
  final List<int> _pending = [];
  StreamDecoder(this.tok);

  String add(int id) {
    _pending.addAll(tok.bytesOf(id));
    var end = _pending.length;
    // Gå bakåt över en ofullständig UTF-8-sekvens i slutet.
    var i = _pending.length - 1, back = 0;
    while (i >= 0 && back < 4 && (_pending[i] & 0xC0) == 0x80) {
      i--;
      back++;
    }
    if (i >= 0) {
      final b = _pending[i];
      final need = b >= 0xF0
          ? 4
          : b >= 0xE0
          ? 3
          : b >= 0xC0
          ? 2
          : 1;
      if (need > 1 && _pending.length - i < need) end = i;
    }
    if (end == 0) return '';
    final text = utf8.decode(_pending.sublist(0, end), allowMalformed: true);
    _pending.removeRange(0, end);
    return text;
  }
}
