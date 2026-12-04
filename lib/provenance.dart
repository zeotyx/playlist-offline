enum LicenseEvidence { unknown, providerReported, conflicting, verified }

enum Permission { allowed, attribution, restricted, unknown, denied }

enum MusicLicense {
  cc0,
  publicDomainMark,
  by,
  bySa,
  byNd,
  byNc,
  byNcSa,
  byNcNd;

  static MusicLicense? parse(Object? value) {
    final uri = Uri.tryParse(value is String ? value : '');
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        !{
          'creativecommons.org',
          'www.creativecommons.org',
        }.contains(uri.host) ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    final path = uri.path.replaceFirst(RegExp(r'/$'), '');
    if (path == '/publicdomain/zero/1.0') return cc0;
    if (path == '/publicdomain/mark/1.0') return publicDomainMark;
    final match = RegExp(
      r'^/licenses/(by|by-sa|by-nd|by-nc|by-nc-sa|by-nc-nd)/(1\.0|2\.0|2\.5|3\.0|4\.0)$',
    ).firstMatch(path);
    return switch (match?.group(1)) {
      'by' => by,
      'by-sa' => bySa,
      'by-nd' => byNd,
      'by-nc' => byNc,
      'by-nc-sa' => byNcSa,
      'by-nc-nd' => byNcNd,
      _ => null,
    };
  }

  bool get nonCommercial => {byNc, byNcSa, byNcNd}.contains(this);
  bool get noSharedDerivatives => {byNd, byNcNd}.contains(this);
  bool get shareAlike => {bySa, byNcSa}.contains(this);
}

class TrackProvenance {
  const TrackProvenance({
    required this.provider,
    required this.id,
    required this.source,
    required this.title,
    required this.creator,
    required this.seconds,
    required this.retrievedAt,
    this.album,
    this.audio,
    this.licenseUrl,
    this.downloadAllowed,
    this.conflicting = false,
    this.metadataUrl,
    this.collections = const [],
    this.fileName,
  });

  final String provider, id, source, title, creator;
  final int seconds;
  final String? album, audio, licenseUrl, metadataUrl, fileName;
  final List<String> collections;
  final DateTime retrievedAt;
  final bool? downloadAllowed;
  final bool conflicting;

  MusicLicense? get license => MusicLicense.parse(licenseUrl);
  LicenseEvidence get evidence => conflicting
      ? LicenseEvidence.conflicting
      : license == null
      ? LicenseEvidence.unknown
      : LicenseEvidence.providerReported;
  Permission get offline {
    if (downloadAllowed == false) return Permission.denied;
    final kind = license;
    if (conflicting ||
        kind == null ||
        kind == MusicLicense.publicDomainMark ||
        (provider == 'Jamendo' && downloadAllowed != true))
      return Permission.unknown;
    if (kind == MusicLicense.cc0) return Permission.allowed;
    return kind.nonCommercial ? Permission.restricted : Permission.attribution;
  }

  bool get canDownload =>
      audio != null &&
      {
        Permission.allowed,
        Permission.attribution,
        Permission.restricted,
      }.contains(offline);

  String? get licenseName {
    final kind = license;
    if (kind == null) return null;
    if (kind == MusicLicense.cc0) return 'CC0 1.0';
    if (kind == MusicLicense.publicDomainMark) return 'Public Domain Mark 1.0';
    final path = Uri.parse(licenseUrl!).pathSegments
        .where((part) => part.isNotEmpty)
        .toList();
    return 'CC ${path[1].toUpperCase()} ${path[2]}';
  }

  Permission commercialUse({bool sharingAdaptation = false}) {
    if (conflicting ||
        license == null ||
        license == MusicLicense.publicDomainMark) {
      return Permission.unknown;
    }
    if (license!.nonCommercial) return Permission.denied;
    return redistribution(adapted: sharingAdaptation);
  }

  Permission redistribution({bool adapted = false}) {
    final kind = license;
    if (conflicting || kind == null || kind == MusicLicense.publicDomainMark)
      return Permission.unknown;
    if (adapted && kind.noSharedDerivatives) return Permission.denied;
    if (kind == MusicLicense.cc0) return Permission.allowed;
    return kind.nonCommercial || (adapted && kind.shareAlike)
        ? Permission.restricted
        : Permission.attribution;
  }

  String get attribution =>
      [title, creator, source, if (licenseUrl != null) licenseUrl].join(' · ');
  List<String> get restrictions => [
    if (license?.nonCommercial == true) 'Non-commercial use only',
    if (license?.noSharedDerivatives == true) 'Do not share adaptations',
    if (license?.shareAlike == true) 'Share adaptations under the same license',
  ];

  factory TrackProvenance.fromJson(Map json) => TrackProvenance(
    provider: json['provider'] as String,
    id: json['id'] as String,
    source: json['source'] as String,
    title: json['title'] as String,
    creator: json['creator'] as String,
    seconds: json['seconds'] as int,
    retrievedAt: DateTime.parse(json['retrievedAt'] as String),
    album: json['album'] as String?,
    audio: json['audio'] as String?,
    licenseUrl: json['licenseUrl'] as String?,
    metadataUrl: json['metadataUrl'] as String?,
    fileName: json['fileName'] as String?,
    downloadAllowed: json['downloadAllowed'] as bool?,
    conflicting: json['conflicting'] == true,
    collections: (json['collections'] as List? ?? [])
        .whereType<String>()
        .toList(),
  );

  Map<String, Object?> portableJson() => toJson()..remove('audio');

  static TrackProvenance? readPortable(Object? value) {
    if (value is! Map) return null;
    try {
      return TrackProvenance.fromJson(Map.of(value)..remove('audio'));
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Map<String, Object?> toJson() => {
    'provider': provider,
    'id': id,
    'source': source,
    'title': title,
    'creator': creator,
    'seconds': seconds,
    'retrievedAt': retrievedAt.toIso8601String(),
    'album': album,
    'audio': audio,
    'licenseUrl': licenseUrl,
    'metadataUrl': metadataUrl,
    'fileName': fileName,
    'downloadAllowed': downloadAllowed,
    'conflicting': conflicting,
    'collections': collections,
  };
}
