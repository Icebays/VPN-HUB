/// This app's version ("3.6.1"), given by the release build; empty in other
/// builds, which are never called old.
final appVersion = _tag.startsWith('v') ? _tag.substring(1) : _tag;
const _tag = String.fromEnvironment('APP_VERSION');

List<int>? _parse(String? v) {
  final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$').firstMatch(v?.trim() ?? '');
  return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m[i]!)];
}

/// Whether version [a] comes before [b]; false if either is not known.
bool olderThan(String? a, String? b) {
  final x = _parse(a), y = _parse(b);
  if (x == null || y == null) return false;
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i] < y[i];
  }
  return false;
}

/// What to tell someone on an old version of the app.
class AppUpdate {
  const AppUpdate({required this.current, required this.wanted, required this.tooOld, this.url, this.until, this.mayConnect = false, this.direct = false});

  final String current;

  /// The newest version, or with [tooOld] the oldest that may connect.
  final String wanted;

  /// The admin does not let this version connect.
  final bool tooOld;

  /// Where to get it, if the server said.
  final String? url;

  /// With [tooOld]: it may stay connected until then, to download.
  final DateTime? until;

  /// With [tooOld]: that half hour is still to be had (once a day).
  final bool mayConnect;

  /// The app downloads and installs it by itself, through the host.
  final bool direct;
}
