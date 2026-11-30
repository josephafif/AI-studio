// Resonerande modeller (Lennart 5.0): <think> … </think> före svaret, och tokeniserare med hela ord (ignore_merges).
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lennart_app/core/generering.dart';
import 'package:lennart_app/core/tokenizer.dart';

const pad = 256, bos = 257, start = 258, slut = 259, think = 260, unthink = 261, he = 262, hello = 263;

String tokJson({bool helaOrd = true, bool tanke = true, bool historik = false}) => jsonEncode({
  'format': 'lennart-tok-1',
  'pattern': r'\S+|\s+',
  'byte_to_id': [for (var i = 0; i < 256; i++) i],
  'merges': [
    [104, 101, he], // h + e
  ],
  'tokens': [
    for (var i = 0; i < 256; i++) base64Encode([i]),
    for (var i = 256; i < 260; i++) '',
    base64Encode(utf8.encode('<think>')),
    base64Encode(utf8.encode('</think>')),
    base64Encode(utf8.encode('he')),
    base64Encode(utf8.encode('hello')),
  ],
  'chat': 'chatml',
  'hela_ord': helaOrd,
  'special': {'pad': pad, 'bos': bos, 'user': start, 'assistant': start, 'end': slut},
  'banned': [pad, bos, start],
  if (tanke) 'tanke': [think, unthink],
  if (historik) 'tom_tanke_i_historik': true,
});

/// Låtsasmotor: efter prompten "säger" den [manus] token för token och sedan slut.
class Manusmotor implements Motor {
  final List<int> manus;
  final List<int> hist = [];
  List<int>? forstaPrompt;
  int promptLangd = 0;
  @override
  int passes = 0;
  Manusmotor(this.manus);

  @override
  int get pos => hist.length;
  @override
  int get context => 512;
  @override
  void reset() => hist.clear();
  @override
  void rewind(int p) => hist.removeRange(p, hist.length);

  Float32List _rad() {
    final k = hist.length - promptLangd;
    final t = k >= 0 && k < manus.length ? manus[k] : slut;
    return Float32List(264)..[t] = 20;
  }

  Float32List _logits = Float32List(264);
  @override
  Float32List get logits => _logits;

  @override
  void eval(List<int> tokens) {
    if (forstaPrompt == null) {
      forstaPrompt = List.of(tokens);
      promptLangd = tokens.length;
    }
    hist.addAll(tokens);
    passes++;
    _logits = _rad();
  }

  @override
  List<Float32List> evalAll(List<int> tokens) {
    final rader = <Float32List>[];
    for (final t in tokens) {
      hist.add(t);
      rader.add(_rad());
    }
    passes++;
    _logits = rader.last;
    return rader;
  }
}

List<Map> kor(Manusmotor m, BpeTokenizer tok, {required bool tanka}) {
  final h = <Map>[];
  generera(m, tok, {
    'turns': [
      [true, 'hej'],
    ],
    'maxTokens': 20,
    'temperature': 0.0,
    'topK': 1,
    'drafts': 3,
    'tanka': tanka,
    'tankeBudget': 50,
  }, h.add, () => false);
  return h;
}

String text(List<Map> h, String typ) => h.where((e) => e['type'] == typ).map((e) => e['text']).join();

void main() {
  test('hela ord: ett ord som finns i vokabulären blir en token', () {
    final med = BpeTokenizer.fromJson(tokJson());
    final utan = BpeTokenizer.fromJson(tokJson(helaOrd: false));
    expect(med.encode('hello'), [hello]);
    expect(utan.encode('hello'), [he, 108, 108, 111]);
    expect(med.encode('help'), [he, 108, 112]); // finns inte som helt ord: vanliga sammanslagningar
    expect(med.decode(med.encode('hello help')), 'hello help');
  });

  test('resonemang först, sedan svaret', () {
    final tok = BpeTokenizer.fromJson(tokJson());
    final m = Manusmotor([...utf8.encode('tankar'), unthink, ...utf8.encode('svar')]);
    final h = kor(m, tok, tanka: true);
    expect(m.forstaPrompt!.last, think); // svaret inleds med <think>
    expect(text(h, 'tanke'), 'tankar');
    expect(h.where((e) => e['type'] == 'tankeKlar'), hasLength(1));
    expect(text(h, 'token'), 'svar');
    expect(h.any((e) => e['type'] == 'draft'), isFalse); // ett svar, inga utkast
    expect(h.last['type'], 'done');
  });

  test('ett resonemang som aldrig tar slut stängs vid budgeten', () {
    final tok = BpeTokenizer.fromJson(tokJson());
    final m2 = Manusmotor(List.filled(200, 97));
    final h2 = kor(m2, tok, tanka: true);
    expect(text(h2, 'tanke').length, 50);
    expect(m2.hist.contains(unthink), isTrue); // </think> lades till
  });

  test('Snabb: tomt <think></think> och svaret direkt', () {
    final tok = BpeTokenizer.fromJson(tokJson());
    final m = Manusmotor(utf8.encode('direkt'));
    final h = kor(m, tok, tanka: false);
    expect(m.forstaPrompt!.sublist(m.forstaPrompt!.length - 2), [think, unthink]);
    expect(text(h, 'tanke'), isEmpty);
    expect(text(h, 'token'), 'direkt');
  });

  test('LFM3: tidigare svar får <think></think> framför sig i historiken', () {
    final turer = [const ChatTurn(true, 'hej'), const ChatTurn(false, 'svar'), const ChatTurn(true, 'igen')];
    final med = BpeTokenizer.fromJson(tokJson(historik: true)).encodeChat(turer);
    final utan = BpeTokenizer.fromJson(tokJson()).encodeChat(turer);
    final i = med.indexOf(think);
    expect(i, greaterThan(0));
    expect(med[i + 1], unthink);
    expect(utan.contains(think), isFalse);
    expect(med.length, utan.length + 2);
  });

  test('modeller utan tänkande påverkas inte', () {
    final tok = BpeTokenizer.fromJson(tokJson(tanke: false));
    final m = Manusmotor(utf8.encode('svar'));
    final h = kor(m, tok, tanka: true);
    expect(m.forstaPrompt!.last, isNot(think));
    expect(text(h, 'tanke'), isEmpty);
  });
}
