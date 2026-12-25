/// The app logic without the Flutter UI, for the native iPhone and Mac
/// apps (SwiftUI). The native side runs this in a headless Flutter engine
/// ([nativeMain]): it receives the whole state as JSON whenever it
/// changes, and asks for actions over the same channel.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'controller.dart';
import 'core/diagnosis.dart';
import 'geo.dart';
import 'models.dart';
import 'router_client.dart';
import 'server_admin.dart';
import 'i18n.dart';

const _channel = MethodChannel('vpnhub/app');

/// What the native apps' engine runs (see `nativeMain` in main.dart).
Future<void> runNative() async {
  WidgetsFlutterBinding.ensureInitialized();
  final c = AppController();
  await c.load();
  NativeBridge(c).start();
}

class NativeBridge {
  NativeBridge(this.c);
  final AppController c;
  World? _world;
  bool _queued = false;

  void start() {
    _channel.setMethodCallHandler(_handle);
    c.addListener(_push);
    World.load().then((w) {
      _world = w;
      _push();
    });
    _push();
  }

  /// Sends the state once per burst of changes.
  void _push() {
    if (_queued) return;
    _queued = true;
    scheduleMicrotask(() {
      _queued = false;
      _channel.invokeMethod<void>('state', snapshot()).catchError((_) {});
    });
  }

  static int? _ms(DateTime? t) => t?.millisecondsSinceEpoch;

  Map<String, Object?>? _at(Spot? s) {
    final l = s == null ? null : _world?.locate(s);
    return l == null ? null : {'lon': l.lon, 'lat': l.lat};
  }

  String _exitLabel(HopExit e) => hopExitLabel(e, e.country == null ? null : _world?.countryName(Spot(country: e.country)));

  Map<String, Object?> _exit(HopExit e) => {
    'id': e.id,
    'provider': e.provider,
    'providerLabel': e.providerLabel,
    'label': _exitLabel(e),
    'country': e.country,
    'countryName': e.country == null ? null : _world?.countryName(Spot(country: e.country)) ?? e.countryName,
    'city': e.city,
    'region': hopRegion(e.country),
    'load': e.load,
    'ready': e.ready,
    'server': e.server,
    'error': e.error,
    'at': e.lat != null && e.lon != null ? {'lon': e.lon, 'lat': e.lat} : _at(Spot(country: e.country)),
  };

  /// A hub's answer about a user's (or a router's) Multi Hop.
  Map<String, Object?> _hop(Map<String, dynamic> j) => {
    'enabled': j['enabled'] == true,
    'exit': j['exit'] is Map ? _exit(HopExit.fromJson((j['exit'] as Map).cast<String, dynamic>())) : null,
    'exits': [for (final e in (j['exits'] as List?) ?? const []) _exit(HopExit.fromJson((e as Map).cast<String, dynamic>()))],
  };

  /// A router's own VPN, with its place named as an exit is.
  Object? _vpn(Object? v) =>
      v is! Map ? null : {...v, 'place': v['place'] is Map ? _exit(HopExit.fromJson((v['place'] as Map).cast<String, dynamic>())) : null};

  Map<String, Object?> _vpns(Map<String, dynamic> j) => {
    ...j,
    if (j['list'] is List) 'list': [for (final v in j['list'] as List) _vpn(v)],
  };

  Map<String, Object?> snapshot() {
    final d = c.diagnosis;
    final findings = d?.findings ?? const <Finding>[];
    final lan = c.lanRouter;
    return {
      'status': c.status.name,
      'paused': c.paused,
      'autoPaused': c.autoPaused,
      'pausedUntil': _ms(c.pausedUntil),
      'connectedSince': _ms(c.connectedSince),
      'busy': c.busy,
      'message': c.message,
      'update': switch (c.appUpdate) {
        null => null,
        final u => {'current': u.current, 'wanted': u.wanted, 'tooOld': u.tooOld, 'url': u.url, 'until': _ms(u.until), 'mayConnect': u.mayConnect},
      },
      'activeId': c.activeId,
      'profiles': [
        for (final p in c.profiles)
          {
            'id': p.id,
            'name': p.name,
            'host': Uri.tryParse(p.subUrl)?.host ?? '',
            'updatedAt': _ms(p.updatedAt),
            'pinned': p.certSha256 != null,
            'nodes': [
              for (final n in c.listed(p.nodes))
                {
                  'tag': n.tag,
                  'proto': n.proto,
                  'label': NodeInfo.protoLabel(n.proto),
                  'host': n.host,
                  'port': n.port,
                  'portLabel': n.portLabel,
                  'network': n.network,
                  'tunnel': n.isTunnel,
                  'unfit': c.unfit(n),
                },
            ],
            'at': _at(p.location),
            'place': p.location == null ? null : _world?.countryName(p.location!),
            'hopEnabled': p.hopEnabled,
            'hopExit': p.hopExit == null ? null : _exit(p.hopExit!),
          },
      ],
      'hopping': c.hopping,
      'me': _at(c.me),
      'mePlace': c.me == null ? null : _world?.countryName(c.me!),
      'settings': c.settings.toJson(),
      'lang': lang.code,
      'selectedNode': c.selectedNode,
      'autoNode': c.autoNode,
      // -1: the last test failed; absent: not tested.
      'delays': {for (final MapEntry(:key, :value) in c.delays.entries) key: value ?? -1},
      'diagnosis': d == null
          ? null
          : {
              'condition': d.condition.name,
              'best': d.best,
              'suspect': [for (final f in findings) ?f.node?.tag],
              'suspectProtos': [
                for (final f in findings)
                  if (f.kind == FindingKind.protocol) ?f.node?.proto,
              ],
            },
      'lastEvaluated': _ms(c.lastEvaluated),
      'evaluating': c.evaluating,
      'networkType': c.networkType,
      'restricted': c.restricted,
      'routers': [
        for (final r in c.routers) {'id': r.id, 'name': r.name, 'host': r.host},
      ],
      'servers': [
        for (final s in c.servers) {'id': s.id, 'name': s.name, 'url': s.url, 'username': s.username, 'signedIn': s.token.isNotEmpty && !s.expired},
      ],
      'lanRouter': lan == null
          ? null
          : {'id': lan.id, 'name': lan.name, 'host': lan.host, 'paired': c.currentRouter != null, 'setup': lan.setup, 'model': lan.model},
      'events': [
        for (final e in c.events.take(20)) {'time': _ms(e.time), 'text': e.text, 'warn': e.warn},
      ],
      'platform': c.core.platform,
    };
  }

  Profile _profile(Object? id) => c.profiles.firstWhere((p) => p.id == id, orElse: () => throw _Fail(tr('找不到這個訂閱')));

  AdminServer _server(Object? id) => c.servers.firstWhere((s) => s.id == id, orElse: () => throw _Fail(tr('找不到這部伺服器')));

  PairedRouter _router(Object? id) => c.routers.firstWhere((r) => r.id == id, orElse: () => throw _Fail(tr('找不到這部路由器')));

  Future<Object?> _handle(MethodCall call) async {
    final a = (call.arguments as Map?)?.cast<String, Object?>() ?? const {};
    try {
      return await _run(call.method, a);
    } on PlatformException {
      rethrow;
    } catch (e) {
      throw PlatformException(code: 'failed', message: e.toString());
    }
  }

  Future<Object?> _run(String method, Map<String, Object?> a) async {
    switch (method) {
      case 'state':
        return snapshot();
      case 'mapData':
        final b = await rootBundle.load('assets/map/world.bin');
        return b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
      // Country flags: one image of cells, and the cell size and codes.
      case 'flagImage':
        final b = await rootBundle.load('assets/map/flags.png');
        return b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
      case 'flagIndex':
        return rootBundle.loadString('assets/map/flags.txt');
      case 'connect':
        await c.connect(user: true);
      case 'disconnect':
        await c.disconnect(user: true);
      case 'toggle':
        await c.toggle();
      case 'pause':
        await c.pause(Duration(minutes: (a['minutes'] as num).toInt()));
      case 'resume':
        await c.resume();
      case 'evaluate':
        await c.evaluate();
      case 'linesShown':
        await c.linesShown();
      case 'closeUpdate':
        await c.closeUpdate();
      case 'connectToUpdate':
        await c.connectToUpdate();
      case 'clearMessage':
        c.clearMessage();
      case 'selectProfile':
        await c.selectProfile(_profile(a['id']));
      case 'removeProfile':
        await c.removeProfile(_profile(a['id']));
      case 'updateProfile':
        await c.updateProfile(_profile(a['id']));
      case 'importLink':
        final p = await c.importLink(a['link'] as String);
        return {'name': p.name, 'nodes': p.nodes.length};
      case 'openLink':
        // vpnhub:// links opened from outside (QR codes, the panel).
        final link = a['link'] as String;
        final host = Uri.tryParse(link)?.host;
        if (host == 'router') {
          final r = await c.pairRouterLink(link);
          await c.scanRouter();
          return tr('已和路由器「{}」配對', [r.name]);
        }
        // The passkey page returning: the sign-in finishes through
        // adminPasskeyWait, which is already waiting.
        if (host == 'admin-auth') return null;
        if (host == 'admin') {
          try {
            final s = await c.addServerLink(link);
            return tr('已加入管理：{}', [s.name]);
          } on AdminException catch (e) {
            throw PlatformException(code: e.code ?? 'failed', message: e.message, details: e.details);
          }
        }
        final p = await c.importLink(link);
        return tr('已導入：{}', [p.name]);
      case 'connectionInfo':
        return c.watch.poll().toJson(c.watch.path);
      case 'selectNode':
        await c.selectNode(a['tag'] as String);
      case 'hopExits':
        return [for (final e in await c.hopExits()) _exit(e)];
      case 'setHopExit':
        await c.setHopExit(a['id'] as String? ?? '');
        return c.active?.hopExit == null ? null : _exit(c.active!.hopExit!);
      case 'setHopMode':
        await c.setHopMode(HopMode.values.firstWhere((m) => m.name == a['mode'], orElse: () => HopMode.all), [
          for (final d in (a['domains'] as List?) ?? const []) '$d',
        ]);
      case 'setLanguage':
        await c.setLanguage(a['code'] as String? ?? '');
      case 'setSettings':
        final s = c.settings;
        final j = {...s.toJson(), ...((a['values'] as Map?)?.cast<String, Object?>() ?? const {})};
        final next = AppSettings.fromJson(j);
        final onlySelection =
            next.desktopMode == s.desktopMode &&
            next.bypassCN == s.bypassCN &&
            next.autoReport == s.autoReport &&
            next.mixedPort == s.mixedPort &&
            next.autoPauseOnRouter == s.autoPauseOnRouter;
        s
          ..desktopMode = next.desktopMode
          ..bypassCN = next.bypassCN
          ..autoReport = next.autoReport
          ..mixedPort = next.mixedPort
          ..selection = next.selection
          ..preference = next.preference
          ..autoPauseOnRouter = next.autoPauseOnRouter;
        await (onlySelection ? c.saveSelectionSettings() : c.saveSettings());
      case 'pairRouter':
        final r = await c.pairRouter(a['host'] as String, password: a['password'] as String?, claim: a['claim'] == true);
        return {'id': r.id, 'name': r.name};
      case 'pairRouterLink':
        final r = await c.pairRouterLink(a['link'] as String);
        return {'id': r.id, 'name': r.name};
      case 'scanRouter':
        await c.scanRouter();
      case 'forgetRouter':
        await c.forgetRouter(_router(a['id']));
      case 'signIn':
        try {
          final s = await c.signIn(a['url'] as String, a['username'] as String, a['password'] as String, trust: a['trust'] as String?);
          return {'id': s.id, 'name': s.name};
        } on AdminException catch (e) {
          throw PlatformException(code: e.code ?? 'failed', message: e.message, details: e.details);
        }
      case 'adminPasskeyWait':
        // After `passkey`: the app shows the page in the browser meanwhile.
        try {
          final s = await c.waitPasskey(a['ticket'] as String);
          return {'id': s.id, 'name': s.name};
        } on AdminException catch (e) {
          throw PlatformException(code: e.code ?? 'failed', message: e.message, details: e.details);
        }
      case 'forgetServer':
        await c.forgetServer(_server(a['id']));
      case 'server':
        // The panel API: {id, method, path, body}; QR codes as bytes.
        final s = _server(a['id']);
        final path = a['path'] as String;
        if (!path.startsWith('/api/')) throw _Fail(tr('不支援的操作'));
        try {
          if (a['bytes'] == true) return await c.admin(s).bytes(path);
          final body = a['json'] is String ? jsonDecode(a['json'] as String) : a['body'];
          final r = await c.serverCall(s, a['method'] as String? ?? 'GET', path, body);
          return r == null ? null : jsonEncode(r);
        } on AdminException catch (e) {
          throw PlatformException(code: e.code ?? 'failed', message: e.message, details: e.details);
        }
      case 'serverHop':
        // An admin's view of Multi Hop: are exits set up, and every exit.
        try {
          final j = (await c.serverCall(_server(a['id']), 'GET', '/api/hop', null) as Map?)?.cast<String, dynamic>() ?? const {};
          final inUse = {for (final e in (j['in_use'] as List?) ?? const []) (e as Map)['id']: e.cast<String, dynamic>()};
          return {
            'ready': j['nord'] != null || j['surfshark'] != null || ((j['custom'] as List?)?.isNotEmpty ?? false),
            'exits': [
              for (final e in (j['exits'] as List?) ?? const []) _exit(HopExit.fromJson({...(e as Map).cast<String, dynamic>(), ...?inUse[e['id']]})),
            ],
          };
        } on AdminException catch (e) {
          throw PlatformException(code: e.code ?? 'failed', message: e.message, details: e.details);
        }
      case 'router':
        final r = _router(a['id']);
        final op = a['op'] as String, args = (a['args'] as Map?)?.cast<String, Object?>() ?? const <String, Object?>{};
        try {
          return await _routerOp(r, c.routerClient(r), op, args);
        } on RouterException catch (e) {
          // The status tells the pages apart: 404 (before this feature), 410
          // (a change already undone)…
          throw PlatformException(code: e.code ?? '${e.status}', message: e.message);
        }
      default:
        throw MissingPluginException(method);
    }
    return null;
  }

  static String _op(Map<String, Object?> a) {
    final op = a['name'];
    return RouterClient.ops.contains(op) ? op! as String : throw MissingPluginException('router.$op');
  }

  Future<Object?> _routerOp(PairedRouter paired, RouterClient r, String op, Map<String, Object?> a) async {
    switch (op) {
      case 'status':
        final s = await r.status();
        return {...s, 'vpn': _vpn(s['vpn'])};
      case 'lan':
        final (devices, rules, mode) = await r.lan();
        return {
          'devices': [
            for (final d in devices) {...d.raw, 'label': d.label, 'mode': d.mode.name, 'kind': d.kind},
          ],
          'rules': rules.toJson(),
          'default_mode': mode?.name,
        };
      case 'get':
        return _vpns(await r.get(_op(a)));
      case 'post':
        return _vpns(await r.post(_op(a), (a['body'] as Map?)?.cast<String, Object?>() ?? const {}));
      case 'backups':
        return c.routerBackups.list();
      case 'backupNow':
        await c.backupRouter(paired);
        return c.routerBackups.list();
      case 'restoreBackup':
        return c.restoreRouter(paired, a['backup'] as String);
      case 'deleteBackup':
        await c.routerBackups.remove(a['backup'] as String);
        return c.routerBackups.list();
      case 'reset':
        return r.post('reset', {'password': a['password']});
      // After a reset the router no longer knows this device.
      case 'drop':
        await c.dropRouter(paired);
      case 'profileLink':
        return c.linkOf(_profile(a['profile']));
      case 'importProfile':
        await r.changeVpn('import', {'link': await c.linkOf(_profile(a['profile']))});
      // A change of the router's VPN, answered once it was tried.
      case 'changeVpn':
        await r.changeVpn(a['name'] == 'import' ? 'import' : 'vpn', (a['body'] as Map).cast<String, Object?>());
      // Client or server, answered once it is.
      case 'become':
        await r.become(a['mode'] as String, host: a['host'] as String?, password: a['password'] as String?);
      case 'vpnPlaces':
        return _hop({'enabled': true, 'exits': await r.vpnPlaces(a['vpn'] as String)});
      case 'check':
        await r.check();
      case 'update':
        await r.update();
      case 'select':
        await r.select(a['node'] as String);
      case 'settings':
        await r.settings((a['values'] as Map).cast<String, Object>());
      case 'device':
        await r.setDevice(a['mac'] as String, DeviceMode.parse(a['mode'] as String?), name: a['name'] as String?);
      case 'hop':
        return _hop(await r.hop());
      case 'setHop':
        return _hop(await r.setHop(a['exit'] as String? ?? ''));
      case 'upgradeStatus':
        return a['offline'] == true ? await r.upgradeState() : await r.upgradeStatus();
      case 'upgrade':
        return await r.upgrade();
      case 'domains':
        final rules = await r.setDomains(DomainRules.fromJson((a['rules'] as Map?)?.cast<String, dynamic>()));
        return rules.toJson();
      default:
        throw MissingPluginException('router.$op');
    }
    return null;
  }
}

class _Fail implements Exception {
  const _Fail(this.message);
  final String message;
  @override
  String toString() => message;
}

/// For tests: the JSON the native side sees.
@visibleForTesting
Map<String, Object?> nativeSnapshot(AppController c) => NativeBridge(c).snapshot();
