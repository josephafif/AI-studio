// Invånarnas hjärna: språkmodellen i appens egen motor (samma isolat som chatten).
import '../core/engine.dart';
import 'simulering.dart';

class MotorHjarna extends Hjarna {
  final LennartEngine motor;
  MotorHjarna(this.motor);

  @override
  Future<HjarnSvar> tank(List<Del> prompt, {required int maxTokens, required double temperatur}) async {
    final m = await motor.raw([for (final d in prompt) d.json], maxTokens: maxTokens, temperature: temperatur);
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
