import 'package:flutter_test/flutter_test.dart';
import 'package:playlist_offline/provenance.dart';
import 'package:playlist_offline/services.dart';

TrackProvenance evidence(
  String? url, {
  bool? allowed = true,
  bool conflict = false,
}) => TrackProvenance(
  provider: 'Jamendo',
  id: '1848357',
  title: 'mañana será tarde',
  creator: 'fankel',
  seconds: 272,
  source: 'https://www.jamendo.com/track/1848357',
  audio: 'https://prod-1.storage.jamendo.com/download/track/1848357/mp32/',
  retrievedAt: DateTime.utc(2026),
  licenseUrl: url,
  downloadAllowed: allowed,
  conflicting: conflict,
);

void main() {
  test('evaluates each recognized Creative Commons family', () {
    for (final (code, expected) in [
      ('by', Permission.attribution),
      ('by-sa', Permission.attribution),
      ('by-nd', Permission.attribution),
      ('by-nc', Permission.restricted),
      ('by-nc-sa', Permission.restricted),
      ('by-nc-nd', Permission.restricted),
    ]) {
      expect(
        evidence('https://creativecommons.org/licenses/$code/4.0/').offline,
        expected,
      );
    }
    expect(
      evidence('https://creativecommons.org/publicdomain/zero/1.0/').offline,
      Permission.allowed,
    );
    expect(
      evidence('https://creativecommons.org/publicdomain/mark/1.0/').offline,
      Permission.unknown,
    );
  });

  test(
    'withholds downloads for conflicts, missing evidence and provider denial',
    () {
      const url = 'http://creativecommons.org/licenses/by-nc-nd/3.0/';
      expect(evidence(null).canDownload, isFalse);
      expect(
        evidence('https://creativecommons.org/licenses/by/9.9/').canDownload,
        isFalse,
      );
      expect(
        evidence('https://creativecommons.org.example/licenses/by/4.0/')
            .canDownload,
        isFalse,
      );
      expect(
        evidence(url, conflict: true).evidence,
        LicenseEvidence.conflicting,
      );
      expect(evidence(url, conflict: true).canDownload, isFalse);
      expect(evidence(url, allowed: false).offline, Permission.denied);
    },
  );

  test('preserves provider-reported attribution on round trip', () {
    final original = evidence(
      'http://creativecommons.org/licenses/by-nc-nd/3.0/',
    );
    final copy = TrackProvenance.fromJson(original.toJson());
    expect(copy.toJson(), original.toJson());
    expect(copy.evidence, LicenseEvidence.providerReported);
    expect(copy.attribution, contains('fankel'));
    expect(copy.restrictions, contains('Do not share adaptations'));
  });

  test('reads old track records and skips malformed neighbors', () {
    const track = Track('old-id', 'Title', 'Artist', 123, '');
    expect(readLibraryTracks([{}, track.toJson()]).single.id, 'old-id');
  });
}
