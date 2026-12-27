import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../models.dart';
import '../i18n.dart';

/// Runs the sing-box core on the current platform.
abstract class VpnCore {
  factory VpnCore() {
    if (Platform.isAndroid || Platform.isIOS || ChannelCore.macTunnel) return ChannelCore();
    return DesktopCore();
  }

  /// Platform name sent to the hub (`platform=` query).
  String get platform;

  /// Hub profile mode for this platform (`tun`, `proxy`, `socks`).
  String profileMode(AppSettings s);

  CoreStatus get status;
  String? get lastError;
  Stream<CoreStatus> get statusStream;

  Future<void> start(String configJson);
  Future<void> stop();

  /// Stops the tunnel for a while. [until] null means "until the VPN-HUB
  /// router at [routerHosts] is gone". Android keeps a notification and
  /// resumes by itself even when the app is closed; on iPhone the tunnel
  /// stays up, sends everything direct and resumes at [until] by itself;
  /// elsewhere the app resumes (see AppController).
  Future<void> pause({DateTime? until, List<String> routerHosts = const []});
}

/// Android (VpnService), iOS and the Mac app from TestFlight (both
/// NetworkExtension) are implemented natively:
/// they run sing-box with a local SOCKS inbound and feed it packets from the
/// TUN device with hev-socks5-tunnel; this side only passes the profile.
class ChannelCore implements VpnCore {
  ChannelCore() {
    _events.receiveBroadcastStream().listen((e) {
      final s = e as String;
      if (s.startsWith('error:')) {
        _lastError = errorText(s.substring(6));
        _set(CoreStatus.error);
      } else {
        _set(CoreStatus.values.firstWhere((v) => v.name == s, orElse: () => CoreStatus.stopped));
      }
    }, onError: (_) {});
    _method
        .invokeMethod<String>('status')
        .then((s) {
          if (s != null) _set(CoreStatus.values.firstWhere((v) => v.name == s, orElse: () => CoreStatus.stopped));
        })
        .catchError((_) {});
  }

  /// `system:<code>`: iOS or macOS ended the tunnel, `start:<code>`: it did
  /// not come up; they do not say why.
  static String errorText(String e) => switch (e.split(':')) {
    ['system', final code] => tr('VPN 意外停止（系統代號 {}），會自動重新連接。', [code]),
    ['start', final code] => tr('VPN 啟動失敗（系統代號 {}），請再試一次。', [code]),
    _ => trAny(e),
  };

  /// The Mac app from TestFlight carries the iPhone app's packet tunnel; the
  /// one in the DMG has none and runs the sing-box binary (DesktopCore).
  static final macTunnel = Platform.isMacOS && Directory('${File(Platform.resolvedExecutable).parent.path}/../PlugIns/PacketTunnel.appex').existsSync();

  /// Runs and updates the way Apple's stores have it: iPhone, and the Mac
  /// app from TestFlight.
  static final apple = Platform.isIOS || macTunnel;

  static const _method = MethodChannel('vpnhub/core');
  static const _events = EventChannel('vpnhub/core/status');

  final _ctrl = StreamController<CoreStatus>.broadcast();
  CoreStatus _status = CoreStatus.stopped;
  String? _lastError;

  /// The VPN's notification follows the app's language (Android).
  static void useLanguage(String code) {
    if (Platform.isAndroid) _method.invokeMethod('language', {'code': code}).ignore();
  }

  /// iPhone, Mac: Cloudflare's trace, asked around the tunnel; null elsewhere
  /// or without an answer.
  static Future<String?> directTrace() async {
    if (!apple) return null;
    try {
      return await _method.invokeMethod<String>('directTrace').timeout(const Duration(seconds: 12));
    } catch (_) {
      return null;
    }
  }

  /// Android: has the system install the APK at [path] (it asks first).
  static Future<void> install(String path) => _method.invokeMethod<void>('install', {'path': path});

  /// iPhone, Mac: what the tunnel noted about runs that ended on their own,
  /// told once (JSON; see TunnelDiary in PacketTunnelProvider.swift).
  static Future<String?> deaths() async {
    if (!apple) return null;
    try {
      return await _method.invokeMethod<String>('deaths');
    } catch (_) {
      return null;
    }
  }

  void _set(CoreStatus s) {
    _status = s;
    _ctrl.add(s);
  }

  @override
  String get platform => Platform.isAndroid ? 'android' : (Platform.isIOS ? 'ios' : 'macos');

  @override
  String profileMode(AppSettings s) => 'socks';

  @override
  CoreStatus get status => _status;
  @override
  String? get lastError => _lastError;
  @override
  Stream<CoreStatus> get statusStream => _ctrl.stream;

  @override
  Future<void> start(String configJson) async {
    _lastError = null;
    _set(CoreStatus.connecting);
    try {
      await _method.invokeMethod('start', {'config': configJson});
    } on PlatformException catch (e) {
      _lastError = e.message ?? e.code;
      _set(CoreStatus.error);
      rethrow;
    }
  }

  @override
  Future<void> stop() async {
    _set(CoreStatus.stopping);
    await _method.invokeMethod('stop');
  }

  @override
  Future<void> pause({DateTime? until, List<String> routerHosts = const []}) async {
    if (apple) {
      // The tunnel stays up and goes direct (it resumes by itself at
      // [until]); an older extension that cannot pause is stopped instead.
      try {
        await _method.invokeMethod('pause', {'until': until?.millisecondsSinceEpoch ?? 0});
        _set(CoreStatus.paused);
      } on PlatformException {
        await stop();
      }
      return;
    }
    _set(CoreStatus.stopping);
    await _method.invokeMethod('pause', {'until': until?.millisecondsSinceEpoch ?? 0, 'hosts': routerHosts});
  }
}

/// Windows / macOS / Linux: runs the bundled sing-box binary.
class DesktopCore implements VpnCore {
  final _ctrl = StreamController<CoreStatus>.broadcast();
  CoreStatus _status = CoreStatus.stopped;
  String? _lastError;
  Process? _proc;
  int? _elevatedPid;
  bool _stopping = false;

  void _set(CoreStatus s) {
    _status = s;
    _ctrl.add(s);
  }

  @override
  String get platform => Platform.isWindows
      ? 'windows'
      : Platform.isMacOS
      ? 'macos'
      : 'linux';

  @override
  String profileMode(AppSettings s) => s.desktopMode == DesktopMode.tun ? 'tun' : 'proxy';

  @override
  CoreStatus get status => _status;
  @override
  String? get lastError => _lastError;
  @override
  Stream<CoreStatus> get statusStream => _ctrl.stream;

  /// Finds the sing-box binary shipped next to the app.
  static String? findBinary() {
    final exe = File(Platform.resolvedExecutable).parent.path;
    final name = Platform.isWindows ? 'sing-box.exe' : 'sing-box';
    final candidates = [
      '$exe${Platform.pathSeparator}$name',
      '$exe/../Resources/$name', // macOS .app bundle
      '$exe/lib/$name',
      '$exe/data/$name',
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return File(c).absolute.path;
    }
    return null;
  }

  Future<Directory> _workDir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}${Platform.pathSeparator}core');
    await d.create(recursive: true);
    return d;
  }

  @override
  Future<void> start(String configJson) async {
    await stop();
    _lastError = null;
    _stopping = false;
    final bin = findBinary();
    if (bin == null) {
      _lastError = tr('找不到 sing-box 核心（應與程式放在同一目錄）');
      _set(CoreStatus.error);
      throw StateError(_lastError!);
    }
    _set(CoreStatus.connecting);
    final dir = await _workDir();
    final cfg = File('${dir.path}${Platform.pathSeparator}config.json');
    await cfg.writeAsString(configJson, flush: true);
    if (!Platform.isWindows) await Process.run('chmod', ['600', cfg.path]);

    final check = await Process.run(bin, ['check', '-c', cfg.path, '-D', dir.path]);
    if (check.exitCode != 0) {
      _lastError = tr('設定檔無效：{}', [check.stderr]);
      _set(CoreStatus.error);
      throw StateError(_lastError!);
    }

    final needsRoot = configJson.contains('"type": "tun"');
    if (needsRoot && (Platform.isMacOS || Platform.isLinux)) {
      await _startElevated(bin, cfg.path, dir.path);
      return;
    }
    _proc = await Process.start(bin, ['run', '-c', cfg.path, '-D', dir.path], workingDirectory: dir.path);
    final log = StringBuffer();
    _proc!.stderr.transform(const SystemEncoding().decoder).listen((s) {
      log.write(s);
      if (log.length > 8000) {
        final t = log.toString();
        log
          ..clear()
          ..write(t.substring(t.length - 4000));
      }
    });
    _proc!.stdout.drain<void>();
    _proc!.exitCode.then((code) {
      _proc = null;
      if (_stopping) {
        _set(CoreStatus.stopped);
      } else {
        final tail = log.toString().trim().split('\n').where((l) => l.contains('FATAL') || l.contains('ERROR')).take(3).join('\n');
        _lastError = tr('sing-box 已退出 ({}){}{}', [
          code,
          tail.isNotEmpty ? '\n$tail' : '',
          needsRoot && Platform.isWindows ? tr('\nTUN 模式需要以系統管理員身分執行本程式') : '',
        ]);
        _set(CoreStatus.error);
      }
    });
    await _waitReady();
  }

  /// macOS / Linux TUN mode needs root: start sing-box via the system's
  /// authorization prompt and remember its PID.
  Future<void> _startElevated(String bin, String cfg, String dir) async {
    final logFile = '$dir/core.log';
    final pidFile = '$dir/core.pid';
    String q(String s) => "'${s.replaceAll("'", "'\\''")}'";
    final shell = 'nohup ${q(bin)} run -c ${q(cfg)} -D ${q(dir)} > ${q(logFile)} 2>&1 & echo \$! > ${q(pidFile)}';
    ProcessResult r;
    if (Platform.isMacOS) {
      final script = 'do shell script "${shell.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}" with administrator privileges';
      r = await Process.run('osascript', ['-e', script]);
    } else {
      r = await Process.run('pkexec', ['sh', '-c', shell]);
    }
    if (r.exitCode != 0) {
      _lastError = tr('未取得管理員權限：{}', [r.stderr]);
      _set(CoreStatus.error);
      throw StateError(_lastError!);
    }
    _elevatedPid = int.tryParse((await File(pidFile).readAsString()).trim());
    await _waitReady();
  }

  /// Waits until the clash API answers (the core is up).
  Future<void> _waitReady() async {
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (_status == CoreStatus.error) return;
      try {
        final s = await Socket.connect('127.0.0.1', 9090, timeout: const Duration(milliseconds: 300));
        s.destroy();
        _set(CoreStatus.connected);
        return;
      } catch (_) {}
    }
    _lastError = tr('核心啟動逾時');
    _set(CoreStatus.error);
  }

  /// TerminateProcess gives sing-box no chance to restore the system proxy.
  Future<void> _clearWindowsProxy() async {
    await Process.run('reg', [
      'add',
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
      '/v',
      'ProxyEnable',
      '/t',
      'REG_DWORD',
      '/d',
      '0',
      '/f',
    ]);
  }

  @override
  Future<void> stop() async {
    _stopping = true;
    if (_proc != null) {
      _set(CoreStatus.stopping);
      _proc!.kill();
      await _proc!.exitCode.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          _proc?.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
      _proc = null;
      if (Platform.isWindows) await _clearWindowsProxy();
    }
    if (_elevatedPid != null) {
      _set(CoreStatus.stopping);
      final cmd = 'kill $_elevatedPid';
      if (Platform.isMacOS) {
        await Process.run('osascript', ['-e', 'do shell script "$cmd" with administrator privileges']);
      } else {
        await Process.run('pkexec', ['sh', '-c', cmd]);
      }
      _elevatedPid = null;
    }
    if (_status != CoreStatus.error) _set(CoreStatus.stopped);
  }

  @override
  Future<void> pause({DateTime? until, List<String> routerHosts = const []}) => stop();
}
