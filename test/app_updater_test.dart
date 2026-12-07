import 'package:dampchat/updates/app_updater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses a release with a Windows installer', () {
    final release = AppUpdater.parseRelease({
      'tag_name': 'v1.2.3-build.456789',
      'html_url': 'https://github.com/o/r/releases/tag/v1.2.3-build.456789',
      'assets': [
        {'name': 'dampchat-v1.2.3-build.456789-android.apk'},
        {
          'name': 'dampchat-v1.2.3-build.456789-windows-x64-setup.exe',
          'browser_download_url': 'https://example.com/setup.exe',
          'url': 'https://api.github.com/repos/o/r/releases/assets/7',
          'size': 1234,
          'digest': 'sha256:ABCDEF',
        },
      ],
    })!;
    expect(release.version, '1.2.3');
    expect(release.build, 456789);
    expect(release.setupUrl, Uri.parse('https://example.com/setup.exe'));
    expect(
      release.setupApiUrl,
      Uri.parse('https://api.github.com/repos/o/r/releases/assets/7'),
    );
    expect(release.setupSize, 1234);
    expect(release.setupSha256, 'abcdef');
  });

  test('ignores tags that are not dampchat builds', () {
    expect(AppUpdater.parseRelease({'tag_name': 'v1.2.3'}), isNull);
  });

  test('release without installer has no setup url', () {
    final release = AppUpdater.parseRelease({'tag_name': 'v1.0.0-build.5'})!;
    expect(release.setupUrl, isNull);
    expect(release.setupSha256, isNull);
  });
}
