/// Time since some fixed moment, never adjusted: not the wall clock, which the
/// system or the user may move at any time.
typedef MonotonicClock = Duration Function();

final Stopwatch _processClock = Stopwatch()..start();

/// `performance.now()` in a browser.
Duration systemMonotonicClock() => _processClock.elapsed;
