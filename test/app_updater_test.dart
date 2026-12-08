import 'package:dampchat/updates/app_updater.dart';
import 'package:dampchat/updates/linux_desktop_entry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses a release with a Windows installer and Linux AppImage', () {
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
        {
          'name': 'dampchat-v1.2.3-build.456789-linux-x64.tar.gz',
          'browser_download_url': 'https://example.com/linux.tar.gz',
        },
        {
          'name': 'dampchat-v1.2.3-build.456789-linux-x64.AppImage',
          'browser_download_url': 'https://example.com/dampchat.AppImage',
          'url': 'https://api.github.com/repos/o/r/releases/assets/8',
          'size': 99,
          'digest': 'sha256:0123ff',
        },
      ],
    })!;
    expect(release.version, '1.2.3');
    expect(release.build, 456789);
    final setup = release.windowsSetup!;
    expect(setup.url, Uri.parse('https://example.com/setup.exe'));
    expect(
      setup.apiUrl,
      Uri.parse('https://api.github.com/repos/o/r/releases/assets/7'),
    );
    expect(setup.size, 1234);
    expect(setup.sha256, 'abcdef');
    final appImage = release.linuxAppImage!;
    expect(appImage.url, Uri.parse('https://example.com/dampchat.AppImage'));
    expect(appImage.name, 'dampchat-v1.2.3-build.456789-linux-x64.AppImage');
    expect(appImage.size, 99);
    expect(appImage.sha256, '0123ff');
  });

  test('ignores tags that are not dampchat builds', () {
    expect(AppUpdater.parseRelease({'tag_name': 'v1.2.3'}), isNull);
  });

  test('release without installers has no assets', () {
    final release = AppUpdater.parseRelease({'tag_name': 'v1.0.0-build.5'})!;
    expect(release.windowsSetup, isNull);
    expect(release.linuxAppImage, isNull);
  });

  test('desktop entry quotes the AppImage path', () {
    final entry = LinuxDesktopEntry.desktopEntry(
      r'/home/me/My Apps/damp$chat "100%".AppImage',
    );
    expect(
      entry,
      contains(r'Exec="/home/me/My Apps/damp\\$chat \\"100%%\\".AppImage" %U'),
    );
    expect(
      entry,
      contains(r'TryExec=/home/me/My Apps/damp$chat "100%".AppImage'),
    );
    expect(entry, contains('StartupWMClass=com.dampchat.dampchat'));
    expect(entry, contains('X-Dampchat-AppImage=true'));
  });
}
