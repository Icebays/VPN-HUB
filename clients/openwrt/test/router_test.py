#!/usr/bin/env python3
"""Runs the router's LAN API on a real OpenWrt (its root filesystem in a
container: procd, uhttpd, dnsmasq, fw4, nftables) with a home PC on the LAN
and a machine on the internet side, and checks what traffic really does.

  sudo SING_BOX=/path/to/static/sing-box clients/openwrt/test/router_test.py [name...]

IMAGE: a docker image of OpenWrt with curl (default: built from the
OpenWrt download site, version OPENWRT). Needs docker, iproute2, curl.
"""
import base64, json, os, re, shutil, socket, subprocess, sys, tempfile, threading, time, traceback, urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.dirname(HERE)
OPENWRT = os.environ.get('OPENWRT', '24.10.4')
P = os.environ.get('LAB', 'vht')
RT, PC, WAN = P + 'rt', P + 'pc', P + 'wan'
PASSWORD = 'router pass 1'
tests, token = [], ''


def sh(*a, check=True, inp=None, timeout=90):
    r = subprocess.run(a, input=inp, capture_output=True, timeout=timeout)
    if check and r.returncode:
        raise RuntimeError(f'{a}: {r.stderr.decode()[-600:]}{r.stdout.decode()[-600:]}')
    return r.stdout.decode(errors='replace')


def rt(cmd, check=True, timeout=90):
    return sh('docker', 'exec', RT, 'sh', '-c', cmd, check=check, timeout=timeout)


def pid(c):
    return sh('docker', 'inspect', '-f', '{{.State.Pid}}', c).strip()


def ns(c, *a, check=True, timeout=60):
    return sh('nsenter', '-t', pid(c), '-n', *a, check=check, timeout=timeout)


def eq(got, want, what=''):
    if got != want:
        raise AssertionError(f'{what}: got {got!r}, want {want!r}')


def test(f):
    tests.append(f)
    return f


def wait(f, seconds, what):
    end = time.time() + seconds
    while time.time() < end:
        if f():
            return
        time.sleep(.5)
    raise AssertionError('timed out: ' + what)


# ---- the lab ----

def image():
    if os.environ.get('IMAGE'):
        return os.environ['IMAGE']
    tag = f'vpnhub-openwrt-test:{OPENWRT}'
    if sh('docker', 'images', '-q', tag).strip():
        return tag
    url = f'https://downloads.openwrt.org/releases/{OPENWRT}/targets/x86/64/openwrt-{OPENWRT}-x86-64-rootfs.tar.gz'
    with tempfile.TemporaryDirectory() as d:
        sh('curl', '-fsSL', '--retry', '3', '-o', d + '/r.tgz', url, timeout=300)
        sh('docker', 'import', d + '/r.tgz', tag + '-base')
    sh('docker', 'rm', '-f', P + 'build', check=False)
    sh('docker', 'run', '--name', P + 'build', tag + '-base', '/bin/sh', '-c',
       'mkdir -p /var/lock /var/run && opkg update >/dev/null && opkg install curl ca-bundle >/dev/null && curl --version', timeout=300)
    sh('docker', 'commit', P + 'build', tag)
    sh('docker', 'rm', P + 'build')
    return tag


WIFI = '''config wifi-device 'radio0'
	option type 'mac80211'
	option path 'pci0000:00/0000:00:01.0'
	option band '2g'
	option channel '1'
	option htmode 'HE20'

config wifi-iface 'default_radio0'
	option device 'radio0'
	option network 'lan'
	option mode 'ap'
	option ssid 'Old home'
	option encryption 'psk2'
	option key 'old password'

config wifi-device 'radio1'
	option type 'mac80211'
	option path 'pci0000:00/0000:00:02.0'
	option band '5g'
	option channel '36'
	option htmode 'HE80'

config wifi-iface 'default_radio1'
	option device 'radio1'
	option network 'lan'
	option mode 'ap'
	option ssid 'Old home'
	option encryption 'psk2'
	option key 'old password'
'''


def push():
    d = tempfile.mkdtemp()
    os.chmod(d, 0o755)
    share = d + '/usr/share/vpnhub-client/'
    for p in ('usr/bin', 'www/cgi-bin', 'usr/share/vpnhub-client', 'etc/init.d'):
        os.makedirs(f'{d}/{p}')
    for a, b in (('vpnhub-client', 'usr/bin/vpnhub-client'), ('vpnhub-router-api', 'www/cgi-bin/vpnhub'),
                 ('files/vpnhub-client.init', 'etc/init.d/vpnhub-client'), ('files/vpnhub-router.init', 'etc/init.d/vpnhub-router')):
        shutil.copy(f'{SRC}/{a}', f'{d}/{b}')
        os.chmod(f'{d}/{b}', 0o755)
    for f in ('compose.uc', 'router.uc', 'own.uc', 'services.json', 'lang.json', 'guest.nft'):
        shutil.copy(f'{SRC}/files/{f}', share)
    for f in ('defaults', 'portal'):
        shutil.copytree(f'{SRC}/files/{f}', share + f)
    tar = subprocess.run(['tar', '-C', d, '--owner=0', '--group=0', '-cf', '-', '.'], capture_output=True, check=True).stdout
    sh('docker', 'exec', '-i', RT, 'tar', '-xf', '-', '-C', '/', inp=tar)
    shutil.rmtree(d)


def lab():
    img = image()
    down()
    sh('docker', 'run', '-d', '--name', RT, '--privileged', '--network', 'none', img, '/bin/sh', '-c',
       'while [ ! -e /sys/class/net/eth1 ]; do sleep 1; done; exec /sbin/init')
    for c in (PC, WAN):
        sh('docker', 'run', '-d', '--name', c, '--privileged', '--network', 'none', img, 'sleep', '99999')
    # No bridge in the container: netifd cannot make one there.
    rt("""rm -f /etc/config/network
cat > /etc/config/network <<'E'
config interface 'loopback'
	option device 'lo'
	option proto 'static'
	option ipaddr '127.0.0.1'
	option netmask '255.0.0.0'
config interface 'lan'
	option device 'eth0'
	option proto 'static'
	option ipaddr '192.168.1.1'
	option netmask '255.255.255.0'
config interface 'wan'
	option device 'eth1'
	option proto 'static'
	option ipaddr '203.0.113.2'
	option netmask '255.255.255.0'
	option gateway '203.0.113.9'
E
cp /etc/config/network /etc/lab-network; : > /etc/config/vpnhub_client
rm -f /sbin/ujail  # its jail does not start in every container, and dnsmasq with it
uci -q delete firewall.t1; uci -q commit firewall
printf '#!/bin/sh\\necho "$@" >> /tmp/reboots\\n' > /sbin/reboot.lab; rm -f /sbin/reboot; mv /sbin/reboot.lab /sbin/reboot; chmod 755 /sbin/reboot
printf '#!/bin/sh\\necho "wifi $@" >> /tmp/wifi.log\\n[ "$1" = config ] && cp /etc/lab-wireless /etc/config/wireless\\nexit 0\\n' > /sbin/wifi; chmod 755 /sbin/wifi
printf '#!/bin/sh\\n[ "$1" = -vsae ]\\n' > /usr/sbin/hostapd; chmod 755 /usr/sbin/hostapd
printf '#!/bin/sh\\ncp /etc/lab-network /etc/config/network\\n' > /bin/config_generate""")
    sh('docker', 'exec', '-i', RT, 'sh', '-c', 'cat > /etc/config/wireless; cp /etc/config/wireless /etc/lab-wireless', inp=WIFI.encode())
    if os.environ.get('SING_BOX'):
        sh('docker', 'cp', '-L', os.environ['SING_BOX'], RT + ':/usr/bin/sing-box')
    push()

    def cable(c1, if1, c2, if2, n):
        a, b = f'{P}{n}a', f'{P}{n}b'
        sh('ip', 'link', 'add', a, 'type', 'veth', 'peer', 'name', b)
        for i, c, name in ((a, c1, if1), (b, c2, if2)):
            sh('ip', 'link', 'set', i, 'netns', pid(c))
            ns(c, 'ip', 'link', 'set', i, 'name', name)
    cable(PC, 'eth0', RT, 'eth0', 'l')
    for c, ip, gw in ((PC, '192.168.1.50/24', '192.168.1.1'),):
        ns(c, 'ip', 'addr', 'add', ip, 'dev', 'eth0')
        ns(c, 'ip', 'link', 'set', 'eth0', 'up')
        ns(c, 'ip', 'route', 'add', 'default', 'via', gw)
    cable(WAN, 'eth0', RT, 'eth1', 'w')
    ns(WAN, 'ip', 'addr', 'add', '203.0.113.9/24', 'dev', 'eth0')
    ns(WAN, 'ip', 'addr', 'add', '198.51.100.7/32', 'dev', 'lo')
    for i in ('lo', 'eth0'):
        ns(WAN, 'ip', 'link', 'set', i, 'up')
    # The hub's WireGuard waits for a default route.
    ns(WAN, 'ip', 'route', 'add', 'default', 'dev', 'eth0')
    sh('docker', 'exec', PC, 'sh', '-c', 'mkdir -p /srv; echo home-pc > /srv/index.html; uhttpd -h /srv -p 0.0.0.0:8080')
    sh('docker', 'exec', WAN, 'sh', '-c', 'mkdir -p /srv; echo internet > /srv/index.html; head -c 300000 /dev/zero > /srv/big; uhttpd -h /srv -p 0.0.0.0:80')
    wait(lambda: 'uhttpd' in rt('ps w; ip -4 -o addr', check=False) and '192.168.1.1/' in rt('ip -4 -o addr', check=False), 60, 'the router to start')
    rt(f"printf '%s\\n%s\\n' '{PASSWORD}' '{PASSWORD}' | passwd root; /etc/init.d/vpnhub-router enable; /etc/init.d/vpnhub-router start; /etc/init.d/firewall restart 2>/dev/null; sleep 1")


def down():
    sh('docker', 'rm', '-f', RT, PC, WAN, check=False)


def web(c, url, *a, timeout=8):
    """(status, body) of a request made from machine c."""
    r = subprocess.run(['nsenter', '-t', pid(c), '-n', 'curl', '--noproxy', '*', '-sS', '-k', '-m', str(timeout), '-w', '\n%{http_code}', *a, url], capture_output=True)
    body, _, code = r.stdout.decode(errors='replace').rpartition('\n')
    return int(code or 0), body


def api(op, body=None, tok=None, base='https://192.168.1.1', timeout=60):
    a = ['-H', 'Authorization: Bearer ' + (token if tok is None else tok)]
    if body is not None:
        a += ['-H', 'Content-Type: application/json', '-d', json.dumps(body)]
    st, text = web(PC, f'{base}/cgi-bin/vpnhub?op={op}', *a, timeout=timeout)
    try:
        return st, json.loads(text)
    except ValueError:
        raise AssertionError(f'{op}: {st} {text[:300]!r} {rt("logread | grep vpnhub | tail -3", check=False)}')


def good(op, body=None, **k):
    st, j = api(op, body, **k)
    if st not in (200, 202):
        raise AssertionError(f'{op} {body}: {st} {j}')
    return j


def refused(op, body, text, status=400):
    st, j = api(op, body)
    if st != status or text not in j.get('error', ''):
        raise AssertionError(f'{op} {body}: got {st} {j}, want {status} with {text!r}')


def pc_mac():
    return ns(PC, 'cat', '/sys/class/net/eth0/address').strip() if False else re.search(r'link/ether (\S+)', ns(PC, 'ip', 'link', 'show', 'eth0'))[1]


def online():
    return web(PC, 'http://198.51.100.7/', timeout=3)[0] == 200


def uci(path):
    return rt(f'uci -q get {path}', check=False).strip()


# ---- tests ----

@test
def pairing():
    global token
    eq(api('system', tok='x')[0], 401, 'no token')
    eq(api('pair', {'password': 'wrong'})[0], 403, 'wrong password')
    token = good('pair', {'password': PASSWORD, 'device': 'test'})['token']
    s = good('system')
    eq((s['wan']['ip'], s['wan']['public'], s['lan_ip'], s['wifi'], s['ssids']), ('203.0.113.2', True, '192.168.1.1', True, ['Old home']), 'system')
    # The pairing QR code names the certificate the router really serves.
    url = json.loads(rt('vpnhub-client pair-code'))['url']
    der = subprocess.run(['nsenter', '-t', pid(PC), '-n', 'openssl', 's_client', '-connect', '192.168.1.1:443'], input=b'', capture_output=True).stdout
    fp = subprocess.run(['openssl', 'x509', '-outform', 'DER'], input=der, capture_output=True).stdout
    import hashlib
    eq(re.search(r'&p=([0-9a-f]+)', url)[1], hashlib.sha256(fp).hexdigest(), 'certificate in the pairing code')


@test
def usage_and_pause():
    assert online(), 'no internet to begin with'
    good('lan')
    web(PC, 'http://198.51.100.7/big')
    d = [x for x in good('lan')['devices'] if x['mac'] == pc_mac()][0]
    assert 300000 < d['usage']['today'][1] < 400000, d
    assert 200 < d['usage']['today'][0] < 60000, d
    eq(good('lan')['devices'][0]['usage']['today'][1], d['usage']['today'][1], 'counted once')
    good('device_net', {'mac': pc_mac(), 'paused': True})
    eq(online(), False, 'paused device online')
    d = good('lan')['devices'][0]
    eq((d['paused'], d['paused_until'], d['mode']), (True, 0, 'split'), 'paused')
    good('device_net', {'mac': pc_mac(), 'paused': False})
    # always the same address, and the same calls from LuCI, without a token
    good('device_net', {'mac': pc_mac(), 'fixed_ip': True})
    eq((good('lan')['devices'][0]['fixed_ip'], 'ip=\'192.168.1.50\'' in rt('uci show dhcp')), ('192.168.1.50', True), 'fixed IP')
    refused('device_net', {'mac': pc_mac(), 'fixed_ip': '10.9.9.9'}, '192.168.1.1')
    out = rt("vpnhub-client api device_net '%s'" % json.dumps({'mac': pc_mac(), 'fixed_ip': False}))
    eq((out.split('\n')[0], good('lan')['devices'][0]['fixed_ip']), ('200 OK', ''), 'from LuCI')
    eq(rt("vpnhub-client api device_net '{}'").split()[0], '400', 'LuCI error')
    eq(online(), True, 'resumed')
    good('device_net', {'mac': pc_mac(), 'paused': True, 'minutes': 30})
    until = good('lan')['devices'][0]['paused_until']
    assert 1700 < until - time.time() < 1900, until
    rt(f"uci set vpnhub_client.d_{pc_mac().replace(':', '')}.paused_until=1000; uci commit vpnhub_client; ucode /usr/share/vpnhub-client/router.uc tick")
    eq(online(), True, 'a pause that ran out')


@test
def schedule():
    now = time.gmtime(time.time() + 8 * 3600)
    hm = lambda m: '%02d:%02d' % ((m // 60) % 24, m % 60)
    m, wd = now.tm_hour * 60 + now.tm_min, (now.tm_wday + 1) % 7
    start = wd if m >= 60 else (wd - 1) % 7
    good('device_net', {'mac': pc_mac(), 'tz_offset': 480, 'schedule': {'enabled': True, 'days': [start], 'from': hm(m - 60), 'to': hm(m + 60)}})
    eq(online(), False, 'inside the schedule')
    eq(good('lan')['devices'][0]['blocked'], True, 'shown as blocked')
    good('device_net', {'mac': pc_mac(), 'schedule': {'enabled': True, 'days': [(start + 3) % 7], 'from': hm(m - 60), 'to': hm(m + 60)}})
    eq(online(), True, 'another day')
    good('device_net', {'mac': pc_mac(), 'schedule': {'enabled': True, 'days': [0, 1, 2, 3, 4, 5, 6], 'from': hm(m + 60), 'to': hm(m + 120)}})
    eq(online(), True, 'later today')
    refused('device_net', {'mac': pc_mac(), 'schedule': {'enabled': True, 'days': [], 'from': '22:00', 'to': '07:00'}}, '請最少選一日')
    refused('device_net', {'mac': pc_mac(), 'schedule': {'enabled': True, 'days': [1], 'from': '25:00', 'to': '07:00'}}, '時間無效')
    good('device_net', {'mac': pc_mac(), 'schedule': None})
    eq(good('lan')['devices'][0]['schedule'], None, 'schedule removed')


@test
def ports():
    from_net = lambda p: web(WAN, f'http://203.0.113.2:{p}/', '--interface', '198.51.100.7', timeout=3)
    eq(from_net(9000)[0], 0, 'closed to begin with')
    j = good('ports', {'kind': 'forward', 'name': 'NAS 網頁', 'proto': 'tcp', 'port': '9000', 'ip': '192.168.1.50', 'to_port': '8080', 'mac': pc_mac()})
    r = j['ports'][0]
    eq((r['name'], r['port'], r['to_port'], r['managed'], j['public']), ('NAS 網頁', '9000', '8080', True, True), 'the rule')
    eq(from_net(9000), (200, 'home-pc\n'), 'forwarded')
    eq(uci(f"dhcp.vpnhub_host_{pc_mac().replace(':', '')}.ip"), '192.168.1.50', 'address reserved')
    refused('ports', {'kind': 'forward', 'proto': 'tcp', 'port': '8990-9010', 'ip': '192.168.1.50'}, '已經有規則')
    good('ports', {'kind': 'forward', 'proto': 'udp', 'port': '9000', 'ip': '192.168.1.50'})
    refused('ports', {'kind': 'forward', 'proto': 'tcp', 'port': '70000', 'ip': '192.168.1.50'}, '端口')
    refused('ports', {'kind': 'forward', 'proto': 'tcp', 'port': '81', 'ip': '8.8.8.8'}, '裝置 IP')
    refused('ports', {'kind': 'forward', 'proto': 'tcp', 'port': '81-90', 'ip': '192.168.1.50', 'to_port': '100-101'}, '範圍')
    good('ports', {**r, 'id': r['id'], 'enabled': False})
    eq(from_net(9000)[0], 0, 'switched off')
    good('ports', {**r, 'enabled': True})
    eq(from_net(9000)[0], 200, 'switched on again')
    # A port on the router itself.
    rt('uhttpd -h /usr/share/vpnhub-client/portal -p 0.0.0.0:7777')
    eq(from_net(7777)[0], 0, 'router port closed')
    o = [x for x in good('ports', {'kind': 'open', 'name': 'x', 'proto': 'tcp', 'port': '7777'})['ports'] if x['kind'] == 'open'][0]
    eq(from_net(7777)[0], 200, 'router port open')
    eq(from_net(443)[0], 0, 'LuCI stays closed')
    for i in [x['id'] for x in good('ports')['ports']]:
        good('ports', {'delete': i})
    eq((from_net(9000)[0], from_net(7777)[0], good('ports')['ports']), (0, 0, []), 'all removed')
    refused('ports', {'delete': '@zone[0]'}, '找不到')
    assert o['managed']


@test
def broadband():
    w = good('wan')
    eq((w['proto'], w['ipaddr'], w['gateway'], w['vlan'], w['status']['up']), ('static', '203.0.113.2', '203.0.113.9', 0, True), 'WAN')
    refused('wan', {'proto': 'pppoe', 'username': 'me'}, '寬頻用戶名和密碼')
    refused('wan', {'proto': 'static', 'gateway': 'x'}, '閘道')
    refused('wan', {'dns': 'dns.google'}, 'DNS')
    refused('wan', {'vlan': 5000}, 'VLAN')
    refused('wan', {'mac': '01:00:00:00:00:01'}, 'MAC')
    refused('wan', {'mtu': 100}, 'MTU')
    eq(uci('network.wan.proto'), 'static', 'nothing changed by refused calls')
    j = good('wan', {'proto': 'pppoe', 'username': 'me@isp', 'password': "s'ecret", 'vlan': 35, 'dns': '1.1.1.1, 8.8.8.8', 'mtu': 1480})
    eq((j['proto'], j['username'], j['has_password'], j['vlan'], j['dns'], j['mtu'], j['ipaddr'], "s'ecret" in json.dumps(j)),
       ('pppoe', 'me@isp', True, 35, ['1.1.1.1', '8.8.8.8'], 1480, '', False), 'PPPoE')
    eq((uci('network.wan.device'), uci('network.wan.password')), ('eth1.35', "s'ecret"), 'written')
    good('wan', {'username': 'me@isp', 'password': '', 'vlan': 0})
    eq((uci('network.wan.device'), uci('network.wan.password')), ('eth1', "s'ecret"), 'an empty box keeps the password')
    good('wan', {'proto': 'static', 'ipaddr': '203.0.113.2', 'netmask': '255.255.255.0', 'gateway': '203.0.113.9', 'dns': '', 'mtu': 0})
    eq((uci('network.wan.username'), uci('network.wan.mtu')), ('', ''), 'PPPoE leftovers gone')
    wait(online, 20, 'internet back')


@test
def wifi():
    w = good('wifi')
    eq([(r['id'], r['band'], r['ssid'], r['key'], r['encryption'], r['enabled']) for r in w['radios']],
       [('radio0', '2g', 'Old home', 'old password', 'psk2', True), ('radio1', '5g', 'Old home', 'old password', 'psk2', True)], 'radios')
    eq(w['radios'][0]['encryptions'], ['psk2', 'sae-mixed', 'sae', 'none'], 'WPA3 offered')
    refused('wifi', {'radios': [{'id': 'radio0', 'ssid': 'x' * 33}]}, 'Wi-Fi 名稱')
    eq((good('wifi')['pending'] or {}).get('id') is None, True, 'a refused change leaves nothing waiting')
    refused('wifi', {'radios': [{'id': 'radio0', 'key': 'short'}]}, 'Wi-Fi 密碼')
    refused('wifi', {'radios': [{'id': 'radio9', 'ssid': 'x'}]}, '頻段')
    eq(uci('wireless.default_radio0.ssid'), 'Old home', 'nothing changed by refused calls')
    new = [{'id': i, 'ssid': '新屋企 $(reboot)', 'key': "p'a\"ss $word", 'encryption': 'sae-mixed', 'hidden': True, 'channel': 'auto', 'country': 'HK'} for i in ('radio0', 'radio1')]
    p = good('wifi', {'radios': new})['pending']
    refused('wifi', {'radios': new}, '未確認', 409)
    eq(api('confirm', {'id': p['id']})[0], 425, 'too early to confirm')
    eq((uci('wireless.default_radio1.ssid'), uci('wireless.default_radio1.key'), uci('wireless.default_radio1.encryption'), uci('wireless.radio1.channel')),
       ('新屋企 $(reboot)', "p'a\"ss $word", 'sae-mixed', 'auto'), 'written')
    time.sleep(8)
    good('confirm', {'id': p['id']})
    eq(good('wifi')['pending'], None, 'confirmed')
    assert 'wifi reload' in rt('cat /tmp/wifi.log')
    # Each band on its own: name, channel and width.
    p = good('wifi', {'radios': [{'id': 'radio1', 'ssid': 'Only 5G', 'channel': '44', 'htmode': 'HE40'}]})['pending']
    eq((uci('wireless.default_radio0.ssid'), uci('wireless.default_radio1.ssid'), uci('wireless.radio0.channel'), uci('wireless.radio1.channel'), uci('wireless.radio1.htmode')),
       ('新屋企 $(reboot)', 'Only 5G', 'auto', '44', 'HE40'), 'one band')
    time.sleep(8)
    good('confirm', {'id': p['id']})
    # Not confirmed: the old settings come back.
    p = good('wifi', {'radios': [{'id': 'radio0', 'ssid': 'Lost'}]})['pending']
    eq(uci('wireless.default_radio0.ssid'), 'Lost', 'changed')
    rt("sed -i 's/\"deadline\": [0-9]*/\"deadline\": 1000/' /etc/vpnhub-client/pending/meta.json; ucode /usr/share/vpnhub-client/router.uc tick")
    eq(uci('wireless.default_radio0.ssid'), '新屋企 $(reboot)', 'rolled back')
    eq(api('confirm', {'id': p['id']})[0], 410, 'too late to confirm')
    assert '已還原' in good('notices')['notices'][0]['title']


@test
def guest():
    refused('guest', {'enabled': True, 'ssid': 'Guest', 'key': '123'}, 'Wi-Fi 密碼')
    good('guest', {'enabled': True, 'ssid': 'Guest', 'key': 'guest-pass', 'mode': 'direct'})
    eq((uci('wireless.vpnhub_guest_radio1.ssid'), uci('wireless.vpnhub_guest_radio1.isolate'), uci('network.vpnhub_guest.ipaddr')), ('Guest', '1', '192.168.77.1'), 'written')
    g = good('wifi')
    eq((g['guest']['enabled'], len(g['radios'])), (True, 2), 'shown, and not as a main network')
    time.sleep(3)
    rules = rt('fw4 print 2>/dev/null')
    assert re.search(r'chain input_vhguest \{\s*include "/usr/share/vpnhub-client/guest.nft"', rules) or 'guest.nft' in rules, 'guest include'
    assert 'fw4 check' and rt('fw4 check 2>&1'), 'rules load'
    good('guest', {'enabled': False})
    eq((uci('wireless.vpnhub_guest_radio1.ssid'), uci('network.vpnhub_guest'), uci('firewall.vpnhub_guest_zone')), ('', '', ''), 'removed')
    eq(good('wifi')['guest']['ssid'], 'Guest', 'remembered for next time')


@test
def rules():
    profile = {
        'outbounds': [{'type': 'selector', 'tag': 'proxy', 'outbounds': ['direct']}, {'type': 'direct', 'tag': 'direct'}],
        'route': {'rules': [{'action': 'sniff'}, {'protocol': 'dns', 'action': 'hijack-dns'}, {'ip_is_private': True, 'outbound': 'direct'}], 'final': 'proxy'}}
    sh('docker', 'exec', '-i', RT, 'sh', '-c', 'mkdir -p /etc/vpnhub-client; cat > /tmp/p.json', inp=json.dumps(profile).encode())

    def compose():
        rt('ucode /usr/share/vpnhub-client/compose.uc /tmp/p.json /tmp/o.json')
        if os.environ.get('SING_BOX'):
            rt('sing-box check -c /tmp/o.json')
        r = json.loads(rt('cat /tmp/o.json'))['route']['rules']
        eq((r[0]['inbound'], r[0]['outbound']), (['around'], 'direct'), 'the router itself around the VPN')
        return r[1:]
    n = len(compose())
    s = good('services', {'id': 'netflix', 'target': 'direct'})['services'][0]
    eq((s['id'], s['target']), ('netflix', 'direct'), 'service set')
    good('services', {'id': 'telegram', 'target': 'proxy'})
    r = compose()
    eq((r[3]['outbound'], 'nflxvideo.net' in r[3]['domain_suffix']), ('direct', True), 'Netflix direct')
    eq((r[4]['outbound'], r[5]['ip_cidr'][0]), ('proxy', '91.108.4.0/22'), 'Telegram by address too')
    refused('services', {'id': 'nope', 'target': 'direct'}, '找不到')
    for i in ('netflix', 'telegram'):
        good('services', {'id': i, 'target': 'none'})
    eq(len(compose()), n, 'services cleared')
    # New devices: those seen so far keep their way out.
    good('default_mode', {'mode': 'direct'})
    r = compose()[3]
    eq((r['type'], r['outbound'], r['rules'][0], r['rules'][1]['invert'], pc_mac() in r['rules'][1]['source_mac_address']),
       ('logical', 'direct', {'source_ip_cidr': ['192.168.1.1/24']}, True, True), 'default for new devices')
    d = good('lan')
    eq((d['default_mode'], d['devices'][0]['mode']), ('direct', 'split'), 'the PC is not new')
    good('default_mode', {'mode': 'split'})
    # Guests never reach private addresses through sing-box.
    good('guest', {'enabled': True, 'ssid': 'Guest', 'key': 'guest-pass', 'mode': 'vpn'})
    r = compose()
    eq((r[2].get('action'), r[2]['source_ip_cidr'], r[3].get('ip_is_private')), ('reject', ['192.168.77.0/24'], True), 'guest wall')
    good('guest', {'enabled': False})


@test
def ddns_and_notices():
    refused('notices', {'service': 'bark', 'target': 'a b'}, '格式')
    refused('notices', {'service': 'telegram', 'target': '123:abc', 'chat': 'me'}, 'Chat ID')
    j = good('notices', {'service': 'bark', 'target': 'https://api.day.app/AbCdEf123456/', 'kinds': ['wan', 'device']})
    eq((j['push']['service'], j['push']['set'], j['push']['kinds']), ('bark', True, ['wan', 'device']), 'push set')
    eq(uci('vpnhub_client.notify.target'), 'AbCdEf123456', 'key taken from the address')
    assert 'AbCdEf' not in json.dumps(j), 'the key is not given back'
    good('notices', {'service': ''})
    d = good('ddns', {'provider': 'duckdns', 'domain': 'x.duckdns.org', 'token': 'secret-token', 'enabled': False})
    eq((d['domain'], d['has_token'], d['enabled'], 'secret-token' in json.dumps(d)), ('x.duckdns.org', True, False, False), 'ddns')
    good('ddns', {'domain': 'y.duckdns.org', 'token': ''})
    eq(uci('vpnhub_client.ddns.token'), 'secret-token', 'an empty box keeps the token')
    # A device never seen before, and the internet going away.
    good('notices', {'clear': True})
    rt('ucode /usr/share/vpnhub-client/router.uc tick; echo "1 02:00:00:00:00:99 192.168.1.77 new-phone *" >> /tmp/dhcp.leases; ucode /usr/share/vpnhub-client/router.uc tick')
    n = good('notices')['notices']
    eq((len(n), n[0]['title'], 'new-phone' in n[0]['text']), (1, '有新裝置連入', True), 'new device')
    rt("ifdown wan; sleep 1; ucode /usr/share/vpnhub-client/router.uc tick; sed -i 's/\"wan_off\": [0-9]*/\"wan_off\": 1000/' /tmp/vpnhub-client/tick.json; ucode /usr/share/vpnhub-client/router.uc tick")
    eq(good('notices')['notices'][0]['title'], '寬頻斷線', 'WAN down')
    j = good('diagnose', {})
    wait(lambda: good('diagnose')['state'] == 'done', 30, 'diagnosis')
    v = good('diagnose')
    eq((v['verdict']['code'], v['verdict']['fixes'][0], v['steps'][0]['ok']), ('wan', 'wan', False), 'diagnosis without WAN')
    good('fix', {'what': 'wan'})
    wait(online, 20, 'WAN back after the fix')
    rt('ucode /usr/share/vpnhub-client/router.uc tick')
    eq(good('notices')['notices'][0]['title'], '寬頻已恢復', 'WAN up')


ALIDNS = r"""
import hashlib, hmac, http.server, json, sys, urllib.parse as U
# A stand-in for Alibaba Cloud DNS with the domain example.com.cn, which
# checks the signature. /move changes the records behind the router's back.
recs, last = {}, [0]
class H(http.server.BaseHTTPRequestHandler):
    log_message = lambda *a: None
    def out(self, code, v):
        b = v.encode() if isinstance(v, str) else json.dumps(v).encode()
        self.send_response(code); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        if self.path == '/move':
            for r in recs.values(): r['Value'] = '203.0.113.50'
        self.out(200, recs)
    def do_POST(self):
        h, q = self.headers, self.path.split('?', 1)[1]
        names = 'host;x-acs-action;x-acs-content-sha256;x-acs-date;x-acs-signature-nonce;x-acs-version'
        none = hashlib.sha256(b'').hexdigest()
        canon = 'POST\n/\n' + '&'.join(sorted(q.split('&'))) + '\n' + ''.join(f'{n}:{h[n]}\n' for n in names.split(';')) + f'\n{names}\n{none}'
        text = 'ACS3-HMAC-SHA256\n' + hashlib.sha256(canon.encode()).hexdigest()
        sig = hmac.new(b'aB3-secret/+9', text.encode(), 'sha256').hexdigest()
        if h['Authorization'] != f'ACS3-HMAC-SHA256 Credential=LTAItest,SignedHeaders={names},Signature={sig}':
            return self.out(400, {'Code': 'SignatureDoesNotMatch', 'Message': 'x'})
        q = dict(U.parse_qsl(q, strict_parsing=True)); act = h['x-acs-action']
        if q.get('DomainName', 'example.com.cn') != 'example.com.cn':
            return self.out(400, {'Code': 'InvalidDomainName.NoExist', 'Message': 'x'})
        if act == 'DescribeSubDomainRecords':
            return self.out(200, {'DomainRecords': {'Record': [r for r in recs.values() if r['RR'] + '.example.com.cn' == q['SubDomain'] and r['Type'] == q['Type']]}})
        if act == 'AddDomainRecord':
            last[0] += 1; recs[str(last[0])] = {**q, 'RecordId': str(last[0]), 'Line': 'default', 'TTL': 1200}
        if act == 'UpdateDomainRecord':
            recs[q['RecordId']].update(q)
        self.out(200, {'RecordId': '1'})
http.server.ThreadingHTTPServer(('0.0.0.0', 8053), H).serve_forever()
"""


@test
def ddns_aliyun():
    srv = subprocess.Popen(['nsenter', '-t', pid(WAN), '-n', 'python3', '-c', ALIDNS])
    try:
        at = 'http://203.0.113.9:8053'
        wait(lambda: web(RT, at)[0] == 200, 10, 'the stand-in')
        recs = lambda path='/': json.loads(web(RT, at + path)[1])
        run = lambda: rt(f'VPNHUB_ALIYUN_API={at} vpnhub-client ddns update force 2>&1', check=False)
        refused_now = good('ddns', {'provider': 'aliyun', 'domain': 'home.vpn.example.com.cn', 'username': 'LTAItest', 'password': 'wrong', 'enabled': False})
        eq((refused_now['provider'], refused_now['has_password'], 'wrong' in json.dumps(refused_now)), ('aliyun', True, False), 'saved')
        rt('uci set vpnhub_client.ddns.enabled=1; uci commit vpnhub_client')
        assert 'AccessKey Secret 不對' in run(), 'a wrong secret'
        rt("uci set vpnhub_client.ddns.password='aB3-secret/+9'; uci commit vpnhub_client")
        out = run()
        assert '203.0.113.2 已更新' in out, 'added: ' + out
        r = recs()['1']
        eq((r['RR'], r['Type'], r['Value']), ('home.vpn', 'A', '203.0.113.2'), 'the record')
        run()
        recs('/move')
        run()
        eq([(r['Value'], r['Line'], r['TTL']) for r in recs().values()], [('203.0.113.2', 'default', '1200')], 'one record, its TTL kept')
        rt('uci set vpnhub_client.ddns.domain=example.org; uci commit vpnhub_client')
        assert '找不到 example.org' in run(), 'a domain of someone else'
    finally:
        srv.kill()
        rt('uci set vpnhub_client.ddns.enabled=0; uci commit vpnhub_client')


@test
def backup_and_restore():
    good('ports', {'kind': 'forward', 'name': 'cam', 'proto': 'tcp', 'port': '9100', 'ip': '192.168.1.50'})
    rt(f'vpnhub-client device {pc_mac()} global "My PC"', check=False)
    good('services', {'id': 'netflix', 'target': 'direct'})
    b = good('backup')
    eq([w['band'] for w in b['wifi']], ['2g', '5g'], 'Wi-Fi in the backup')
    assert 'router_id' not in b['client']['main']
    rid = uci('vpnhub_client.main.router_id')
    good('ports', {'delete': good('ports')['ports'][0]['id']})
    good('services', {'id': 'netflix', 'target': 'none'})
    rt(f'vpnhub-client device {pc_mac()} direct Other; uci set wireless.default_radio0.ssid=Changed; uci commit wireless', check=False)
    refused('restore', {'backup': {'x': 1}}, '不是路由器備份')
    r = good('restore', {'backup': b})
    eq((good('ports')['ports'][0]['name'], uci('wireless.default_radio0.ssid'), uci('vpnhub_client.main.router_id'), r['skipped_ports']), ('cam', b['wifi'][0]['ssid'], rid, 0), 'restored')
    d = [x for x in good('lan')['devices'] if x['mac'] == pc_mac()][0]
    eq((d['mode'], d['name']), ('global', 'My PC'), 'device restored')
    time.sleep(8)
    good('confirm', {'id': r['pending']['id']})
    good('ports', {'delete': good('ports')['ports'][0]['id']})


@test
def lan_and_dhcp():
    """The router's own address, what DHCP gives out, fixed addresses."""
    rt('uci set dhcp.lan.dhcpv4=server; uci commit dhcp')
    j = good('lan_net')
    eq((j['ip'], j['netmask'], j['dhcp']['enabled'], j['dhcp']['start'], j['dhcp']['end'], j['dhcp']['lease']),
       ('192.168.1.1', '255.255.255.0', True, '192.168.1.100', '192.168.1.249', 720), 'as it comes')
    refused('lan_net', {'ip': '8.8.8.8'}, '內網 IP 要用')
    refused('lan_net', {'ip': '192.168.5.0'}, '不可以給路由器用')
    refused('lan_net', {'ip': '192.168.5.1', 'netmask': '255.0.255.0'}, '子網掩碼')
    refused('lan_net', {'dhcp': {'start': '192.168.2.10'}}, 'DHCP 地址範圍')
    refused('lan_net', {'dhcp': {'start': '192.168.1.90', 'end': '192.168.1.20'}}, '開始地址')
    refused('lan_net', {'dhcp': {'gateway': '192.168.9.9'}}, '閘道')

    def lease():
        return sh('docker', 'exec', PC, 'sh', '-c', 'udhcpc -i eth0 -n -q -f -t 4 -T 1 -s /bin/true 2>&1', check=False)
    good('lan_net', {'dhcp': {'start': '192.168.1.20', 'end': '192.168.1.30', 'lease': 60, 'dns': ['9.9.9.9', '1.1.1.1'], 'gateway': '192.168.1.2'}})
    j = good('lan_net')['dhcp']
    eq((j['start'], j['end'], j['lease'], j['dns'], j['gateway']), ('192.168.1.20', '192.168.1.30', 60, ['9.9.9.9', '1.1.1.1'], '192.168.1.2'), 'DHCP')
    eq((uci('dhcp.lan.start'), uci('dhcp.lan.limit'), uci('dhcp.lan.leasetime')), ('20', '11', '1h'), 'DHCP')
    mac = pc_mac()
    good('device_net', {'mac': mac, 'fixed_ip': '192.168.1.50'})
    eq([(h['mac'], h['ip']) for h in good('lan_net')['hosts']], [(mac, '192.168.1.50')], 'fixed addresses')
    good('lan_net', {'dhcp': {'gateway': '', 'dns': ''}})
    eq((good('lan_net')['dhcp']['dns'], uci('dhcp.lan.dhcp_option')), ([], ''), 'back to the router itself')
    good('lan_net', {'dhcp': {'enabled': False}})
    eq((uci('dhcp.lan.ignore'), good('lan_net')['dhcp']['enabled'], uci('dhcp.lan.start')), ('1', False, '20'), 'DHCP off')
    good('lan_net', {'dhcp': {'enabled': True}})

    # Another address: what points into the LAN goes along, and the first
    # request that finds the router there keeps it.
    good('ports', {'kind': 'forward', 'name': 'web', 'port': '8090', 'proto': 'tcp', 'ip': '192.168.1.50', 'to_port': '8080'})
    refused('lan_net', {'ip': '203.0.113.77'}, '內網 IP 要用')
    r = good('lan_net', {'ip': '10.20.0.1'})
    eq((r['ip'], r['pending']['seconds']), ('10.20.0.1', 300), 'to be confirmed')
    new = 'https://10.20.0.1'
    try:
        wait(lambda: '10.20.0.1/24' in rt('ip -4 -o addr'), 20, 'the new address')
        ns(PC, 'ip', 'addr', 'add', '10.20.0.50/24', 'dev', 'eth0')
        ns(PC, 'ip', 'route', 'replace', 'default', 'via', '10.20.0.1')
        wait(lambda: api('confirm', {'id': r['pending']['id']}, base=new)[0] == 200, 40, 'the change to be kept')
        j = good('lan_net', base=new)
        eq((j['ip'], j['dhcp']['start'], j['dhcp']['end'], j['hosts'][0]['ip'], j['pending']), ('10.20.0.1', '10.20.0.20', '10.20.0.30', '10.20.0.50', None), 'moved')
        eq(web(WAN, 'http://203.0.113.2:8090/')[1].strip(), 'home-pc', 'the forward moved')
        wait(lambda: uci('dhcp.@dnsmasq[0].address') == '/vpnhub-router.internal/10.20.0.1', 20, 'its name')
        wait(lambda: 'dhcp-range=set:lan,10.20.0.20,10.20.0.30' in rt('cat /var/etc/dnsmasq.conf*'), 20, 'the DHCP range on the new network')
        wait(lambda: '10.20.0.50' in lease(), 20, 'DHCP on the new network')
    finally:
        r = good('lan_net', {'ip': '192.168.1.1'}, base=new)
        wait(lambda: '192.168.1.1/24' in rt('ip -4 -o addr'), 20, 'the old address')
        ns(PC, 'ip', 'addr', 'del', '10.20.0.50/24', 'dev', 'eth0', check=False)
        ns(PC, 'ip', 'addr', 'replace', '192.168.1.50/24', 'dev', 'eth0')
        ns(PC, 'ip', 'route', 'replace', 'default', 'via', '192.168.1.1')
    time.sleep(9)
    good('system')
    eq(rt('ls /etc/vpnhub-client/pending 2>/dev/null', check=False), '', 'kept without being asked to')
    eq(good('confirm', {'id': r['pending']['id']}), {'ok': True}, 'kept already')

    # Nobody finds it there: back.
    r = good('lan_net', {'ip': '10.30.0.1'})
    wait(lambda: '10.30.0.1/24' in rt('ip -4 -o addr'), 20, 'the new address')
    rt(f'ucode /usr/share/vpnhub-client/router.uc rollback {r["pending"]["id"]}')
    wait(lambda: '192.168.1.1/24' in rt('ip -4 -o addr'), 20, 'the old address')
    eq((good('lan_net')['ip'], good('lan_net')['hosts'][0]['ip']), ('192.168.1.1', '192.168.1.50'), 'as before')
    good('ports', {'delete': [p for p in good('ports')['ports'] if p['managed']][0]['id']})
    good('device_net', {'mac': mac, 'fixed_ip': ''})


@test
def dmz_routes_and_upnp():
    refused('dmz', {'enabled': True, 'ip': '192.168.1.1'}, '裝置 IP')
    good('dmz', {'enabled': True, 'ip': '192.168.1.50'})
    eq(good('dmz'), {'enabled': True, 'ip': '192.168.1.50'}, 'DMZ')
    eq(web(WAN, 'http://203.0.113.2:8080/')[1].strip(), 'home-pc', 'the DMZ')
    # A forward added later still comes first.
    good('ports', {'kind': 'forward', 'name': 'web', 'port': '9000', 'proto': 'tcp', 'ip': '192.168.1.50', 'to_port': '8080'})
    eq(web(WAN, 'http://203.0.113.2:9000/')[1].strip(), 'home-pc', 'a forward beside it')
    j = good('ports')
    eq(([p['name'] for p in j['ports'] if p['managed']], j['dmz']['enabled'], all('DMZ' not in p['name'] for p in j['ports'])), (['web'], True, True), 'the list')
    good('dmz', {'enabled': False})
    eq(web(WAN, 'http://203.0.113.2:8080/', timeout=3)[0], 0, 'no DMZ')
    good('ports', {'delete': [p for p in j['ports'] if p['managed']][0]['id']})

    # A network behind another device of the LAN.
    refused('routes', {'target': 'x', 'gateway': '192.168.1.50'}, '目的網絡')
    refused('routes', {'target': '10.50.0.0/24', 'gateway': '172.31.9.9'}, '閘道')
    refused('routes', {'target': '10.50.0.0/24', 'gateway': '192.168.1.1'}, '路由器自己')
    ns(PC, 'ip', 'addr', 'add', '10.50.0.7/32', 'dev', 'lo')
    j = good('routes', {'target': '10.50.0.9/255.255.255.0', 'gateway': '192.168.1.50'})
    eq([(r['target'], r['gateway'], r['via']) for r in j['routes']], [('10.50.0.0/24', '192.168.1.50', 'lan')], 'the route')
    refused('routes', {'target': '10.50.0.0/24', 'gateway': '192.168.1.50'}, '已經有')
    eq(rt('uclient-fetch -q -T 5 -O - http://10.50.0.7:8080/ || wget -q -T 5 -O - http://10.50.0.7:8080/').strip(), 'home-pc', 'by the route')
    assert any(t['target'] == '10.50.0.0/24' for t in good('routes')['table'])
    good('routes', {'delete': j['routes'][0]['id']})
    eq(good('routes')['routes'], [], 'no route')
    ns(PC, 'ip', 'addr', 'del', '10.50.0.7/32', 'dev', 'lo')

    # UPnP: a package that is not there to begin with.
    eq((good('upnp')['installed'], good('upnp')['enabled']), (False, False), 'no UPnP')
    rt("""printf '#!/bin/sh\necho "$1" >> /tmp/upnp.log\n' > /etc/init.d/miniupnpd; chmod 755 /etc/init.d/miniupnpd
printf 'config upnpd config\n\toption enabled 0\n\toption upnp_lease_file /tmp/upnp.leases\n' > /etc/config/upnpd
echo 'UDP:3074:192.168.1.50:3074:0:Xbox live' > /tmp/upnp.leases""")
    j = good('upnp', {'enabled': True})
    eq((j['enabled'], j['ports']), (True, [{'proto': 'udp', 'port': 3074, 'ip': '192.168.1.50', 'to_port': 3074, 'name': 'Xbox live'}]), 'UPnP')
    good('upnp', {'enabled': False})
    eq(rt('cat /tmp/upnp.log').split(), ['enable', 'restart', 'stop', 'disable'], 'the service')
    rt('rm -f /etc/init.d/miniupnpd /etc/config/upnpd /tmp/upnp.*')


@test
def time_lights_and_log():
    j = good('sys', {'zone': 'Asia/Hong_Kong', 'name': 'Home-Router'})
    eq((j['zone'], j['name'], uci('system.@system[0].timezone')), ('Asia/Hong Kong', 'Home-Router', 'HKT-8'), 'time zone')
    hk = time.strftime('%Y-%m-%d %H:%M', time.gmtime(time.time() + 8 * 3600))
    eq(j['time'][:13], hk[:13], 'the time there')
    refused('sys', {'zone': 'Mars/Base'}, '時區')
    refused('sys', {'name': '家'}, '路由器名稱')
    refused('sys', {'reboot': {'enabled': True, 'time': '04:30', 'days': []}}, '最少選一日')
    rt('rm -f /tmp/reboots')
    good('sys', {'reboot': {'enabled': True, 'time': '04:30', 'days': [0, 1, 2, 3, 4, 5, 6]}})
    rt('ucode /usr/share/vpnhub-client/router.uc tick')
    now = rt('date +%H:%M').strip()
    if now != '04:30':
        eq(rt('cat /tmp/reboots 2>/dev/null', check=False), '', 'not yet')
    if float(rt('cut -d. -f1 /proc/uptime')) > 600:
        good('sys', {'reboot': {'enabled': True, 'time': rt('date +%H:%M').strip(), 'days': [0, 1, 2, 3, 4, 5, 6]}})
        rt('ucode /usr/share/vpnhub-client/router.uc tick')
        eq(rt('wc -l < /tmp/reboots').strip(), '1', 'at its time')
    j = good('sys', {'reboot': {'enabled': False, 'time': '04:30', 'days': [1]}})
    eq(j['reboot'], {'enabled': False, 'days': [1], 'time': '04:30'}, 'off again')

    # The lights, on files in place of the kernel's.
    rt("""mkdir -p /tmp/leds/power /tmp/leds/wan; echo 'none [default-on] timer' > /tmp/leds/power/trigger; echo 1 > /tmp/leds/power/brightness
echo '[none] netdev' > /tmp/leds/wan/trigger; echo 1 > /tmp/leds/wan/brightness""")
    leds = lambda on: rt(f"""echo '{{"leds":{on}}}' | VPNHUB_LEDS=/tmp/leds ucode /usr/share/vpnhub-client/router.uc sys POST; echo; for f in /tmp/leds/*/trigger /tmp/leds/*/brightness; do echo $(cat $f); done""").split()[-4:]
    eq(leds('false'), ['none', 'none', '0', '0'], 'lights out')
    eq(uci('vpnhub_client.main.leds_off'), '1', 'kept')
    eq(leds('true'), ['default-on', 'none', '0', '1'], 'as they were')
    if rt('pidof logd', check=False).strip():  # not in every lab image
        rt('logger -t lab hello-log')
        assert any('hello-log' in l for l in good('log')['lines'][:20])
    good('sys', {'zone': 'UTC', 'name': 'OpenWrt'})


@test
def import_goes_back():
    refused('import', {'link': 'hello'}, '連結無效')
    rt("uci set vpnhub_client.main.sub_url=https://old.example/s/TOKEN; uci commit vpnhub_client")
    good('import', {'link': 'http://203.0.113.9/s/NOPE'})
    wait(lambda: good('import')['state'] != 'running', 40, 'import')
    j = good('import')
    eq((j['state'], '已還原舊訂閱' in j['error'], uci('vpnhub_client.main.sub_url')), ('failed', True, 'https://old.example/s/TOKEN'), 'import')


@test
def first_setup():
    global token
    eq(api('setup_claim', {}, tok='')[0], 409, 'no free pairing outside the setup')
    refused('reset', {'password': 'wrong'}, 'wrong password', 403)
    j = good('reset', {'password': PASSWORD})
    assert re.fullmatch(r'VPN-HUB-Setup-[0-9A-F]{4}', j['ssid']) and re.fullmatch('[0-9]{8}', j['key']), j
    wait(lambda: rt('cat /tmp/reboots', check=False) != '', 10, 'the restart')
    eq((uci('vpnhub_client.main.sub_url'), uci('wireless.default_radio0.ssid'), uci('wireless.default_radio0.key'), uci('wireless.default_radio0.encryption')),
       ('', j['ssid'], j['key'], 'psk2'), 'reset')
    assert rt('ls /usr/bin/vpnhub-client /etc/init.d/vpnhub-client'), 'packages stay'
    rt('/etc/init.d/vpnhub-router restart; sleep 2')
    eq(api('system')[0], 401, 'old pairing gone')

    # What a phone joining the setup Wi-Fi sees.
    ip = ns(PC, 'python3', '-c', DNS_QUERY).strip()
    eq(ip, '192.168.1.1', 'every name leads to the router')
    to = lambda host: ('--resolve', f'{host}:80:192.168.1.1')
    st, body = web(PC, 'http://captive.apple.com/hotspot-detect.html', *to('captive.apple.com'))
    eq((st, 'Success' in body), (302, False), 'iPhone probe')
    eq(web(PC, 'http://connectivitycheck.gstatic.com/generate_204', *to('connectivitycheck.gstatic.com'))[0], 302, 'Android probe')
    st, body = web(PC, 'http://captive.apple.com/hotspot-detect.html', '-L', *to('captive.apple.com'))
    assert st == 200 and 'VPN-HUB' in body and 'App' in body, (st, body[:200])
    eq(web(PC, 'http://198.51.100.7/')[0] in (200, 302), True, 'pages by address are caught too')
    assert 'internet' not in web(PC, 'http://198.51.100.7/', '-L')[1]

    base = 'http://192.168.1.1'
    h = good('hello', tok='', base=base)
    eq(h['setup'], True, 'hello says so')
    s = good('setup', tok='', base=base)
    eq((s['scope'], s['wan']['up'], s['wifi'], s['password_set'], s['configured']), ('all', True, True, False, False), 'setup state')
    code = good('setup_code', {}, tok='', base=base)['url']
    assert code.startswith('vpnhub://router?h=192.168.1.1&'), code
    token = good('pair', {'code': re.search(r'&c=([0-9a-f]+)', code)[1], 'device': 'app'}, tok='', base=base)['token']

    # Told that it is online: the phone stops showing the page.
    good('setup_release', {}, tok='', base=base)
    st, body = web(PC, 'http://captive.apple.com/hotspot-detect.html', *to('captive.apple.com'))
    eq((st, 'Success' in body), (200, True), 'released')
    eq(web(PC, 'http://connectivitycheck.gstatic.com/generate_204', *to('connectivitycheck.gstatic.com'))[0], 204, 'Android released')

    eq(api('setup_wan', {'proto': 'pppoe', 'username': ''}, tok='')[1]['error'], '請填寫寬頻用戶名和密碼', 'PPPoE')
    good('setup_wan', {'proto': 'static', 'ipaddr': '203.0.113.2', 'netmask': '255.255.255.0', 'gateway': '203.0.113.9'}, tok='')
    refused('setup_finish', {'ssid': 'Home', 'key': '123', 'password': 'abcdef'}, 'Wi-Fi 密碼')
    refused('setup_finish', {'ssid': 'Home', 'key': 'home-pass-1'}, '請設定路由器密碼')
    refused('setup_finish', {'ssid': 'Home', 'key': 'home-pass-1', 'password': 'abcdef', 'link': 'nope'}, '連結無效')
    eq([(r['id'], r['band'], 'none' in r['encryptions'], len(r['channels']) > 2) for r in s['radios']], [('radio0', '2g', False, True), ('radio1', '5g', False, True)], 'bands to set up')
    done = {'ssid': 'Home', 'key': 'home-pass-1', 'password': "new 'pass", 'default_mode': 'global', 'tz_offset': 480}
    refused('setup_finish', {**done, 'radios': [{'id': 'radio0', 'enabled': False}, {'id': 'radio1', 'enabled': False}]}, '最少開啟一個')
    refused('setup_finish', {**done, 'radios': [{'id': 'radio1', 'channel': '36; reboot'}]}, '頻道無效')
    refused('setup_finish', {**done, 'radios': [{'id': 'radio1', 'ssid': 'Home 5G', 'key': 'short'}]}, 'Wi-Fi 密碼')
    good('setup_finish', {**done, 'radios': [{'id': 'radio0', 'channel': '6', 'htmode': 'HE20'},
                                             {'id': 'radio1', 'ssid': 'Home 5G', 'key': 'other-pass-5', 'channel': '44', 'htmode': 'HE80'}]})
    wait(lambda: uci('wireless.default_radio1.ssid') == 'Home 5G' and good('setup')['setup'] is False, 20, 'setup to end')
    wait(online, 10, 'internet after the setup')
    eq([uci('wireless.' + k) for k in ('default_radio0.ssid', 'default_radio0.key', 'radio0.channel', 'radio0.htmode', 'default_radio1.key', 'radio1.channel', 'radio1.htmode')],
       ['Home', 'home-pass-1', '6', 'HE20', 'other-pass-5', '44', 'HE80'], 'each band as chosen')
    eq(uci('vpnhub_client.main.default_mode'), 'global', 'settings saved')
    eq(api('pair', {'password': "new 'pass", 'device': 'x'}, tok='')[0], 200, 'the new password works')
    eq(api('setup_claim', {}, tok='')[0], 409, 'closed again')
    good('system')


@test
def setup_from_terminal():
    ask = lambda answers: sh('docker', 'exec', '-i', RT, 'vpnhub-client', 'setup', check=False, inp=answers.encode())
    out = ask('no\n')
    assert '要重設網絡設定嗎' in out and '是否要繼續' not in out and '沒有更改網絡設定' in out, out
    out = ask('yes\nno\n')
    assert '是否要繼續' in out and '已取消' in out, out
    eq(rt('ls /etc/vpnhub-client/setup', check=False), '', 'nothing entered')
    rt('rm -f /tmp/reboots; uci set vpnhub_client.main.sub_url=https://keep.example/s/T; uci commit vpnhub_client')
    out = ask('Yes\nyes\n')
    m = re.search(r'名稱：(VPN-HUB-Setup-\w+)\n\s*密碼：([0-9]{8})', out)
    assert m, out
    eq((uci('wireless.default_radio0.ssid'), uci('vpnhub_client.main.sub_url')), (m[1], 'https://keep.example/s/T'), 'Wi-Fi open, subscription kept')
    wait(lambda: rt('ls /tmp/reboots', check=False) != '', 10, 'the restart')
    assert m[2] in rt('vpnhub-client setup status')
    rt('vpnhub-client setup cancel')
    eq((uci('wireless.default_radio0.ssid'), rt('ls /etc/vpnhub-client/setup', check=False)), ('Home', ''), 'cancelled: old network back')


DNS_QUERY = '''
import socket, struct
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
q = struct.pack(">6H", 7, 256, 1, 0, 0, 0) + b"".join(bytes([len(p)]) + p for p in b"captive.apple.com".split(b".")) + b"\\0" + struct.pack(">2H", 1, 1)
s.sendto(q, ("8.8.8.8", 53)); d = s.recv(512); print(".".join(map(str, d[-4:])))
'''


SITE = 'https://198.51.100.7:8443/'


def hub(cmd, check=True):
    return sh('docker', 'exec', WAN, 'sh', '-c', 'export VPNHUB_DIR=/tmp/hub; ' + cmd, check=check)


def vc(*a, check=True):
    return rt(f"VPNHUB_PROBE_URL={SITE} VPNHUB_PLAIN_URL=http://198.51.100.7/ VPNHUB_LOCAL_PROBES=http://198.51.100.7/ VPNHUB_REGION_LOOKUP=http://198.51.100.7/trace "
              f"VPNHUB_SURFSHARK_API=http://198.51.100.7 vpnhub-client {' '.join(a)}", check=check)


def current():
    return json.loads(vc('status --json'))['current']


def surf():
    return web(PC, 'http://198.51.100.7/')[1].strip() == 'internet'


def start_hub():
    """A real hub on the internet side; its link for this router. The hub's
    own panel is the site Reality borrows its handshake from, and what the
    lines are tested with."""
    if hub('ls /tmp/hub/control.sock', check=False).strip():
        return hub('cat /tmp/hub.link').strip()
    for v, name in (('VPNHUB', 'vpnhub'), ('SING_BOX', 'sing-box')):
        sh('docker', 'cp', '-L', os.environ[v], f'{WAN}:/usr/bin/{name}')
    hub('vpnhub init --dir /tmp/hub --host 198.51.100.7 --admin-pass hub-password --firewall nft >/dev/null')
    c = json.loads(hub('cat /tmp/hub/config.json'))
    c['protocols']['vless_reality'].update(handshake_server='198.51.100.7', handshake_port=8443)
    c['client']['urltest_url'] = SITE
    sh('docker', 'exec', '-i', WAN, 'sh', '-c', 'cat > /tmp/hub/config.json', inp=json.dumps(c).encode())
    sh('docker', 'exec', '-d', WAN, 'sh', '-c', 'cd /tmp; VPNHUB_DIR=/tmp/hub VPNHUB_RELEASES=http://198.51.100.7/releases exec vpnhub serve > /tmp/hub.log 2>&1')
    wait(lambda: hub('ls /tmp/hub/control.sock', check=False), 20, 'the hub')
    link = re.search(r'vpnhub://\S+', hub('vpnhub user add router')).group(0)
    hub(f"printf %s '{link}' > /tmp/hub.link")
    cert = ns(WAN, 'python3', '-c', 'import ssl; print(ssl.get_server_certificate(("198.51.100.7", 8443)))')
    sh('docker', 'exec', '-i', RT, 'sh', '-c', 'cat >> /etc/ssl/certs/ca-certificates.crt', inp=cert.encode())
    return link


@test
def lines():
    """The lines, against a real hub on the internet side (VPNHUB: a static
    vpnhub): how often they are tested, and what happens when one is cut."""
    if not (os.environ.get('VPNHUB') and os.environ.get('SING_BOX')):
        print('      skipped: needs VPNHUB and SING_BOX')
        return

    link = start_hub()
    rt('uci set vpnhub_client.main.bypass_cn=0; uci commit vpnhub_client')
    vc(f"import '{link}'")
    wait(lambda: current(), 20, 'the VPN to start')
    p = json.loads(rt('cat /tmp/vpnhub-client/run.json'))
    eq(('VLESS' in current(), p['outbounds'][0]['type'], p.get('endpoints')), (True, 'keep', []), 'starts on Reality, no tunnel')
    wait(surf, 15, 'the internet through the VPN')

    # A static route leads past the VPN.
    ns(PC, 'ip', 'addr', 'add', '10.50.0.7/32', 'dev', 'lo')
    j = good('routes', {'target': '10.50.0.0/24', 'gateway': '192.168.1.50'})
    wait(lambda: rt('wget -q -T 3 -O - http://10.50.0.7:8080/', check=False).strip() == 'home-pc', 20, 'a network behind a device')
    good('routes', {'delete': j['routes'][0]['id']})
    ns(PC, 'ip', 'addr', 'del', '10.50.0.7/32', 'dev', 'lo')
    time.sleep(2)
    wait(surf, 15, 'the internet through the VPN')
    p = json.loads(rt('cat /tmp/vpnhub-client/run.json'))

    # New connections to the hub's lines, by port.
    ns(WAN, 'nft', """table inet seen { set s { type inet_proto . inet_service; flags dynamic; counter; }
chain c { type filter hook prerouting priority -150; ip saddr 203.0.113.2 th dport != { 53, 80, 8443 } ct state new meta l4proto { tcp, udp } add @s { meta l4proto . th dport }
}
set cut { type inet_service; flags interval; }
chain x { type filter hook prerouting priority -140; th dport @cut drop
}
}""")

    def seen():
        j = json.loads(ns(WAN, 'nft', '-j', 'list', 'set', 'inet', 'seen', 's'))
        ns(WAN, 'nft', 'flush', 'set', 'inet', 'seen', 's')
        got = [e['elem']['val']['concat'] for x in j['nftables'] for e in x.get('set', {}).get('elem', [])]
        if os.environ.get("VERBOSE"): print("      seen", got)
        return sorted({port for _, port in got})
    vless = [o['server_port'] for o in p['outbounds'] if o['type'] == 'vless']
    due = lambda: rt('echo 0 > /tmp/vpnhub-client/next')
    due()
    core = rt('pidof sing-box')
    vc('check quiet')
    vc('check quiet')
    eq(rt('pidof sing-box'), core, 'a check does not restart the VPN')
    eq(seen(), vless[:1], 'only the line in use is tested')

    ns(WAN, 'nft', 'add', 'element', 'inet', 'seen', 'cut', '{ %s }' % ', '.join(map(str, vless)))
    t0 = time.time()
    wait(surf, 40, 'another line to take over')
    print(f'      back after {time.time() - t0:.1f}s on {current()}; tried {seen()}', flush=True)
    eq('Hysteria2' in current(), True, 'the next line')
    due()
    vc('check quiet')
    eq('Hysteria2' in current(), True, 'stays while Reality is cut')
    ns(WAN, 'nft', 'flush', 'set', 'inet', 'seen', 'cut')
    due()
    vc('check quiet')
    eq('VLESS' in current(), True, 'back once it answers')

    vc('check')
    st = json.loads(vc('status --json'))['state']
    eq({n['proto'] for n in st['nodes'] if not n['tested']}, {'wireguard', 'openvpn'}, 'tunnels are not started for a test')
    eq([n for n in st['nodes'] if n['tested'] and n['delay'] < 0], [], 'the others answer')
    wg = next(n['tag'] for n in st['nodes'] if n['proto'] == 'wireguard')
    vc(f"select '{wg}'")
    wait(lambda: current() == wg and surf(), 20, 'WireGuard once picked')
    vc('select smart')
    wait(lambda: 'VLESS' in current() and surf(), 20, 'smart again')
    eq(json.loads(rt('cat /tmp/vpnhub-client/run.json')).get('endpoints'), [], 'no tunnel left')


@test
def own_vpn():
    """A VPN added to the router itself: links, WireGuard, OpenVPN, a wrong
    key, Surfshark's list, and mainland rules only in mainland China."""
    if not (os.environ.get('VPNHUB') and os.environ.get('SING_BOX')):
        print('      skipped: needs VPNHUB and SING_BOX')
        return
    link = urllib.parse.parse_qs(urllib.parse.urlparse(start_hub()).query)['url'][0]
    sub = lambda f: web(WAN, f'{link}?format={f}')[1]

    def vpn(body, want='202'):
        if body:
            sh('docker', 'exec', '-i', RT, 'sh', '-c', 'cat > /tmp/body', inp=json.dumps(body).encode())
        st, _, text = vc('api', 'vpn', '"$(cat /tmp/body)"' if body else '').partition('\n')
        eq(st[:3], want, f'{str(body)[:60]} {text[:200]}')
        return json.loads(text)

    def tried():
        wait(lambda: good('import')['state'] != 'running', 90, 'the VPN to be tried')
        return good('import')
    vc('forget')
    rt('uci -q delete vpnhub_client.main.sub_url; uci set vpnhub_client.main.bypass_cn=1; uci commit vpnhub_client; rm -f /etc/vpnhub-client/region')
    eq(json.loads(vc('status --json'))['configured'], False, 'no VPN yet')
    eq(vpn(None, '200')['list'], [], 'no VPN yet')
    for text, why in (('vpnhub://import?url=x', 'VPN-HUB'), ('hello', '找不到'), ('[Interface]\nPrivateKey = x', '金鑰')):
        assert why in vpn({'add': {'text': text}}, '400')['error'], text
    assert '私鑰' in vpn({'add': {'kind': 'surfshark', 'text': 'abc'}}, '400')['error']

    # The hub's links, as from any other provider.
    vpn({'add': {'text': sub('v2ray'), 'name': 'My links'}})
    eq(tried(), {'state': 'done', 'error': ''}, 'links')
    st = json.loads(vc('status --json'))
    eq((st['configured'], st['source'], st['hub'], st['vpn']['kind'], st['state']['condition']), (True, 'own', 'My links', 'links', 'normal'), 'status')
    eq({n['proto'] for n in st['state']['nodes']} >= {'vless-reality', 'hysteria2', 'shadowsocks', 'vmess-ws'}, True, 'protocols')
    eq([n for n in st['state']['nodes'] if n['delay'] < 0], [], 'every line answers')
    wait(surf, 15, 'the internet through the links')
    mac = pc_mac()
    rt(f'vpnhub-client device {mac} direct; vpnhub-client domain add proxy example.com')
    r = json.loads(rt('cat /tmp/vpnhub-client/run.json'))['route']['rules']
    assert any(x.get('source_mac_address') == [mac] and x['outbound'] == 'direct' for x in r) and any('example.com' in x.get('domain_suffix', []) for x in r), r
    rt(f'vpnhub-client device {mac} split; vpnhub-client domain del proxy example.com')

    # Files.
    wg = web(WAN, link + '/wireguard.conf')[1]
    vpn({'add': {'text': wg, 'name': 'Home WG'}})
    eq(tried(), {'state': 'done', 'error': ''}, 'WireGuard')
    eq((current(), surf()), ('Home WG', True), 'WireGuard')
    ovpn = web(WAN, link + '/openvpn.ovpn')[1]
    eq('auth-user-pass' in ovpn, True, 'a file with a login')
    if 'auth-user-pass\n' in ovpn:
        eq(vpn({'add': {'text': ovpn}}, '400').get('need'), 'login', 'asks for the login')
    c = json.loads(hub('cat /tmp/hub/state.json'))['users'][0]
    vpn({'add': {'text': ovpn, 'name': 'Office', 'username': c['name'], 'password': c['password']}})
    eq(tried(), {'state': 'done', 'error': ''}, 'OpenVPN')
    eq((current(), surf()), ('Office', True), 'OpenVPN')

    # Someone else's key: back to the one before.
    key = re.search(r'PrivateKey = (\S+)', wg)[1]
    vpn({'add': {'text': wg.replace(key, 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='), 'name': 'Wrong'}})
    eq(json.loads(vc('status --json'))['trying'], True, 'not called connected while it is tried')
    j = tried()
    eq(json.loads(vc('status --json'))['trying'], False, 'tried')
    eq((j['state'], '已還原' in j['error']), ('failed', True), 'wrong key')
    wait(lambda: current() == 'Office' and surf(), 30, 'the VPN before')
    v = vpn(None, '200')
    eq([(x['name'], x['active'], bool(x['failed'])) for x in v['list']],
       [('My links', False, False), ('Home WG', False, False), ('Office', True, False), ('Wrong', False, True)], 'what is kept')
    eq(v['list'][3]['failed'] + '，已還原之前的 VPN', j['error'], 'and why')
    # The server still sends to the connection of the right key before it.
    assert '沒有回應這組金鑰' in j['error'], j
    vpn({'use': v['list'][3]['id']})
    eq(tried()['state'], 'failed', 'once more')
    eq([x['name'] for x in vpn(None, '200')['list'] if x['active']], ['Office'], 'the VPN before')

    # Surfshark: near this router, or the place picked.
    pub = re.search(r'PublicKey = (\S+)', wg)[1]
    places = [{'country': n, 'countryCode': c, 'location': n, 'connectionName': '203.0.113.9' if c == 'HK' else f'{c.lower()}.example', 'pubKey': pub, 'load': l, 'coordinates': {'latitude': 1, 'longitude': 2}}
              for n, c, l in (('Japan', 'JP', 9), ('Hong Kong', 'HK', 50), ('Norway', 'NO', 1))]
    sh('docker', 'exec', '-i', WAN, 'sh', '-c', 'mkdir -p /srv/v4/server/clusters; cat > /srv/v4/server/clusters/generic', inp=json.dumps(places).encode())
    hub("printf 'fl=1\\nloc=HK\\nwarp=off\\n' > /srv/trace")
    eq(vc('region').strip(), 'HK', 'region')
    key, known, lost = (re.findall(r': (\S+)', sh(os.environ['SING_BOX'], 'generate', 'wg-keypair')) for _ in '123')
    j = vpn({'add': {'kind': 'surfshark', 'text': lost[0]}})
    eq((j['list'][-1]['kind'], j['list'][-1]['place']['country']), ('surfshark', 'HK'), 'Surfshark')
    eq(len(vpn({'places': j['list'][-1]['id']}, '200')['places']), 3, 'places')
    j = tried()
    assert j['state'] == 'failed' and 'Surfshark 沒有回應這組私鑰' in j['error'], j

    # A public key instead of the private one.
    vpn({'add': {'kind': 'surfshark', 'text': base64.b64encode(b'\1' * 32).decode()}})
    j = tried()
    assert '公鑰' in j['error'], j

    # A server that knows the key.
    srv = {'endpoints': [{'type': 'wireguard', 'tag': 'wg', 'listen_port': 51820, 'address': ['10.14.0.1/16'], 'private_key': key[0],
                          'peers': [{'public_key': known[1], 'allowed_ips': ['10.14.0.2/32']}]}], 'outbounds': [{'type': 'direct'}]}
    serve = 'cat > /tmp/shark.json; [ ! -f /tmp/shark.pid ] || kill $(cat /tmp/shark.pid); sleep 1; sing-box run -c /tmp/shark.json >/dev/null 2>&1 </dev/null & echo $! > /tmp/shark.pid'
    sh('docker', 'exec', '-i', WAN, 'sh', '-c', 'cat > /srv/v4/server/clusters/generic', inp=json.dumps([{**p, 'pubKey': key[1]} for p in places]).encode())

    # The places are there before the VPN is, and one of them is kept.
    eq([p['country'] for p in vpn({'places': 'surfshark'}, '200')['places']], ['JP', 'HK', 'NO'], 'places before there is a VPN')
    assert '已沒有這個地點' in vpn({'add': {'kind': 'surfshark', 'text': known[0], 'place': 'gone.example'}}, '400')['error']

    # It answers, but nothing gets through.
    sh('docker', 'exec', '-i', WAN, 'sh', '-c', serve, inp=json.dumps({**srv, 'route': {'rules': [{'inbound': ['wg'], 'action': 'reject'}]}}).encode())
    vpn({'add': {'kind': 'surfshark', 'text': known[0]}})
    j = tried()
    assert '有回應，但經它上不到網' in j['error'], j
    sharks = lambda: [(x['active'], bool(x['failed'])) for x in vpn(None, '200')['list'] if x['kind'] == 'surfshark']
    eq(sharks(), [(False, True)] * 3, 'the three keys that did not work')

    # The broadband loses big packets without a word.
    sh('docker', 'exec', '-i', WAN, 'sh', '-c', serve, inp=json.dumps(srv).encode())
    ns(WAN, 'nft', 'table inet narrow { chain i { type filter hook prerouting priority -400; udp dport 51820 udp length > 1430 drop; }; chain o { type filter hook output priority 0; udp sport 51820 udp length > 1430 drop; }; }')
    j = vpn({'add': {'kind': 'surfshark', 'text': known[0], 'place': '203.0.113.9'}})
    eq(tried(), {'state': 'done', 'error': ''}, 'Surfshark over a narrow line')
    eq(sharks(), [(False, True)] * 2 + [(True, False)], 'in place of the one that did not work')
    eq(json.loads(rt('cat /tmp/vpnhub-client/run.json'))['endpoints'][0]['mtu'], 1280, 'smaller packets')
    eq(surf(), True, 'Surfshark over a narrow line')
    ns(WAN, 'nft', 'delete table inet narrow')
    vpn({'remove': j['list'][-1]['id']}, '200')

    j = vpn({'add': {'kind': 'surfshark', 'text': known[0]}})
    eq(tried(), {'state': 'done', 'error': ''}, 'Surfshark')
    eq((current(), surf()), ('Surfshark Hong Kong', True), 'Surfshark')
    # It stays through what cron does.
    pid = rt('pidof sing-box')
    rt('for i in 1 2; do ucode /usr/share/vpnhub-client/router.uc tick; echo 0 > /tmp/vpnhub-client/next; vpnhub-client check quiet; vpnhub-client update; done >/dev/null 2>&1')
    eq((current(), rt('pidof sing-box'), sharks()[-1]), ('Surfshark Hong Kong', pid, (True, False)), 'still there')

    # The HTTPS test gets no answer at all, but pages come through the VPN: it
    # stays, as on the hub, which makes no such test.
    ns(WAN, 'nft', 'table inet mute { chain i { type filter hook input priority 0; tcp dport 8443 drop; }; }')
    try:
        vpn({'use': j['list'][-1]['id']})
        eq(tried(), {'state': 'done', 'error': ''}, 'pages, but no HTTPS test')
        eq((current(), surf()), ('Surfshark Hong Kong', True), 'pages, but no HTTPS test')
    finally:
        ns(WAN, 'nft', 'delete table inet mute')
    assert '但經它打開網頁成功' in rt('tail -3 /etc/vpnhub-client/events')

    # A router without certificates cannot make the HTTPS test, but the VPN works.
    rt('mv /etc/ssl /etc/ssl.off')
    try:
        vpn({'use': j['list'][-1]['id']})
        eq(tried(), {'state': 'done', 'error': ''}, 'without certificates')
        eq((current(), surf(), json.loads(vc('status --json'))['state']['condition']), ('Surfshark Hong Kong', True, 'normal'), 'without certificates')
        eq(json.loads(rt('cat /tmp/vpnhub-client/run.json'))['certificate'], {'store': 'mozilla'}, "the core's own list")
    finally:
        rt('mv /etc/ssl.off /etc/ssl')

    # No room on the flash: the list stays as it was.
    before = rt('cat /etc/vpnhub-client/own.json')
    rt('mkdir -p /tmp/keepconf; cp -a /etc/vpnhub-client/. /tmp/keepconf/; mount -t tmpfs -o size=64k tmpfs /etc/vpnhub-client; cp -a /tmp/keepconf/own.json /etc/vpnhub-client/; dd if=/dev/zero of=/etc/vpnhub-client/fill bs=4k 2>/dev/null; true')
    try:
        assert '空間' in vpn({'use': v['list'][2]['id']}, '507')['error']
        eq(rt('cat /etc/vpnhub-client/own.json'), before, 'the list on a full router')
    finally:
        rt('umount /etc/vpnhub-client')
    vpn({'use': v['list'][2]['id']})
    eq(tried()['state'], 'done', 'back to the file')
    vpn({'remove': j['list'][-1]['id']}, '200')

    # Mainland sites go around the VPN in mainland China only.
    lists = 'for t in geosite-cn geoip-cn; do printf SRS > /etc/vpnhub-client/$t.srs; done; '
    vc('update force')
    st = json.loads(vc('status --json'))
    eq((st['region'], st['bypass_cn']), ('HK', False), 'outside China')
    hub("sed -i s/HK/CN/ /srv/trace")
    vc('region')
    st = json.loads(vc('status --json'))
    eq((st['region'], st['bypass_cn']), ('CN', True), 'in China')
    out = rt(lists + 'ucode /usr/share/vpnhub-client/own.uc profile /tmp/p.json /tmp/i.json 1 x 0; cat /tmp/p.json; rm -f /etc/vpnhub-client/*.srs')
    eq([x['tag'] for x in json.loads(out)['route']['rule_set']], ['geosite-cn', 'geoip-cn'], 'mainland lists')

    # Another one of the list, then none.
    vpn({'use': v['list'][1]['id']})
    eq(tried()['state'], 'done', 'another one')
    eq(current(), 'Home WG', 'another one')
    b = good('backup')
    have = vpn(None, '200')['list']
    eq(len(b['client']['own']['list']), len(have), 'in the backup')
    for x in have:
        vpn({'remove': x['id']}, '200')
    wait(lambda: not rt('pidof sing-box', check=False).strip() and online(), 20, 'the internet without a VPN')
    eq(json.loads(vc('status --json'))['configured'], False, 'none left')


@test
def client_or_server():
    """One package holds both: the installer, and changing over in the
    settings. The router is one of them at a time."""
    if not (os.environ.get('VPNHUB') and os.environ.get('SING_BOX')):
        print('      skipped: needs VPNHUB and SING_BOX')
        return
    link = start_hub()
    d = tempfile.mkdtemp()
    os.chmod(d, 0o755)
    b = d + '/VPN-HUB-OpenWrt-amd64'
    shutil.copytree(SRC, b, ignore=shutil.ignore_patterns('test'))
    shutil.copytree(f'{SRC}/../../server/openwrt', b + '/server')
    shutil.copy(os.environ['SING_BOX'], b + '/sing-box')
    shutil.copy(os.environ['VPNHUB'], b + '/server/vpnhub')
    tar = subprocess.run(['tar', '-C', d, '--owner=0', '--group=0', '-cf', '-', '.'], capture_output=True, check=True).stdout
    sh('docker', 'exec', '-i', RT, 'tar', '-xf', '-', '-C', '/tmp', inp=tar)
    shutil.rmtree(d)
    # No lists of mainland sites here: they come from GitHub.
    rt('uci set vpnhub_client.main.bypass_cn=0; uci commit vpnhub_client')
    vc(f"import '{link}'")
    wait(lambda: current() and surf(), 30, 'the VPN')

    # No room for the server: only the client.
    rt("printf '#!/bin/sh\necho x; echo /dev/root 9000 8000 1000 89%% /\n' > /usr/sbin/df; chmod 755 /usr/sbin/df")
    out = rt('PATH=/usr/sbin:$PATH sh /tmp/VPN-HUB-OpenWrt-amd64/install.sh --no-setup --no-theme 2>&1; rm /usr/sbin/df', timeout=240)
    eq(('not enough space' in out, rt('ls /usr/bin/vpnhub', check=False)), (True, ''), 'a small router')
    eq(good('mode')['server']['ready'], False, 'a small router')
    refused('mode', {'mode': 'server', 'host': '203.0.113.2', 'password': 'hub password'}, '空間', 409)

    out = rt('sh /tmp/VPN-HUB-OpenWrt-amd64/install.sh --no-setup --no-theme 2>&1; rm -r /tmp/VPN-HUB-OpenWrt-amd64', timeout=240)
    eq('VPN-HUB client.' in out, True, out)
    m = good('mode')
    eq((m['mode'], m['server']['ready'], m['server']['set'], m['server']['running']), ('client', True, False, False), 'client first')
    eq(m['server']['host'], '203.0.113.2', 'the address offered')
    eq((rt('pidof vpnhub', check=False), bool(current())), ('', True), 'still a client')

    refused('mode', {'mode': 'server', 'host': '', 'password': 'hub password'}, '公開 IP')
    refused('mode', {'mode': 'server', 'host': "a';reboot;'", 'password': 'hub password'}, '公開 IP')
    refused('mode', {'mode': 'server', 'host': '203.0.113.2', 'password': 'short'}, '8')

    def become(body):
        good('mode', body)
        wait(lambda: good('mode')['state'] != 'running', 60, 'the change')
        m = good('mode')
        eq((m['state'], m['error'], m['mode']), ('done', '', body['mode']), 'the change')
        return m
    m = become({'mode': 'server', 'host': '203.0.113.2', 'password': "it's a password"})
    eq((m['server']['running'], m['server']['set'], m['server']['users']), (True, True, 0), 'server')
    eq(m['server']['panel'].startswith('https://203.0.113.2:8443/'), True, m['server']['panel'])
    eq(web(WAN, m['server']['panel'], '-k')[0], 200, 'the panel from the internet')
    st = good('status')
    eq((st['mode'], st['configured'], st['running']), ('server', False, False), 'no VPN of its own')
    wait(surf, 10, 'the LAN on the internet')
    refused('vpn', {'add': {'text': 'x'}}, '客戶端', 409)
    refused('import', {'link': link}, '客戶端', 409)
    vc('check quiet')
    eq(rt('ls /tmp/vpnhub-client/run.json; pidof sing-box | wc -w', check=False).split()[-1], '1', 'one sing-box')
    eq('mode' in good('backup')['client']['main'], False, 'not in a backup')
    login = "vpnhub api GET /api/status | jsonfilter -e '@.users'"
    rt('vpnhub user add someone')
    eq(rt(login).strip(), '1', 'a user')

    # Back, and to the server again with what it had.
    m = become({'mode': 'client'})
    eq((m['server']['running'], m['server']['set']), (False, True), 'client again')
    eq((rt('pidof vpnhub', check=False), rt('uci show firewall | grep -c vpnhub_p[ao]', check=False).strip()), ('', '0'), 'nothing of the server left on')
    wait(lambda: current() and surf(), 30, 'the VPN again')
    m = become({'mode': 'server'})
    eq((m['server']['users'], m['server']['running']), (1, True), 'the same server')
    rt('uci delete firewall.vpnhub_panel; uci commit firewall')
    vc('mode restore')
    eq(rt('uci get firewall.vpnhub_panel.dest_port').strip(), '8443', 'after a firewall reset')

    # Installed one by one, before they were one package: both go on.
    rt('uci delete vpnhub_client.main.mode; uci commit vpnhub_client')
    eq(vc('mode').strip(), 'both', 'both')
    eq(good('mode')['server']['running'], True, 'both')
    become({'mode': 'client'})
    wait(lambda: current() and surf(), 30, 'the VPN')


def bundle():
    """The release's bundle for this router, as a .tar.gz."""
    d = tempfile.mkdtemp()
    b = d + '/VPN-HUB-OpenWrt-amd64'
    shutil.copytree(SRC, b, ignore=shutil.ignore_patterns('test'))
    shutil.copytree(f'{SRC}/../../server/openwrt', b + '/server')
    shutil.copy(os.environ['SING_BOX'], b + '/sing-box')
    out = subprocess.run(['tar', '-C', d, '--owner=0', '--group=0', '-czf', '-', 'VPN-HUB-OpenWrt-amd64'], capture_output=True, check=True).stdout
    shutil.rmtree(d)
    return out


@test
def through_the_hub():
    """A router that cannot reach GitHub installs and updates itself through
    the hub (VPNHUB: built with a version). There is no GitHub here at all."""
    if not (os.environ.get('VPNHUB') and os.environ.get('SING_BOX')):
        print('      skipped: needs VPNHUB and SING_BOX')
        return
    link = start_hub()
    version = hub('vpnhub version').split()[-1]
    version = 'v' + version.lstrip('v')
    if not re.match(r'v[0-9.]+$', version):
        print('      skipped: VPNHUB has no version')
        return
    at = f'/srv/releases/download/files-{version}'
    b = bundle()
    sh('docker', 'exec', '-i', WAN, 'sh', '-c', f'mkdir -p {at}; cat > {at}/VPN-HUB-OpenWrt-amd64.tar.gz', inp=b)
    hub(f'cd {at}; sha256sum VPN-HUB-OpenWrt-amd64.tar.gz > SHA256SUMS')
    me = json.loads(hub('vpnhub api GET /api/users'))
    cmd = json.loads(hub(f"vpnhub api GET /api/users/{me[0]['id']}/links"))['router']
    eq((cmd.startswith('wget --no-check-certificate '), 'sha256sum -c' in cmd), (True, True), cmd)

    # Someone on the way changes the script: it is not run.
    bad = re.sub(r"echo '[0-9a-f]{4}", "echo 'ffff", cmd)
    out = rt(bad + ' 2>&1; echo rc $?', check=False)
    eq(('FAILED' in out, '==>' in out), (True, False), out)

    rt('rm -f /usr/share/vpnhub-client/version /usr/bin/sing-box')
    # No lists of mainland sites here: they come from GitHub, through the VPN.
    out = rt(cmd + ' --no-bypass 2>&1 </dev/null', timeout=240)
    eq((rt('cat /usr/share/vpnhub-client/version').strip(), rt('ls /usr/bin/sing-box').strip()), (version, '/usr/bin/sing-box'), out)
    eq(rt('ls /tmp/tmp.* 2>/dev/null', check=False), '', 'nothing left behind')
    wait(lambda: current() and surf(), 40, 'the VPN of the command')

    def update():
        rt('echo v3.0.0 > /usr/share/vpnhub-client/version')
        u = json.loads(vc('upgrade --json'))
        eq((u['latest'], u['available']), (version, True), 'the newest, from the hub')
        vc('upgrade now')
        wait(lambda: json.loads(vc('upgrade state'))['state'] == 'idle', 240, 'the update')
        return json.loads(vc('upgrade state'))
    u = update()
    eq((u['current'], u['error']), (version, ''), 'updated')
    wait(lambda: current() and surf(), 40, 'the VPN after it')

    # The button of the web pages: rpcd runs it, with a umask of its own.
    rt('echo v3.0.0 > /usr/share/vpnhub-client/version')
    rt('''ubus call file exec '{"command":"/usr/bin/vpnhub-client","params":["upgrade","now"]}' ''')
    wait(lambda: json.loads(vc('upgrade state'))['state'] == 'idle', 240, 'the update')
    eq(json.loads(vc('upgrade state'))['current'], version, 'updated from the web pages')
    served = rt('''cd /www; for f in $(find luci-static -path '*vhos*' -type f; find luci-static -path '*vpnhub*' -type f); do
        echo "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1/$f") $f"; done''').splitlines()
    eq((len(served) > 25, [x for x in served if not x.startswith('200 ')]), (True, []), 'the web server hands out every file')
    wait(lambda: current() and surf(), 40, 'the VPN after that')

    hub(f'printf x >> {at}/VPN-HUB-OpenWrt-amd64.tar.gz')
    u = update()
    eq((u['current'], '校驗' in u['error']), ('v3.0.0', True), 'a damaged file')
    hub(f'rm {at}/VPN-HUB-OpenWrt-amd64.tar.gz')
    eq('下載不到' in update()['error'], True, 'no file')


def main():
    only = sys.argv[1:]
    failed = 0
    if not os.environ.get('KEEP'):
        lab()
    else:
        push()
    try:
        for t in tests:
            if only and t.__name__ not in only and t is not pairing:
                continue
            t0 = time.time()
            try:
                t()
                print(f'ok    {t.__name__} ({time.time() - t0:.1f}s)', flush=True)
            except Exception as e:
                failed += 1
                print(f'FAIL  {t.__name__}: {e}', flush=True)
                if os.environ.get('VERBOSE'):
                    traceback.print_exc()
    finally:
        if not os.environ.get('LEAVE'):
            down()
    print('failed:' if failed else 'passed', failed or '')
    sys.exit(1 if failed else 0)


main()
