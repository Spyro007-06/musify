/// What the API sends, read through getters. The JSON itself stays the value, so saving a song and reading it back
/// changes nothing. A field that is missing or of another kind is null: it must not take the whole screen with it.
typedef Json = Map<String, dynamic>;

String? _text(Object? value) => value is String ? value : null;
num? _number(Object? value) => value is num ? value : null;

List<Json> jsonList(Object? value) => value is List ? value.whereType<Json>().toList() : [];

extension type Track(Json json) {
  static List<Track> list(Object? value) => [
    for (final t in jsonList(value))
      if (t['id'] != null) Track(t),
  ];

  String get id => '${json['id']}';
  String get title => _text(json['title']) ?? '';
  String? get artwork => _text(json['artwork']);
  String? get audioUrl => _text(json['audioUrl']);
  String? get genre => _text(json['genre']);
  bool get isExplicit => json['isExplicit'] == true;
  bool get isLiked => json['isLiked'] == true;
  List<Artist> get artists => Artist.list(json['artists']);
  String get artistNames => artists.isEmpty ? 'Unknown Artist' : artists.map((a) => a.name).join(', ');
  Album? get album => json['album'] is Json ? Album(json['album'] as Json) : null;

  Duration get duration {
    final seconds = json['duration'] ?? json['durationSeconds'];
    if (seconds is num && seconds > 0) return Duration(milliseconds: (seconds * 1000).round());
    final ms = json['durationMs'];
    return Duration(milliseconds: ms is num ? ms.round() : 0);
  }
}

extension type Album(Json json) {
  static List<Album> list(Object? value) => [
    for (final a in jsonList(value))
      if (a['id'] != null) Album(a),
  ];

  String? get id => json['id']?.toString();
  String get title => _text(json['title']) ?? '';
  String? get artwork => _text(json['artwork']);
  int? get releaseYear => _number(json['releaseYear'])?.toInt();
  String? get type => _text(json['type']);
  String? get genre => _text(json['genre']);
  Artist? get artist => json['artist'] is Json ? Artist(json['artist'] as Json) : null;
  int? get tracksCount => _number(json['tracksCount'])?.toInt();
  List<Track> get tracks => Track.list(json['tracks']);
}

extension type Artist(Json json) {
  static List<Artist> list(Object? value) => [
    for (final a in jsonList(value))
      if (a['name'] != null) Artist(a),
  ];

  String? get id => json['id']?.toString();
  String get name => _text(json['name']) ?? '';
  String? get bio => _text(json['bio']);
  String? get image => _text(json['image']);
  bool get isVerified => json['isVerified'] == true;
  bool get isFollowing => json['isFollowing'] == true;
  num get followers => _number(json['followers']) ?? 0;
  List<String> get genres => json['genres'] is List ? (json['genres'] as List).whereType<String>().toList() : [];
}

extension type Playlist(Json json) {
  static List<Playlist> list(Object? value) => [
    for (final p in jsonList(value))
      if (p['id'] != null) Playlist(p),
  ];

  String get id => '${json['id']}';
  String get title => _text(json['title']) ?? '';
  String? get description => _text(json['description']);
  String? get cover => _text(json['cover']);
  String? get owner => _text(json['owner']);
  String? get ownerId => _text(json['ownerId']);
  bool get isPublic => json['isPublic'] == true;
  int? get tracksCount => _number(json['tracksCount'])?.toInt();
  List<Track> get tracks => Track.list(json['tracks']);

  /// A film's soundtrack from your listening. The library lists these under Albums.
  bool get isSoundtrack => id.startsWith('movie-') || owner == 'Movie Soundtrack';
}

/// Where a playlist is, in the app and on the backend.
String playlistPath(String id) => '/playlists/${Uri.encodeComponent(id)}';

extension type User(Json json) {
  String get id => '${json['id']}';
  String? get email => _text(json['email']);
  String? get username => _text(json['username']);
  String? get displayName => _text(json['displayName']);
  String? get avatar => _text(json['avatarUrl']);
}

/// 3:07
String formatDuration(Duration d) =>
    d.isNegative ? '0:00' : '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// How long a list takes: 1 hr 12 min. Short ones can be told to the second.
String formatTotal(List<Track> tracks, {bool seconds = false}) {
  final all = tracks.fold(Duration.zero, (sum, t) => sum + t.duration);
  if (all.inHours > 0) return '${all.inHours} hr ${all.inMinutes % 60} min';
  return '${all.inMinutes} min${seconds ? ' ${all.inSeconds % 60} sec' : ''}';
}

/// 1.2M
String formatNumber(num n) {
  for (final (size, unit) in [(1e9, 'B'), (1e6, 'M'), (1e3, 'K')]) {
    if (n >= size) return '${(n / size).toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')}$unit';
  }
  return '$n';
}

/// 12,900
String withCommas(num n) => '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String capitalized(String word) => word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1)}';

const months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', //
  'December',
];

String pluralize(int count, String singular) => '${withCommas(count)} $singular${count == 1 ? '' : 's'}';

/// Where to load a picture from, in the size that fits. Null for what isn't one: JioSaavn sometimes sends an error page
/// as the address, and has a bright white stand-in for a missing photo.
Uri? coverAddress(String? url, int pixels) {
  if (url == null || url.contains(RegExp(r'jiosaavn\.com/_i/3\.0/[^/]*default'))) return null;
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !const ['http', 'https', 'file'].contains(uri.scheme)) return null;
  if (uri.isScheme('file')) return uri;
  final side = pixels <= 64
      ? 50
      : pixels <= 256
      ? 150
      : 500;
  return uri.replace(
    scheme: 'https',
    path: uri.host.endsWith('saavncdn.com')
        ? uri.path.replaceFirst(RegExp(r'\d+x\d+(?=\.\w+$)'), '${side}x$side')
        : uri.path,
  );
}
