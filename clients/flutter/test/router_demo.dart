// A made-up router for the router page's tests and screenshots.
import 'dart:convert';

import 'package:vpnhub/router_client.dart';

final demoRouter = PairedRouter(id: 'r1', name: '客廳 OpenWrt', host: '192.168.1.1', token: 't', pin: 'ab');

const _mac = '02:00:00:00:00:0';

Map<String, Object?> demoAnswers({bool setup = false, bool pending = false}) => {
  'hello': {'vpnhub_router': 1, 'id': 'r1', 'name': '客廳 OpenWrt', 'model': 'GL.iNet GL-MT6000', 'paired': true, 'configured': !setup, 'setup': setup},
  'status': {
    'enabled': true,
    'running': true,
    'hub': 'hub.example.com',
    'current': 'hy2-10444',
    'selection': 'smart',
    'preference': 'balanced',
    'bypass_cn': true,
    'auto_report': true,
    'state': {
      'condition': 'normal',
      'best': 'hy2-10444',
      'nodes': [
        for (final (tag, proto, net, port, ms) in [
          ('hy2-10444', 'hysteria2', 'udp', 10444, 38),
          ('vless-10443', 'vless-reality', 'tcp', 10443, 46),
          ('ss-10445', 'shadowsocks', 'tcp', 10445, 51),
          ('wg-10446', 'wireguard', 'udp', 10446, -1),
        ])
          {'tag': tag, 'proto': proto, 'network': net, 'port': port, 'delay': ms, 'suspect': ms < 0},
      ],
    },
  },
  'system': {
    'name': '客廳 OpenWrt',
    'model': 'GL.iNet GL-MT6000',
    'firmware': 'OpenWrt 24.10.4 r28959',
    'uptime': 1112400,
    'wan': {'present': true, 'up': true, 'link': true, 'proto': 'pppoe', 'ip': '203.0.113.24', 'public': true, 'uptime': 372000},
    'lan_ip': '192.168.1.1',
    'online': 4,
    'today': [734003200, 9556302233],
    'ssids': ['Lok Home'],
    'wifi': true,
    'notice': {'title': '有新裝置連入', 'time': 1798000000},
    'pending': pending ? {'id': 'p1', 'seconds': 240} : null,
    'password_set': true,
  },
  'lan': {
    'devices': [
      {
        'mac': '${_mac}1',
        'ip': '192.168.1.21',
        'name': '媽媽 iPhone',
        'online': true,
        'mode': 'split',
        'paused': false,
        'blocked': false,
        'schedule': null,
        'usage': {
          'today': [52428800, 1288490188],
          'month': [943718400, 32212254720],
        },
      },
      {
        'mac': '${_mac}2',
        'ip': '192.168.1.30',
        'name': '客廳電視',
        'online': true,
        'mode': 'global',
        'paused': false,
        'blocked': false,
        'schedule': null,
        'usage': {
          'today': [104857600, 6979321856],
          'month': [2147483648, 118111600640],
        },
      },
      {
        'mac': '${_mac}3',
        'ip': '192.168.1.42',
        'name': '細佬 Switch',
        'online': true,
        'mode': 'split',
        'paused': false,
        'blocked': true,
        'schedule': {
          'enabled': true,
          'days': [0, 1, 2, 3, 4],
          'from': '22:00',
          'to': '07:00',
        },
        'usage': {
          'today': [10485760, 419430400],
          'month': [314572800, 9663676416],
        },
      },
      {
        'mac': '${_mac}4',
        'ip': '192.168.1.50',
        'name': 'NAS',
        'online': true,
        'mode': 'direct',
        'paused': false,
        'blocked': false,
        'schedule': null,
        'usage': {
          'today': [566231040, 869259008],
          'month': [12884901888, 21474836480],
        },
      },
      {
        'mac': '${_mac}5',
        'ip': '',
        'name': 'MacBook Air',
        'online': false,
        'mode': 'split',
        'paused': false,
        'blocked': false,
        'schedule': null,
        'usage': {
          'today': [0, 0],
          'month': [104857600, 2147483648],
        },
      },
    ],
    'rules': {
      'multi_hop': true,
      'proxy': ['chatgpt.com'],
      'direct': ['hsbc.com.hk'],
      'hop': <String>[],
    },
    'default_mode': 'split',
  },
  'hop': {
    'enabled': true,
    'exit': {'id': 'x', 'country': 'JP', 'city': 'Tokyo', 'provider': 'surfshark', 'ready': true},
    'exits': <Object>[],
  },
  'upgrade': {'current': 'v3.6.0', 'latest': 'v3.6.0', 'available': false, 'state': 'idle', 'error': ''},
  'wifi': {
    'supported': true,
    'wpa3': true,
    'radios': [
      for (final (id, band, ch, width) in [('radio0', '2g', '6', 'HE20'), ('radio1', '5g', '36', 'HE160')])
        {
          'id': id,
          'band': band,
          'enabled': true,
          'ssid': 'Lok Home',
          'key': 'sunny-day-8',
          'encryption': 'sae-mixed',
          'hidden': false,
          'channel': ch,
          'htmode': width,
          'channels': band == '2g' ? [1, 6, 11] : [36, 40, 44, 48, 149, 153],
          'htmodes': band == '2g' ? ['HE20', 'HE40'] : ['HE20', 'HE40', 'HE80', 'HE160'],
          'encryptions': ['psk2', 'sae-mixed', 'sae', 'none'],
        },
    ],
    'guest': {'enabled': true, 'ssid': 'Lok Guest', 'key': 'welcome-88', 'encryption': 'psk2', 'mode': 'direct'},
    'pending': null,
  },
  'wan': {
    'proto': 'pppoe',
    'username': 'home1234@isp',
    'has_password': true,
    'ipaddr': '',
    'netmask': '',
    'gateway': '',
    'dns': <String>[],
    'vlan': 0,
    'mtu': 0,
    'mac': '',
    'ipv6': true,
    'has_ipv6': true,
    'status': <String, Object>{},
  },
  'services': {
    'services': [
      for (final (id, name, to) in [
        ('netflix', 'Netflix', 'hop'),
        ('youtube', 'YouTube', 'proxy'),
        ('chatgpt', 'ChatGPT', 'proxy'),
        ('hkbank', '香港銀行', 'direct'),
        ('telegram', 'Telegram', 'none'),
      ])
        {'id': id, 'name': name, 'target': to},
    ],
  },
  'ports': {
    'ports': [
      {'id': 'a', 'kind': 'forward', 'name': 'NAS 網頁', 'proto': 'tcp', 'port': '5001', 'ip': '192.168.1.50', 'to_port': '5001', 'enabled': true},
      {'id': 'b', 'kind': 'forward', 'name': 'Minecraft', 'proto': 'tcp udp', 'port': '25565', 'ip': '192.168.1.50', 'to_port': '25565', 'enabled': false},
    ],
    'wan_ip': '203.0.113.24',
    'public': true,
  },
  'ddns': {
    'provider': 'cloudflare',
    'domain': 'home.example.com',
    'zone': '',
    'username': '',
    'server': '',
    'url': '',
    'has_token': true,
    'has_password': false,
    'v6': false,
    'enabled': true,
    'ipv4': '203.0.113.24',
    'updated_at': 1798000000,
    'error': '',
  },
  'notices': {
    'notices': [
      {'id': 2, 'time': 1798000000, 'kind': 'device', 'title': '有新裝置連入', 'text': 'iPad（192.168.1.61）'},
      {'id': 1, 'time': 1797950000, 'kind': 'wan', 'title': '寬頻已恢復', 'text': '斷線約 3 分鐘'},
    ],
    'push': {
      'service': 'ntfy',
      'set': true,
      'chat': '',
      'kinds': ['router', 'wan'],
    },
  },
  'diagnose': {
    'state': 'done',
    'steps': [
      {'id': 'link', 'name': '寬頻接駁', 'ok': true, 'detail': 'PPPoE 203.0.113.24'},
      {'id': 'internet', 'name': '互聯網', 'ok': true, 'detail': '連得到'},
      {'id': 'dns', 'name': '域名解析（DNS）', 'ok': false, 'detail': '192.0.2.1'},
    ],
    'verdict': {
      'ok': false,
      'code': 'dns',
      'title': 'DNS 出問題',
      'text': '路由器上到網，但查不到網站地址，所以打不開網頁。可以改用公共 DNS。',
      'fixes': ['dns', 'service'],
    },
  },
  'setup': {
    'setup': setup,
    'scope': 'all',
    'model': 'GL.iNet GL-MT6000',
    'id': 'r1',
    'wan': {'present': true, 'up': false, 'link': true, 'proto': 'dhcp', 'ip': '', 'error': ''},
    'wifi': true,
    'wpa3': true,
    'radios': [
      for (final (id, band, width) in [('radio0', '2g', 'HE20'), ('radio1', '5g', 'HE80')])
        {
          'id': id,
          'band': band,
          'enabled': true,
          'channel': 'auto',
          'htmode': width,
          'channels': band == '2g' ? [1, 6, 11] : [36, 40, 44, 48, 149, 153],
          'htmodes': band == '2g' ? ['HE20', 'HE40'] : ['HE20', 'HE40', 'HE80', 'HE160'],
          'encryptions': ['psk2', 'sae-mixed', 'sae'],
        },
    ],
    'configured': false,
    'password_set': false,
  },
};

/// Every call the pages make, answered; [log] gets the changes.
void fakeRouter(Map<String, Object?> answers, [List<(String, Object?)>? log]) {
  RouterClient.fake = (method, op, body) async {
    if (method == 'POST') log?.add((op, jsonDecode(jsonEncode(body))));
    final a = answers[op] ?? {'ok': true};
    return (200, jsonDecode(jsonEncode(a)));
  };
}
