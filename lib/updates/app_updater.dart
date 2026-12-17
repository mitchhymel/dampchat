import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../desktop/app_quit.dart';
import 'linux_desktop_entry.dart';

/// One downloadable file of a release.
@immutable
class ReleaseAsset {
  final String name;

  /// Public download link (works when the repo is public).
  final Uri url;

  /// API link; with a token it also works on a private repo.
  final Uri? apiUrl;
  final int? size;

  /// Hex SHA-256, as GitHub reports it (`digest`).
  final String? sha256;

  const ReleaseAsset({
    required this.name,
    required this.url,
    this.apiUrl,
    this.size,
    this.sha256,
  });

  static ReleaseAsset? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final url = json['browser_download_url'] as String?;
    if (url == null) return null;
    final apiUrl = json['url'] as String?;
    final digest = json['digest'] as String?;
    return ReleaseAsset(
      name: json['name'] as String? ?? '',
      url: Uri.parse(url),
      apiUrl: apiUrl == null ? null : Uri.parse(apiUrl),
      size: json['size'] as int?,
      sha256: digest != null && digest.startsWith('sha256:')
          ? digest.substring(7).toLowerCase()
          : null,
    );
  }
}

/// A newer dampchat release, from GitHub Releases.
@immutable
class AppRelease {
  /// Marketing version, like `1.2.3`.
  final String version;

  /// CI build number (minutes since 2026-01-01). Releases are compared by
  /// this, since it always goes up.
  final int build;

  /// The release's page on GitHub.
  final Uri pageUrl;

  /// The Windows installer (`*-windows-x64-setup.exe`), if any.
  final ReleaseAsset? windowsSetup;

  /// The Linux AppImage (`*-linux-x64.AppImage`), if any.
  final ReleaseAsset? linuxAppImage;

  const AppRelease({
    required this.version,
    required this.build,
    required this.pageUrl,
    this.windowsSetup,
    this.linuxAppImage,
  });

  String get label => '$version (build $build)';
}

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  installing,
  failed,
}

/// Checks GitHub Releases for a newer Windows or Linux build and installs it.
///
/// Release tags look like `v1.2.3-build.456789`. The newest release whose
/// build number beats this app's is offered. Installing downloads the
/// platform's file and checks its SHA-256, then:
///
/// - Windows: runs `*-windows-x64-setup.exe` with `/VERYSILENT` and closes
///   the window; the installer replaces the files and starts the app again
///   (see windows/installer/dampchat.iss).
/// - Linux: swaps the running `*.AppImage` file for the new one (a rename
///   in the same folder; the running copy keeps its already-open file),
///   closes the window, and a small shell waits for this process to exit
///   before starting the new file.
///
/// Only an installed copy (Windows: `unins000.exe` beside it; Linux: run
/// from an AppImage) installs updates itself; a zip, tar.gz or local build
/// can still check and open the release page.
class AppUpdater extends ChangeNotifier {
  AppUpdater._();

  static final instance = AppUpdater._();

  /// owner/repo whose releases are checked (CI passes its own repo).
  static const repo = String.fromEnvironment(
    'UPDATE_REPO',
    defaultValue: 'mitchhymel/dampchat',
  );

  /// GitHub API base. Only changed to test updates against a local server.
  static const _apiBase = String.fromEnvironment(
    'UPDATE_API',
    defaultValue: 'https://api.github.com',
  );

  /// Read-only GitHub token (CI secret `UPDATE_TOKEN`), only needed while
  /// the repo was private. Empty: releases are read anonymously.
  static const _token = String.fromEnvironment('UPDATE_TOKEN');

  /// Set once GitHub rejects [_token] (revoked or expired). From then on
  /// releases are read anonymously, which works now that the repo is public.
  static bool _tokenRejected = false;

  static bool get _useToken => _token.isNotEmpty && !_tokenRejected;

  static Map<String, String> get _apiHeaders => {
    'X-GitHub-Api-Version': '2022-11-28',
    if (_useToken) 'Authorization': 'Bearer $_token',
  };

  static const _autoCheckKey = 'updates.auto_check';
  static const _skippedKey = 'updates.skipped_build';
  static const _appChannel = MethodChannel('dampchat/app');
  static const _firstCheckDelay = Duration(seconds: 20);
  static const _checkEvery = Duration(hours: 6);

  UpdateStatus status = UpdateStatus.idle;
  AppRelease? latest;
  String? error;
  DateTime? lastChecked;

  /// 0..1 while downloading, null when the size isn't known.
  double? progress;

  bool autoCheck = true;
  Timer? _timer;
  int? _announced;

  /// Fires when an automatic check finds a release the user hasn't
  /// skipped, so the app can tell them.
  final _found = StreamController<AppRelease>.broadcast();
  Stream<AppRelease> get onUpdateFound => _found.stream;

  /// Updates are offered on Windows and Linux.
  bool get supported => !kIsWeb && (Platform.isWindows || Platform.isLinux);

  static bool get _isLinux => !kIsWeb && Platform.isLinux;

  /// Whether this copy can update in place: on Windows it came from the
  /// installer, on Linux it runs from an AppImage.
  bool get canInstall {
    if (!supported) return false;
    if (_isLinux) return LinuxDesktopEntry.appImagePath != null;
    return File(p.join(p.dirname(Platform.resolvedExecutable), 'unins000.exe'))
        .existsSync();
  }

  /// This platform's installable file in [release].
  static ReleaseAsset? assetFor(AppRelease release) =>
      _isLinux ? release.linuxAppImage : release.windowsSetup;

  bool get busy =>
      status == UpdateStatus.checking ||
      status == UpdateStatus.downloading ||
      status == UpdateStatus.installing;

  /// Loads the setting and, for installed copies, checks shortly after
  /// start and then every few hours.
  Future<void> start() async {
    if (!supported) return;
    if (_isLinux) unawaited(LinuxDesktopEntry.sync());
    final prefs = await SharedPreferences.getInstance();
    autoCheck = prefs.getBool(_autoCheckKey) ?? true;
    notifyListeners();
    _schedule(_firstCheckDelay);
  }

  Future<void> setAutoCheck(bool value) async {
    autoCheck = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoCheckKey, value);
    _schedule(_firstCheckDelay);
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = null;
    if (!autoCheck || !canInstall) return;
    _timer = Timer(delay, () async {
      final release = await check();
      if (release != null) {
        final prefs = await SharedPreferences.getInstance();
        // Once per release per run ("Later" means until next start).
        if (prefs.getInt(_skippedKey) != release.build &&
            _announced != release.build) {
          _announced = release.build;
          _found.add(release);
        }
      }
      _schedule(_checkEvery);
    });
  }

  /// Don't announce this release again (a newer one still is).
  Future<void> skip(AppRelease release) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_skippedKey, release.build);
  }

  static int? _currentBuild;
  static Future<int> currentBuild() async {
    return _currentBuild ??=
        int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
  }

  /// Looks for a newer release. Returns it, or null when up to date or
  /// the check failed ([status] and [error] say which).
  Future<AppRelease?> check() async {
    if (!supported || busy) return null;
    status = UpdateStatus.checking;
    error = null;
    notifyListeners();
    try {
      final release = await _fetchLatest();
      final current = await currentBuild();
      lastChecked = DateTime.now();
      if (release != null && release.build > current) {
        latest = release;
        status = UpdateStatus.available;
      } else {
        latest = null;
        status = UpdateStatus.upToDate;
      }
    } catch (e) {
      error = '$e';
      status = UpdateStatus.failed;
    }
    notifyListeners();
    return status == UpdateStatus.available ? latest : null;
  }

  Future<AppRelease?> _fetchLatest() async {
    Future<http.Response> get() => http
        .get(
          Uri.parse('$_apiBase/repos/$repo/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json', ..._apiHeaders},
        )
        .timeout(const Duration(seconds: 30));
    var response = await get();
    if (response.statusCode == 401 && _useToken) {
      // A revoked or expired token gets 401 even on a public repo, where no
      // token is needed at all: drop it and ask again anonymously.
      _tokenRejected = true;
      response = await get();
    }
    if (response.statusCode == 401) {
      throw const UpdateException(
        "GitHub rejected this build's update token (expired or revoked). "
        'Install a newer version from GitHub by hand.',
      );
    }
    if (response.statusCode == 404) {
      throw UpdateException(
        !_useToken
            ? "Couldn't find releases for $repo (it has none yet, or "
                  "it's private and this build has no update token)."
            : "Couldn't find releases for $repo (none yet, or the update "
                  "token can't read it).",
      );
    }
    if (response.statusCode != 200) {
      throw UpdateException('GitHub answered ${response.statusCode}.');
    }
    return parseRelease(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// Reads a GitHub release JSON object. Null if its tag isn't ours.
  @visibleForTesting
  static AppRelease? parseRelease(Map<String, dynamic> json) {
    final tag = json['tag_name'] as String? ?? '';
    final match = RegExp(r'^v(\d+\.\d+\.\d+)-build\.(\d+)$').firstMatch(tag);
    if (match == null) return null;
    Map<String, dynamic>? setup;
    Map<String, dynamic>? appImage;
    for (final asset in (json['assets'] as List? ?? const [])) {
      final name = (asset as Map<String, dynamic>)['name'] as String? ?? '';
      if (name.endsWith('-windows-x64-setup.exe')) setup = asset;
      if (name.endsWith('-linux-x64.AppImage')) appImage = asset;
    }
    return AppRelease(
      version: match.group(1)!,
      build: int.parse(match.group(2)!),
      pageUrl: Uri.parse(json['html_url'] as String? ?? ''),
      windowsSetup: ReleaseAsset.fromJson(setup),
      linuxAppImage: ReleaseAsset.fromJson(appImage),
    );
  }

  /// Downloads [release]'s installer or AppImage, puts it in place and
  /// closes the app, which then starts again on the new version. Throws
  /// (and sets [status] to failed) if anything goes wrong first.
  Future<void> install(AppRelease release) async {
    if (!canInstall || busy) return;
    final asset = assetFor(release);
    if (asset == null) {
      _fail(
        _isLinux
            ? "This release doesn't have a Linux AppImage."
            : "This release doesn't have a Windows installer.",
      );
    }
    status = UpdateStatus.downloading;
    progress = 0;
    error = null;
    notifyListeners();
    final File file;
    try {
      file = await _download(asset, await _downloadTarget(asset));
    } on FileSystemException catch (e) {
      _fail(
        _isLinux
            ? "Couldn't write next to the AppImage "
                  '(${e.path ?? e.message}). Move it to a folder you own, '
                  'like ~/Applications, and try again.'
            : 'Download failed: $e',
      );
    } catch (e) {
      _fail('Download failed: $e');
    }

    status = UpdateStatus.installing;
    notifyListeners();
    try {
      if (_isLinux) {
        await _swapAppImage(file);
      } else {
        await Process.start(file.path, const [
          '/VERYSILENT',
          '/SUPPRESSMSGBOXES',
          '/NORESTART',
          '/SP-',
          '/CLOSEAPPLICATIONS',
        ], mode: ProcessStartMode.detached);
      }
    } catch (e) {
      if (file.existsSync()) file.deleteSync();
      _fail("Couldn't install the update: $e");
    }
    // Hang up first: Linux has no prepareToQuit from the window, and
    // exit(0) below skips it everywhere.
    await AppQuit.prepare();
    // Close the window normally (saves its placement); the installer (or,
    // on Linux, the relaunch script) waits for the app to exit, then
    // starts it again.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    try {
      await _appChannel.invokeMethod<void>('closeWindow');
    } on MissingPluginException {
      exit(0);
    }
  }

  /// Where the download goes. Linux: a hidden file beside the AppImage, so
  /// the swap is a rename within one file system (atomic, no copy).
  Future<File> _downloadTarget(ReleaseAsset asset) async {
    final appImage = LinuxDesktopEntry.appImagePath;
    if (_isLinux && appImage != null) {
      return File(
        p.join(p.dirname(appImage), '.${p.basename(appImage)}.update'),
      );
    }
    final dir = Directory(
      p.join((await getTemporaryDirectory()).path, 'dampchat-update'),
    );
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    return File(
      p.join(dir.path, asset.name.isEmpty ? 'setup.exe' : asset.name),
    );
  }

  /// Replaces the running AppImage with [update] and starts a detached shell
  /// that waits for this process to exit, then runs the new file.
  Future<void> _swapAppImage(File update) async {
    final appImage = LinuxDesktopEntry.appImagePath!;
    final chmod = await Process.run('chmod', ['755', update.path]);
    if (chmod.exitCode != 0) {
      throw UpdateException('chmod failed: ${chmod.stderr}'.trim());
    }
    // Rename over the old file. The running app keeps the old inode open
    // (its files are mounted from it), so this doesn't disturb it.
    await update.rename(appImage);
    // The AppImage runtime sets these for the running copy; the new one
    // sets its own.
    final env = Map.of(Platform.environment)
      ..remove('APPIMAGE')
      ..remove('APPDIR')
      ..remove('ARGV0')
      ..remove('OWD');
    await Process.start(
      '/bin/sh',
      [
        '-c',
        r'while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; exec "$2"',
        'dampchat-relaunch',
        '$pid',
        appImage,
      ],
      environment: env,
      includeParentEnvironment: false,
      mode: ProcessStartMode.detached,
    );
  }

  Future<File> _download(ReleaseAsset asset, File file) async {
    // Fails now, not after the download, if the folder isn't writable.
    file.writeAsBytesSync(const []);
    final client = http.Client();
    try {
      final response = await client.send(await _assetRequest(client, asset));
      if (response.statusCode != 200) {
        throw UpdateException('GitHub answered ${response.statusCode}.');
      }
      final total = response.contentLength ?? asset.size;
      final sink = file.openWrite();
      final digestSink = _DigestSink();
      final hasher = sha256.startChunkedConversion(digestSink);
      var received = 0;
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 60),
        )) {
          sink.add(chunk);
          hasher.add(chunk);
          received += chunk.length;
          progress = total == null || total == 0 ? null : received / total;
          notifyListeners();
        }
      } catch (_) {
        await sink.close();
        if (file.existsSync()) file.deleteSync();
        rethrow;
      }
      await sink.close();
      hasher.close();
      final expected = asset.sha256;
      if (expected != null && digestSink.value.toString() != expected) {
        file.deleteSync();
        throw const UpdateException("the file doesn't match its checksum.");
      }
      return file;
    } finally {
      client.close();
    }
  }

  /// The request that downloads the installer. With a token, asks the API
  /// for the asset; it redirects to a short-lived signed link, which is
  /// fetched without the token (the storage host rejects extra auth).
  Future<http.Request> _assetRequest(
    http.Client client,
    ReleaseAsset asset,
  ) async {
    final apiUrl = asset.apiUrl;
    if (!_useToken || apiUrl == null) {
      return http.Request('GET', asset.url);
    }
    final request = http.Request('GET', apiUrl)
      ..followRedirects = false
      ..headers.addAll({'Accept': 'application/octet-stream', ..._apiHeaders});
    final response = await client.send(request);
    await response.stream.drain<void>();
    if (response.statusCode == 401) {
      // Token revoked: the public download link works without one.
      _tokenRejected = true;
      return http.Request('GET', asset.url);
    }
    final location = response.headers['location'];
    if (response.isRedirect && location != null) {
      return http.Request('GET', apiUrl.resolve(location));
    }
    throw UpdateException('GitHub answered ${response.statusCode}.');
  }

  Never _fail(String message) {
    status = UpdateStatus.failed;
    error = message;
    progress = null;
    notifyListeners();
    throw UpdateException(message);
  }
}

class UpdateException implements Exception {
  final String message;
  const UpdateException(this.message);

  @override
  String toString() => message;
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
