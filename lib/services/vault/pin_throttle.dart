/// How long to wait after [failsInARow] wrong vault PINs: nothing for the
/// first four, then 30 seconds, doubling with each further wrong PIN, up
/// to an hour. Wrong PINs never wipe anything.
Duration pinWait(int failsInARow) {
  if (failsInARow < 5) return Duration.zero;
  const cap = Duration(hours: 1);
  final doublings = failsInARow - 5;
  // * 30 s × 2^7 is already past the hour.
  if (doublings >= 7) return cap;
  final wait = Duration(seconds: 30 << doublings);
  return wait > cap ? cap : wait;
}
