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

  /// The Windows installer asset, if the release has one: its public
  /// download link, and its API link (works with a token on a private repo).
  final Uri? setupUrl;
  final Uri? setupApiUrl;
  final String? setupName;
  final int? setupSize;

  /// Hex SHA-256 of the installer, as GitHub reports it (`digest`).
  final String? setupSha256;

  const AppRelease({
    required this.version,
    required this.build,
    required this.pageUrl,
    this.setupUrl,
    this.setupApiUrl,
    this.setupName,
    this.setupSize,
    this.setupSha256,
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

/// Checks GitHub Releases for a newer Windows build and installs it.
///
/// Release tags look like `v1.2.3-build.456789`. The newest release whose
/// build number beats this app's is offered. Installing downloads its
/// `*-windows-x64-setup.exe`, checks its SHA-256, runs it with
/// `/VERYSILENT` and closes the window; the installer replaces the files
/// and starts the app again (see windows/installer/dampchat.iss).
///
/// Only an app that came from that installer (it has `unins000.exe` beside
/// it) installs updates itself; a portable zip or a local build can still
/// check and open the release page.
class AppUpdater extends ChangeNotifier {
  AppUpdater._();

  static final instance = AppUpdater._();

  /// owner/repo whose releases are checked (CI passes its own repo).
  static const repo = String.fromEnvironment(
    'UPDATE_REPO',
    defaultValue: 'mitchhymel/dampchat',
  );

  /// Read-only GitHub token (CI secret `UPDATE_TOKEN`), needed because the
  /// repo is private. Empty: releases are read anonymously.
  static const _token = String.fromEnvironment('UPDATE_TOKEN');

  static Map<String, String> get _apiHeaders => {
    'X-GitHub-Api-Version': '2022-11-28',
    if (_token.isNotEmpty) 'Authorization': 'Bearer $_token',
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

  /// Updates are offered on Windows only.
  bool get supported => !kIsWeb && Platform.isWindows;

  /// Whether this copy came from the installer, so it can update in place.
  bool get canInstall =>
      supported &&
      File(p.join(p.dirname(Platform.resolvedExecutable), 'unins000.exe'))
          .existsSync();

  bool get busy =>
      status == UpdateStatus.checking ||
      status == UpdateStatus.downloading ||
      status == UpdateStatus.installing;

  /// Loads the setting and, for installed copies, checks shortly after
  /// start and then every few hours.
  Future<void> start() async {
    if (!supported) return;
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
    final response = await http
        .get(
          Uri.https('api.github.com', '/repos/$repo/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json', ..._apiHeaders},
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw const UpdateException(
        "This build's update token was rejected (expired or revoked). "
        'Install a newer version from GitHub by hand.',
      );
    }
    if (response.statusCode == 404) {
      throw UpdateException(
        _token.isEmpty
            ? "Couldn't find releases for $repo (it's private and this "
                  "build has no update token, or it has no releases yet)."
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
    for (final asset in (json['assets'] as List? ?? const [])) {
      final name = (asset as Map<String, dynamic>)['name'] as String? ?? '';
      if (name.endsWith('-windows-x64-setup.exe')) setup = asset;
    }
    final digest = setup?['digest'] as String?;
    final url = setup?['browser_download_url'] as String?;
    final apiUrl = setup?['url'] as String?;
    return AppRelease(
      version: match.group(1)!,
      build: int.parse(match.group(2)!),
      pageUrl: Uri.parse(json['html_url'] as String? ?? ''),
      setupUrl: url == null ? null : Uri.parse(url),
      setupApiUrl: apiUrl == null ? null : Uri.parse(apiUrl),
      setupName: setup?['name'] as String?,
      setupSize: setup?['size'] as int?,
      setupSha256: digest != null && digest.startsWith('sha256:')
          ? digest.substring(7).toLowerCase()
          : null,
    );
  }

  /// Downloads [release]'s installer, runs it silently and closes the app.
  /// Throws (and sets [status] to failed) if anything goes wrong first.
  Future<void> install(AppRelease release) async {
    if (!canInstall || busy) return;
    final url = release.setupUrl;
    if (url == null) {
      _fail("This release doesn't have a Windows installer.");
    }
    status = UpdateStatus.downloading;
    progress = 0;
    error = null;
    notifyListeners();
    final File file;
    try {
      file = await _download(release);
    } catch (e) {
      _fail('Download failed: $e');
    }

    status = UpdateStatus.installing;
    notifyListeners();
    try {
      await Process.start(file.path, const [
        '/VERYSILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
        '/SP-',
        '/CLOSEAPPLICATIONS',
      ], mode: ProcessStartMode.detached);
    } catch (e) {
      _fail("Couldn't start the installer: $e");
    }
    // Close the window normally (saves its placement); the installer
    // waits for the app to exit, then reopens it.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    try {
      await _appChannel.invokeMethod<void>('closeWindow');
    } on MissingPluginException {
      exit(0);
    }
  }

  Future<File> _download(AppRelease release) async {
    final dir = Directory(
      p.join((await getTemporaryDirectory()).path, 'dampchat-update'),
    );
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final file = File(p.join(dir.path, release.setupName ?? 'setup.exe'));

    final client = http.Client();
    try {
      final response = await client.send(await _assetRequest(client, release));
      if (response.statusCode != 200) {
        throw UpdateException('GitHub answered ${response.statusCode}.');
      }
      final total = response.contentLength ?? release.setupSize;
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
      } finally {
        await sink.close();
      }
      hasher.close();
      final expected = release.setupSha256;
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
    AppRelease release,
  ) async {
    final apiUrl = release.setupApiUrl;
    if (_token.isEmpty || apiUrl == null) {
      return http.Request('GET', release.setupUrl!);
    }
    final request = http.Request('GET', apiUrl)
      ..followRedirects = false
      ..headers.addAll({'Accept': 'application/octet-stream', ..._apiHeaders});
    final response = await client.send(request);
    await response.stream.drain<void>();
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
