/// Consecutive-good-frame gate in front of the shutter.
///
/// A single bad frame disables capture immediately (safety first); re-arming
/// needs [required] consecutive acceptable frames, which suppresses the noise of
/// a single measurement without feeling laggy at 5 FPS.
class CaptureStreak {
  CaptureStreak({this.required = 3}) : assert(required >= 1);

  final int required;

  int _good = 0;

  int get goodFrames => _good;

  bool get isArmed => _good >= required;

  void record({required bool acceptable}) {
    _good = acceptable ? _good + 1 : 0;
  }

  void reset() => _good = 0;
}
