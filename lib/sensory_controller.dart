/// Experimental signal detector, not a stress or emotion classifier.
enum SensoryState { calm, alert, overload }

class SensoryController {
  SensoryController({
    this.noiseThreshold = 72,
    this.movementThreshold = 6.5,
    this.activation = const Duration(seconds: 2),
    this.recovery = const Duration(seconds: 8),
    this.freshness = const Duration(seconds: 1),
  });

  final double noiseThreshold;
  final double movementThreshold;
  final Duration activation, recovery, freshness;

  SensoryState state = SensoryState.calm;
  Duration? _noiseSince, _moveSince, _quietSince;
  Duration? _noiseAt, _moveAt;
  double? noise, movement;

  void updateNoise(double value, Duration now) {
    if (!value.isFinite) {
      clearNoise();
      return;
    }
    final fresh = _noiseAt != null && now - _noiseAt! <= freshness;
    noise = value;
    _noiseAt = now;
    if (value >= noiseThreshold) {
      if (!fresh) _noiseSince = null;
      _noiseSince ??= now;
    } else {
      _noiseSince = null;
    }
  }

  void updateMovement(double value, Duration now) {
    if (!value.isFinite) {
      clearMovement();
      return;
    }
    final fresh = _moveAt != null && now - _moveAt! <= freshness;
    movement = value;
    _moveAt = now;
    if (value >= movementThreshold) {
      if (!fresh) _moveSince = null;
      _moveSince ??= now;
    } else {
      _moveSince = null;
    }
  }

  void clearNoise() {
    noise = null;
    _noiseAt = null;
    _noiseSince = null;
  }

  void clearMovement() {
    movement = null;
    _moveAt = null;
    _moveSince = null;
  }

  bool _sustained(Duration? since, Duration now) =>
      since != null && now - since >= activation;

  void tick(Duration now) {
    if (_noiseAt != null && now - _noiseAt! > freshness) clearNoise();
    if (_moveAt != null && now - _moveAt! > freshness) clearMovement();
    if (state == SensoryState.overload) return;
    final high = _noiseSince != null || _moveSince != null;
    if (high) {
      _quietSince = null;
      if (_sustained(_noiseSince, now) || _sustained(_moveSince, now)) {
        state = SensoryState.alert;
      }
    } else {
      _quietSince ??= now;
      if (state == SensoryState.alert && now - _quietSince! >= recovery) {
        state = SensoryState.calm;
      }
    }
  }

  void showHelp() => state = SensoryState.overload;

  void reset() {
    state = SensoryState.calm;
    clearNoise();
    clearMovement();
    _quietSince = null;
  }
}
