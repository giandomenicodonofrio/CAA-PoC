import 'package:aac_adaptive_poc/sensory_controller.dart';
import 'package:flutter_test/flutter_test.dart';

Duration at(int ms) => Duration(milliseconds: ms);

void main() {
  test('single spike and missing samples do not trigger alert', () {
    final c = SensoryController();
    c.updateNoise(80, at(0));
    c.tick(at(0));
    c.tick(at(2500));
    expect(c.state, SensoryState.calm);
    expect(c.noise, isNull);
  });

  test('sustained noise triggers alert, then quiet recovers after 8s', () {
    final c = SensoryController();
    for (var t = 0; t <= 2000; t += 200) {
      c.updateNoise(80, at(t));
      c.tick(at(t));
    }
    expect(c.state, SensoryState.alert);
    c.updateNoise(40, at(2200));
    c.tick(at(2200));
    c.tick(at(10000));
    expect(c.state, SensoryState.alert);
    c.tick(at(10200));
    expect(c.state, SensoryState.calm);
  });

  test('motion alone triggers alert with continuously fresh samples', () {
    final c = SensoryController();
    for (var t = 0; t <= 2000; t += 100) {
      c.updateMovement(8, at(t));
      c.tick(at(t));
    }
    expect(c.state, SensoryState.alert);
  });

  test('alternating sources do not accumulate a false sustained signal', () {
    final c = SensoryController();
    for (var t = 0; t <= 4000; t += 200) {
      final noiseHigh = t % 400 == 0;
      c.updateNoise(noiseHigh ? 80 : 40, at(t));
      c.updateMovement(noiseHigh ? 0 : 8, at(t));
      c.tick(at(t));
    }
    expect(c.state, SensoryState.calm);
  });

  test('inactivity never asserts overload; manual help can reset', () {
    final c = SensoryController();
    for (var t = 0; t <= 15000; t += 200) {
      c.updateNoise(80, at(t));
      c.tick(at(t));
    }
    expect(c.state, SensoryState.alert);
    c.showHelp();
    c.tick(at(30000));
    expect(c.state, SensoryState.overload);
    c.reset();
    expect(c.state, SensoryState.calm);
  });
}
