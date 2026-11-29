// Invånarnas hjärna: språkmodellen i appens egen motor (samma isolat som chatten).
import '../core/engine.dart';
import 'simulering.dart';

class MotorHjarna extends Hjarna {
  final LennartEngine motor;
  MotorHjarna(this.motor);

  @override
  Future<HjarnSvar> tank(List<Del> prompt,
      {required int maxTokens,
      required double temperatur,
      int minstText = 0,
      String? upprepa,
      List<String> stopp = const [],
      List<String>? val,
      List<Del>? neutral,
      String? skona,
      int? fro}) async {
    final m = await motor.raw([for (final d in prompt) d.json],
        maxTokens: maxTokens,
        temperature: temperatur,
        minstText: minstText,
        straff: upprepa == null ? 1 : 1.3,
        straffText: upprepa,
        stopp: stopp,
        val: val,
        neutral: neutral == null ? null : [for (final d in neutral) d.json],
        skona: skona,
        fro: fro);
    return HjarnSvar(
      m['text'] as String,
      (m['ids'] as List).cast<int>(),
      lastaTokens: m['lasta'] as int,
      nyaTokens: m['nya'] as int,
      sekunder: (m['sekunder'] as num).toDouble(),
    );
  }

  @override
  void avbryt() => motor.stop();
}
