// Everything the app's router page can do beyond the VPN itself: Wi-Fi,
// guest Wi-Fi, per-device pause / schedule / usage, one-tap services,
// ports, DDNS, diagnosis, backup, notices, reset and the first-time setup.
//
//   ucode router.uc <op> <GET|POST> [app|setup]   JSON body on stdin (POST);
//                                         prints "<status>\n<json>"
//   ucode router.uc boot | tick | rollback <id> | diagnose-run | setup-enter <scope>
//                   | setup-apply | setup-verify | setup-cancel | setup-info
//
// Called by /www/cgi-bin/vpnhub (the LAN API, which checks the token), by
// cron every minute (tick) and by /etc/init.d/vpnhub-router. Changes that
// can cut the person off (Wi-Fi) are kept only when the app confirms them
// over the new settings; otherwise the old files come back. A new address of
// the router is confirmed by whoever reaches it there.

import { readfile, writefile, popen, stat, unlink, rename } from 'fs';
import { cursor } from 'uci';
import { connect } from 'ubus';

const CONF = '/etc/vpnhub-client';
const RUN = '/tmp/vpnhub-client';
const SHARE = '/usr/share/vpnhub-client';
const CLIENT = '/usr/bin/vpnhub-client';
const SETUP = CONF + '/setup';
const PENDING = CONF + '/pending';
const NOTICES = CONF + '/notices.json';
const CONFIRM_SECONDS = 300;
const PORTAL_HTTP = 8088, PORTAL_DNS = 5453;

const ctx = cursor();
const bus = connect();

// ---- helpers ----

function reply(status, body) {
	print(status, '\n', sprintf('%J', body), '\n');
	exit(0);
}
function fail(status, message) { reply(status, { error: message }); }
function bad(message) { fail('400 Bad Request', message); }

function q(s) { return "'" + replace('' + s, /'/g, "'\\''") + "'"; }

function run(cmd) {
	const p = popen(cmd + ' 2>/dev/null', 'r');
	if (!p) return { code: 127, out: '' };
	const out = p.read('all') ?? '';
	return { code: p.close(), out };
}
function ok(cmd) { return system('( ' + cmd + ' ) >/dev/null 2>&1') == 0; }
function bg(cmd) { system('( ' + cmd + ' ) </dev/null >/dev/null 2>&1 &'); }

function read_json(path, dflt) {
	const t = readfile(path);
	if (!t) return dflt;
	try { return json(t) ?? dflt; } catch (e) { return dflt; }
}
function write_json(path, v) {
	writefile(path + '.tmp', sprintf('%J\n', v));
	system('chmod 600 ' + q(path + '.tmp'));
	rename(path + '.tmp', path);
}

function as_list(v) {
	if (v == null) return [];
	return type(v) == 'array' ? v : split(trim('' + v), /[ \t]+/);
}
function flag(v) { return v === true || v === 1 || v === '1' || v === 'true'; }
function random_hex(n) { return trim(run(`head -c ${n} /dev/urandom | hexdump -v -e '/1 "%02x"'`).out); }

// Text people type: no control characters, at most [max] bytes and never
// half a Chinese character at the end.
function plain_text(s, max) {
	let out = '';
	for (let i = 0; i < length(s); i++) if (ord(s, i) >= 32 && ord(s, i) != 127) out += substr(s, i, 1);
	if (length(out) <= max) return out;
	let end = max;
	while (end > 0 && (ord(out, end) & 0xc0) == 0x80) end--;
	return substr(out, 0, end);
}

const ubus_call = (obj, method, args) => bus ? bus.call(obj, method, args ?? {}) : null;

function ensure(config) {
	if (!stat('/etc/config/' + config)) writefile('/etc/config/' + config, '');
	ctx.load(config);
}
ensure('vpnhub_client');
if (!ctx.get('vpnhub_client', 'main')) { ctx.set('vpnhub_client', 'main', 'vpnhub'); ctx.commit('vpnhub_client'); }

function cfg(opt, dflt) { return ctx.get('vpnhub_client', 'main', opt) ?? dflt; }
// The VPN is one of the person's own (own.uc), not a hub.
function own_vpn() { return cfg('source') == 'own'; }
// A server has no VPN of its own.
function has_vpn() { return cfg('mode') != 'server' && (own_vpn() || !!cfg('sub_url')); }

function set_or_delete(config, section, opt, v) {
	if (v == null || v === '' || (type(v) == 'array' && !length(v))) ctx.delete(config, section, opt);
	else ctx.set(config, section, opt, v);
}

function sections(config, kind) {
	let out = [];
	ctx.foreach(config, kind, (s) => { push(out, s); });
	return out;
}

const mac_re = /^[0-9a-f]{2}(:[0-9a-f]{2}){5}$/;
const ip4_re = /^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$/;

function ip4(s) { // -> number, or null
	const m = match(s ?? '', ip4_re);
	if (!m) return null;
	let n = 0;
	for (let i = 1; i <= 4; i++) {
		if (+m[i] > 255) return null;
		n = n * 256 + int(m[i], 10);
	}
	return n;
}
function net_of(ip, prefix) { return int(ip4(ip) / (1 << (32 - prefix))); }
function private4(s) {
	const n = ip4(s);
	if (n == null) return true;
	const a = n >> 24, b = (n >> 16) & 255;
	return a == 10 || a == 127 || a == 0 || (a == 192 && b == 168) || (a == 169 && b == 254) ||
		(a == 172 && b >= 16 && b < 32) || (a == 100 && b >= 64 && b < 128);
}

// The person's clock: OpenWrt runs on UTC unless told otherwise, so the
// app says how far its own time zone is from UTC.
function local_now() { return gmtime(time() + int(cfg('tz_offset', '0')) * 60); }
function day_key(t) { return sprintf('%04d-%02d-%02d', t.year, t.mon, t.mday); }

// ---- network state ----

function iface(name) { return ubus_call('network.interface.' + name, 'status'); }

function wan_name() {
	for (let i in (ubus_call('network.interface', 'dump')?.interface ?? []))
		for (let r in (i.route ?? []))
			if (r.target == '0.0.0.0' && r.mask == 0 && i.interface != 'lan') return i.interface;
	return 'wan';
}

function lan_info() {
	const s = iface('lan');
	const a = s?.['ipv4-address']?.[0];
	let ip = a?.address, mask = a?.mask;
	if (!ip) {
		const parts = split(as_list(ctx.get('network', 'lan', 'ipaddr'))[0] ?? '192.168.1.1', '/');
		ip = parts[0];
		mask = length(parts) > 1 ? int(parts[1]) : 24;
	}
	return { ip, mask: mask ?? 24, dev: s?.l3_device ?? ctx.get('network', 'lan', 'device') ?? 'br-lan' };
}

function wan_info() {
	const name = wan_name(), s = iface(name);
	const a = s?.['ipv4-address']?.[0];
	let gw = null;
	for (let r in (s?.route ?? [])) if (r.target == '0.0.0.0') gw = r.nexthop;
	const dev = s?.l3_device ?? s?.device ?? ctx.get('network', name, 'device');
	const carrier = dev ? trim(readfile('/sys/class/net/' + (s?.device ?? dev) + '/carrier') ?? '') : '';
	return {
		name, present: !!ctx.get('network', name), up: s?.up === true, proto: s?.proto ?? ctx.get('network', name, 'proto') ?? '',
		dev: dev ?? '', link: carrier != '0', ip: a?.address ?? '', gateway: gw ?? '', dns: s?.['dns-server'] ?? [],
		uptime: s?.uptime ?? 0, public: a?.address ? !private4(a.address) : false,
		error: s?.errors?.[0]?.code ?? ''
	};
}

// How the router reaches the internet provider.
function wan_json() {
	const w = wan_info(), s = ctx.get_all('network', w.name) ?? {};
	const vlan = match(s.device ?? '', /^(.+)\.([0-9]+)$/);
	return {
		proto: s.proto ?? '', username: s.username ?? '', has_password: !!s.password,
		ipaddr: as_list(s.ipaddr)[0] ?? '', netmask: s.netmask ?? '', gateway: s.gateway ?? '',
		dns: s.peerdns == '0' || s.proto == 'static' ? as_list(s.dns) : [], vlan: vlan ? int(vlan[2]) : 0,
		mtu: int(s.mtu ?? 0), mac: s.macaddr ?? '', ipv6: ctx.get('network', 'wan6') != null && !flag(ctx.get('network', 'wan6', 'disabled')),
		has_ipv6: ctx.get('network', 'wan6') != null, status: w
	};
}

// All of it is checked before anything changes: what is not given is kept,
// except what belongs to another way of connecting.
function set_wan(a) {
	const w = wan_name(), old = ctx.get_all('network', w), dev = old?.device;
	if (!dev) bad('這部路由器沒有 WAN 插口');
	const clean = (v) => trim('' + (v ?? ''));
	const proto = a.proto ?? old.proto;
	let o = { proto };
	switch (proto) {
	case 'dhcp': break;
	case 'pppoe':
		o.username = clean(a.username ?? old.username);
		// Left empty: the saved one stays.
		o.password = clean(a.password) || (o.username == old.username ? old.password : null);
		if (!o.username || !o.password) bad('請填寫寬頻用戶名和密碼');
		break;
	case 'static':
		for (let k in ['ipaddr', 'netmask', 'gateway']) o[k] = clean(a[k] ?? as_list(old[k])[0]);
		if (ip4(o.ipaddr) == null || ip4(o.netmask) == null || ip4(o.gateway) == null) bad('請填寫正確的 IP、子網掩碼和閘道');
		break;
	default: bad('上網方式無效');
	}
	if (a.dns != null) {
		const dns = filter(type(a.dns) == 'array' ? map(a.dns, clean) : split(clean(a.dns), /[ ,]+/), (d) => d);
		for (let d in dns) if (ip4(d) == null && !match(d, /^[0-9a-fA-F:]+:[0-9a-fA-F:]*$/)) bad('DNS 要填 IP 地址');
		if (length(dns)) { o.dns = dns; o.peerdns = '0'; }
	} else if (old.dns) { o.dns = as_list(old.dns); o.peerdns = old.peerdns; }
	if (proto == 'static' && !o.dns) o.dns = ['223.5.5.5', '1.1.1.1'];
	const mtu = a.mtu != null ? int(a.mtu) : int(old.mtu ?? 0);
	if (mtu && (mtu < 1200 || mtu > 9000)) bad('MTU 要在 1200 至 9000 之間');
	o.mtu = mtu || null;
	const mac = lc(replace(clean(a.mac ?? old.macaddr), /-/g, ':'));
	if (mac && (!match(mac, mac_re) || int(substr(mac, 1, 1), 16) % 2)) bad('MAC 地址無效');
	o.macaddr = mac || null;
	const base = replace(dev, /\.[0-9]+$/, ''), was = dev != base ? int(substr(dev, length(base) + 1)) : 0;
	const vlan = a.vlan != null ? int(a.vlan) : was;
	if (vlan < 0 || vlan > 4094) bad('VLAN 要在 1 至 4094 之間');
	o.device = vlan ? base + '.' + vlan : base;

	for (let k in ['username', 'password', 'ipaddr', 'netmask', 'gateway', 'dns', 'peerdns']) ctx.delete('network', w, k);
	for (let k in o) set_or_delete('network', w, k, o[k]);
	if (ctx.get('network', 'wan6') != null) {
		if (ctx.get('network', 'wan6', 'device') == dev) ctx.set('network', 'wan6', 'device', o.device);
		if (a.ipv6 != null) set_or_delete('network', 'wan6', 'disabled', flag(a.ipv6) ? null : '1');
	}
	ctx.commit('network');
	bg('/etc/init.d/network reload; ifup ' + q(w));
}

function op_wan(method, a) {
	if (method == 'POST') set_wan(a);
	reply('200 OK', wan_json());
}

// ---- notices (kept here, and pushed when a service is set up) ----

const NOTICE_KINDS = ['wan', 'vpn', 'device', 'router'];

function push_conf() {
	const s = ctx.get_all('vpnhub_client', 'notify') ?? {};
	return { service: s.service ?? '', target: s.target ?? '', chat: s.chat ?? '', lang: s.lang ?? '', kinds: s.kinds != null ? as_list(s.kinds) : NOTICE_KINDS };
}

// A text of this file in the phone's language (lang.json is written by
// i18n/i18n.py): looked up whole, then as one with something filled in.
function say(text, lang) {
	const n = index(['zh-Hans', 'yue', 'en'], lang);
	const table = n < 0 ? null : read_json(SHARE + '/lang.json', null);
	if (!table) return text;
	if (table[text]) return table[text][n];
	for (let k, v in table) {
		if (index(k, '{}') < 0) continue;
		const m = match(text, regexp('^' + replace(replace(k, /[.*+?^$()|\[\]\\]/g, '\\$&'), /\{\}/g, '(.*)') + '$'));
		if (!m) continue;
		let i = 1;
		return replace(v[n], /\{([0-9]*)\}/g, (all, at) => m[at === '' ? i++ : int(at) + 1]);
	}
	return text;
}

// curl arguments through a file, so no key shows in the process list.
function push_send(p, title, text) {
	title = say(title, p.lang);
	text = say(text, p.lang);
	let url, body;
	switch (p.service) {
	case 'bark': url = 'https://api.day.app/push'; body = { device_key: p.target, title, body: text, group: 'VPN-HUB' }; break;
	case 'ntfy': url = 'https://ntfy.sh/'; body = { topic: p.target, title, message: text }; break;
	case 'telegram': url = `https://api.telegram.org/bot${p.target}/sendMessage`; body = { chat_id: p.chat, text: title + '\n' + text }; break;
	default: return false;
	}
	const f = RUN + '/push.' + random_hex(4);
	system('mkdir -p ' + RUN);
	writefile(f + '.json', sprintf('%J', body));
	writefile(f, `url = "${url}"\nheader = "Content-Type: application/json"\ndata = "@${f}.json"\nsilent\nfail\nmax-time = 20\noutput = /dev/null\n`);
	system(`chmod 600 ${f} ${f}.json`);
	const sent = ok(`curl -K ${f}`);
	unlink(f); unlink(f + '.json');
	return sent;
}

function notice(kind, title, text) {
	let l = read_json(NOTICES, []);
	push(l, { id: time() * 100 + length(l) % 100, time: time(), kind, title, text });
	if (length(l) > 50) splice(l, 0, length(l) - 50);
	write_json(NOTICES, l);
	system(`logger -t vpnhub-client ${q(title + ' ' + text)}`);
	const p = push_conf();
	if (p.service && index(p.kinds, kind) >= 0)
		bg(`ucode ${SHARE}/router.uc push-send ${q(title)} ${q(text)}`);
}

// ---- change now, keep only if confirmed ----

function has_wifi() { return stat('/etc/config/wireless') && length(sections('wireless', 'wifi-device')) > 0; }

function pending() { return read_json(PENDING + '/meta.json', null); }

function apply_configs(files) {
	let cmds = [];
	if (index(files, 'network') >= 0) push(cmds, '/etc/init.d/network reload');
	if (index(files, 'wireless') >= 0) push(cmds, 'wifi reload');
	// The network reloads in the background. A new LAN address that arrives while
	// dnsmasq starts is missed: it would go on handing out the old network.
	if (index(files, 'network') >= 0 && index(files, 'dhcp') >= 0)
		push(cmds, 'a=$(uci -q get network.lan.ipaddr); a=${a%% *}; a=${a%/[0-9]*}; n=0; ' +
			'while [ -n "$a" ] && [ $n -lt 15 ] && ! ubus call network.interface.lan status | grep -qF "\\"$a\\""; do n=$((n+1)); sleep 1; done');
	if (index(files, 'dhcp') >= 0) push(cmds, '/etc/init.d/dnsmasq restart');
	if (index(files, 'firewall') >= 0) push(cmds, '/etc/init.d/firewall reload');
	return join('; ', cmds);
}

// Devices only ask for a new address when their link comes back.
function renew_clients() {
	const br = '/sys/class/net/' + lan_info().dev + '/brif';
	return `sleep 2; l=; for p in $(ls ${br} 2>/dev/null); do [ -e /sys/class/net/$p/phy80211 ] || l="$l $p"; done; ` +
		'for p in $l; do ip link set $p down; done; ' + (has_wifi() ? 'wifi down; ' : '') + 'sleep 3; for p in $l; do ip link set $p up; done; ' + (has_wifi() ? 'wifi up; ' : '') +
		`${CLIENT} announce; ${CLIENT} apply`;
}
function apply_change(p) { return apply_configs(p.files) + (p.kind == 'lan' ? '; ' + renew_clients() : ''); }

function begin_change(kind, files) {
	if (pending()) fail('409 Conflict', '上一次更改還未確認，請稍等');
	system(`rm -rf ${PENDING}; mkdir -p ${PENDING}`);
	for (let f in files) system(`cp /etc/config/${f} ${PENDING}/${f}`);
	return { id: random_hex(6), kind, files };
}

function finish_change(p) {
	p.applied = time();
	p.deadline = p.applied + CONFIRM_SECONDS;
	write_json(PENDING + '/meta.json', p);
	// After the answer is out: the Wi-Fi goes down with it.
	bg(`sleep 1; ${apply_change(p)}; sleep ${CONFIRM_SECONDS}; ucode ${SHARE}/router.uc rollback ${p.id}`);
	return { id: p.id, seconds: CONFIRM_SECONDS };
}

function rollback(id, why) {
	const p = pending();
	if (!p || (id && p.id != id)) return false;
	for (let f in p.files) system(`cp ${PENDING}/${f} /etc/config/${f}`);
	system('rm -rf ' + PENDING);
	system('( ' + apply_change(p) + ' ) >/dev/null 2>&1');
	notice('router', '設定已還原', why ?? '新設定未有人確認，路由器已還原舊設定');
	return true;
}

// ---- Wi-Fi ----

const GUEST_PREFIX = 'vpnhub_guest_';

function band_of(r) {
	const b = lc(r.band ?? '');
	if (b) return b;
	const h = r.hwmode ?? '';
	return (index(h, 'a') >= 0 && index(h, '11a') >= 0) ? '5g' : '2g';
}

let wpa3_known = null;
function wpa3() {
	if (wpa3_known == null) wpa3_known = ok('command -v hostapd && hostapd -vsae') || ok('command -v wpad && wpad -vsae');
	return wpa3_known;
}

function main_iface(radio) {
	for (let i in sections('wireless', 'wifi-iface'))
		if (i.device == radio && (i.mode ?? 'ap') == 'ap' && index(i['.name'], GUEST_PREFIX) != 0 && index(as_list(i.network), 'lan') >= 0) return i;
	return null;
}

const DEFAULT_CHANNELS = {
	'2g': [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13],
	'5g': [36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 120, 124, 128, 132, 136, 140, 149, 153, 157, 161, 165],
	'6g': [1, 5, 9, 13, 17, 21, 25, 29, 33, 37, 41, 45, 49, 53, 57, 61, 65, 69, 73, 77, 81, 85, 89, 93]
};

function radio_caps(r) {
	const name = r['.name'], band = band_of(r);
	let modes = [], channels = [];
	const wlan = read_json('/etc/board.json', {})?.wlan ?? {};
	for (let phy in wlan) {
		if (wlan[phy].path && r.path && index(r.path, wlan[phy].path) != 0) continue;
		if (!wlan[phy].path && r.phy && r.phy != phy) continue;
		const b = wlan[phy].info?.bands?.[uc(band)];
		if (b?.modes) { modes = b.modes; break; }
	}
	const info = ubus_call('iwinfo', 'info', { device: name });
	if (!length(modes) && info?.htmodes) modes = info.htmodes;
	for (let f in (ubus_call('iwinfo', 'freqlist', { device: name })?.results ?? []))
		if (!f.restricted && (band == '2g' ? f.mhz < 3000 : band == '6g' ? f.mhz >= 5925 : f.mhz >= 5000 && f.mhz < 5925)) push(channels, f.channel);
	if (!length(channels)) channels = DEFAULT_CHANNELS[band] ?? [];
	modes = filter(modes, (m) => match(m, /^(HT|VHT|HE|EHT)[0-9]+/));
	if (r.htmode && index(modes, r.htmode) < 0) push(modes, r.htmode);
	return { htmodes: uniq(modes), channels };
}

function encryptions(band) {
	if (band == '6g') return ['sae'];
	return wpa3() ? ['psk2', 'sae-mixed', 'sae', 'none'] : ['psk2', 'none'];
}

// LuCI and older configs write psk2+ccmp, psk-mixed...: the family is enough.
function encryption_of(i) {
	const e = split(i?.encryption ?? 'none', '+')[0];
	return e;
}

function guest_conf() {
	const g = ctx.get_all('vpnhub_client', 'guest') ?? {};
	return { enabled: flag(g.enabled), ssid: g.ssid ?? '', key: g.key ?? '', encryption: g.encryption ?? 'psk2', mode: g.mode ?? 'direct', cidr: g.cidr ?? '' };
}

function radio_up(name) {
	const st = ubus_call('network.wireless', 'status');
	if (!st || !st[name]) return null; // cannot tell
	return st[name].up === true;
}

function wifi_json() {
	if (!has_wifi()) return { supported: false, radios: [] };
	let radios = [];
	for (let r in sections('wireless', 'wifi-device')) {
		const i = main_iface(r['.name']), band = band_of(r), caps = radio_caps(r);
		push(radios, {
			id: r['.name'], band, enabled: !flag(r.disabled) && i != null && !flag(i.disabled), up: radio_up(r['.name']),
			ssid: i?.ssid ?? '', key: i?.key ?? '', encryption: encryption_of(i), hidden: flag(i?.hidden),
			channel: '' + (r.channel ?? 'auto'), htmode: r.htmode ?? '', country: r.country ?? '',
			channels: caps.channels, htmodes: caps.htmodes, encryptions: encryptions(band)
		});
	}
	const p = pending(), g = guest_conf();
	return {
		supported: true, wpa3: wpa3(), radios,
		guest: { enabled: g.enabled, ssid: g.ssid, key: g.key, encryption: g.encryption, mode: g.mode },
		pending: p ? { id: p.id, seconds: max(0, p.deadline - time()) } : null
	};
}

function check_ssid(ssid) {
	if (type(ssid) != 'string' || !length(ssid) || length(ssid) > 32) bad('Wi-Fi 名稱要 1 至 32 個字元（中文每個字佔 3 個）');
	if (plain_text(ssid, 32) != ssid) bad('Wi-Fi 名稱有不支援的字元');
}
function check_key(key, encryption) {
	if (encryption == 'none') return;
	if (type(key) != 'string' || length(key) < 8 || length(key) > 63 || !match(key, /^[ -~]+$/)) bad('Wi-Fi 密碼要 8 至 63 個英文字母、數字或符號');
}

// What set_radio takes, checked without changing anything.
function check_radio(v) {
	const r = v?.id ? ctx.get_all('wireless', v.id) : null;
	if (r?.['.type'] != 'wifi-device') bad('找不到這個 Wi-Fi 頻段');
	const i = main_iface(v.id), had = encryption_of(i), enc = v.encryption ?? had;
	if (v.ssid != null) check_ssid(v.ssid);
	if (v.encryption != null && index(encryptions(band_of(r)), enc) < 0 && enc != had) bad('這部路由器不支援這種加密方式');
	if (v.encryption != null || v.key != null) check_key(v.key ?? i?.key, enc);
	if (v.channel != null && v.channel != 'auto' && !match('' + v.channel, /^[0-9]{1,3}$/)) bad('頻道無效');
	if (v.htmode && !match(v.htmode, /^(HT|VHT|HE|EHT)[0-9]+[+-]?$/)) bad('頻寬無效');
	if (v.country && !match(v.country, /^[A-Z]{2}$/)) bad('國家代碼無效');
}

// Sets one radio from { enabled, ssid, key, encryption, hidden, channel, htmode, country }.
function set_radio(v) {
	check_radio(v);
	const id = v.id;
	let i = main_iface(id);
	if (!i) {
		const s = 'default_' + id;
		ctx.set('wireless', s, 'wifi-iface');
		ctx.set('wireless', s, 'device', id);
		ctx.set('wireless', s, 'mode', 'ap');
		ctx.set('wireless', s, 'network', 'lan');
		i = ctx.get_all('wireless', s);
	}
	const s = i['.name'];
	if (v.enabled != null) {
		set_or_delete('wireless', id, 'disabled', flag(v.enabled) ? null : '1');
		if (flag(v.enabled)) ctx.delete('wireless', s, 'disabled');
	}
	if (v.ssid != null) ctx.set('wireless', s, 'ssid', v.ssid);
	const enc = v.encryption ?? encryption_of(i);
	if (v.encryption != null || v.key != null) {
		if (v.encryption != null && enc != encryption_of(i)) ctx.set('wireless', s, 'encryption', enc);
		// WPA3 needs protected management frames; let the driver scripts choose.
		if (v.encryption != null && index(enc, 'sae') == 0) ctx.delete('wireless', s, 'ieee80211w');
		set_or_delete('wireless', s, 'key', enc == 'none' ? null : (v.key ?? i.key));
	}
	if (v.hidden != null) set_or_delete('wireless', s, 'hidden', flag(v.hidden) ? '1' : null);
	if (v.channel != null) ctx.set('wireless', id, 'channel', '' + v.channel);
	if (v.htmode) ctx.set('wireless', id, 'htmode', v.htmode);
	if (v.country != null) set_or_delete('wireless', id, 'country', v.country);
}

function op_wifi(method, a) {
	if (method == 'GET') reply('200 OK', wifi_json());
	if (!has_wifi()) bad('這部路由器沒有 Wi-Fi');
	if (type(a.radios) != 'array' || !length(a.radios)) bad('沒有要更改的設定');
	const p = begin_change('wifi', ['wireless']);
	for (let r in a.radios) set_radio(r);
	let any = false;
	for (let r in sections('wireless', 'wifi-device')) if (!flag(r.disabled)) any = true;
	ctx.commit('wireless');
	// Turning all Wi-Fi off cannot be confirmed over Wi-Fi: keep it.
	if (!any) {
		system('rm -rf ' + PENDING);
		bg('sleep 1; wifi reload');
		reply('200 OK', { ok: true, pending: null });
	}
	p.radios = map(filter(sections('wireless', 'wifi-device'), (r) => !flag(r.disabled)), (r) => r['.name']);
	reply('200 OK', { ok: true, pending: finish_change(p) });
}

// Whoever asks for anything after the change has found the new address.
const KEPT = RUN + '/kept';
function reached() {
	const p = pending();
	if (p?.kind != 'lan' || time() - (p.applied ?? time()) < 8) return;
	system('rm -rf ' + PENDING);
	writefile(KEPT, p.id);
}

function op_confirm(a) {
	const p = pending();
	if (!p && a.id && trim(readfile(KEPT) ?? '') == a.id) reply('200 OK', { ok: true });
	if (!p || (a.id && a.id != p.id)) fail('410 Gone', '路由器已還原舊設定');
	const age = time() - p.applied;
	// The old Wi-Fi may still be up right after the change.
	if (age < 8) fail('425 Too Early', '新設定還在套用');
	for (let r in (p.radios ?? [])) {
		if (radio_up(r) !== false) continue;
		if (age < 45) fail('425 Too Early', 'Wi-Fi 還在啟動');
		rollback(p.id, 'Wi-Fi 用新設定啟動不到，路由器已還原舊設定');
		fail('410 Gone', 'Wi-Fi 用新設定啟動不到，路由器已還原舊設定');
	}
	system('rm -rf ' + PENDING);
	writefile(KEPT, p.id);
	reply('200 OK', { ok: true });
}

// ---- guest Wi-Fi: own bridge, own subnet, no way into the LAN ----

function zone_of(net, dflt) {
	for (let z in sections('firewall', 'zone')) if (index(as_list(z.network), net) >= 0) return z.name;
	return dflt;
}

function free_subnet() {
	let used = [];
	for (let i in (ubus_call('network.interface', 'dump')?.interface ?? []))
		for (let a in (i['ipv4-address'] ?? [])) push(used, a);
	for (let c in ['192.168.77', '192.168.78', '192.168.79', '10.77.77', '10.78.78']) {
		let hit = false;
		for (let a in used) {
			const m = min(24, a.mask);
			if (net_of(a.address, m) == net_of(c + '.1', m)) hit = true;
		}
		if (!hit) return c;
	}
	return '10.79.79';
}

function guest_remove() {
	for (let i in sections('wireless', 'wifi-iface')) if (index(i['.name'], GUEST_PREFIX) == 0) ctx.delete('wireless', i['.name']);
	ctx.delete('network', 'vpnhub_guest_dev');
	ctx.delete('network', 'vpnhub_guest');
	ctx.delete('dhcp', 'vpnhub_guest');
	for (let s in ['vpnhub_guest_zone', 'vpnhub_guest_wan', 'vpnhub_guest_dhcp', 'vpnhub_guest_dns', 'vpnhub_guest_inc']) ctx.delete('firewall', s);
}

function guest_write(g) {
	guest_remove();
	if (!g.enabled) return;
	const net = split(g.cidr, '/')[0], base = join('.', slice(split(net, '.'), 0, 3));
	const put = (config, section, kind, opts) => {
		ctx.set(config, section, kind);
		for (let k in opts) ctx.set(config, section, k, opts[k]);
	};
	put('network', 'vpnhub_guest_dev', 'device', { name: 'br-vhguest', type: 'bridge', bridge_empty: '1' });
	put('network', 'vpnhub_guest', 'interface', { device: 'br-vhguest', proto: 'static', ipaddr: base + '.1', netmask: '255.255.255.0' });
	put('dhcp', 'vpnhub_guest', 'dhcp', { interface: 'vpnhub_guest', start: '20', limit: '200', leasetime: '2h' });
	put('firewall', 'vpnhub_guest_zone', 'zone', { name: 'vhguest', network: ['vpnhub_guest'], input: 'REJECT', output: 'ACCEPT', forward: 'REJECT' });
	put('firewall', 'vpnhub_guest_wan', 'forwarding', { src: 'vhguest', dest: zone_of(wan_name(), 'wan') });
	put('firewall', 'vpnhub_guest_dhcp', 'rule', { name: 'VPN-HUB guest DHCP', src: 'vhguest', proto: 'udp', dest_port: '67', target: 'ACCEPT', family: 'ipv4' });
	put('firewall', 'vpnhub_guest_dns', 'rule', { name: 'VPN-HUB guest DNS', src: 'vhguest', proto: ['tcp', 'udp'], dest_port: '53', target: 'ACCEPT' });
	// sing-box takes TCP by a redirect to the router itself, which this
	// zone's input would turn away.
	put('firewall', 'vpnhub_guest_inc', 'include', { type: 'nftables', path: SHARE + '/guest.nft', position: 'chain-pre', chain: 'input_vhguest' });
	for (let r in sections('wireless', 'wifi-device')) {
		if (band_of(r) == '6g' && !wpa3()) continue;
		put('wireless', GUEST_PREFIX + r['.name'], 'wifi-iface', {
			device: r['.name'], mode: 'ap', network: 'vpnhub_guest', ssid: g.ssid, isolate: '1',
			encryption: band_of(r) == '6g' ? 'sae' : g.encryption
		});
		if (g.encryption != 'none') ctx.set('wireless', GUEST_PREFIX + r['.name'], 'key', g.key);
	}
}

function guest_save(a) {
	let g = guest_conf();
	for (let k in ['ssid', 'key', 'encryption', 'mode']) if (a[k] != null) g[k] = a[k];
	if (a.enabled != null) g.enabled = flag(a.enabled);
	if (index(['direct', 'split', 'vpn'], g.mode) < 0) bad('上網方式無效');
	if (g.enabled) {
		if (index(encryptions('2g'), g.encryption) < 0) bad('這部路由器不支援這種加密方式');
		check_ssid(g.ssid);
		check_key(g.key, g.encryption);
		if (!g.cidr) g.cidr = free_subnet() + '.0/24';
	}
	ctx.set('vpnhub_client', 'guest', 'guest');
	for (let k in ['ssid', 'key', 'encryption', 'mode', 'cidr']) set_or_delete('vpnhub_client', 'guest', k, g[k]);
	ctx.set('vpnhub_client', 'guest', 'enabled', g.enabled ? '1' : '0');
	guest_write(g);
	for (let c in ['vpnhub_client', 'network', 'dhcp', 'firewall', 'wireless']) ctx.commit(c);
}

function op_guest(a) {
	if (!has_wifi()) bad('這部路由器沒有 Wi-Fi');
	if (pending()) fail('409 Conflict', '上一次更改還未確認，請稍等');
	guest_save(a);
	bg(`sleep 1; ${apply_configs(['network', 'wireless', 'dhcp', 'firewall'])}; ${CLIENT} apply`);
	reply('200 OK', { ok: true });
}

// ---- LAN devices: names, modes, pause, schedule, usage ----

function dev_section(mac) { return 'd_' + replace(mac, /:/g, ''); }

function lan_table() {
	const dev = lan_info().dev;
	let t = {};
	const get = (mac) => (t[mac] ??= { mac, ip: '', hostname: '', online: false, ips: [] });
	const leases = readfile(ctx.get('dhcp', '@dnsmasq[0]', 'leasefile') ?? '/tmp/dhcp.leases') ?? '';
	for (let l in split(leases, '\n')) {
		const f = split(l, ' ');
		if (length(f) < 4 || !match(lc(f[1]), mac_re)) continue;
		const d = get(lc(f[1]));
		d.ip = f[2];
		push(d.ips, f[2]);
		if (f[3] != '*') d.hostname = f[3];
	}
	for (let l in slice(split(readfile('/proc/net/arp') ?? '', '\n'), 1)) {
		const f = split(trim(l), /[ \t]+/);
		if (length(f) < 6 || f[5] != dev || f[2] == '0x0' || f[3] == '00:00:00:00:00:00') continue;
		const d = get(lc(f[3]));
		d.ip = f[0];
		d.online = true;
		push(d.ips, f[0]);
	}
	for (let l in split(run('ip -6 neigh show dev ' + q(dev)).out, '\n')) {
		const m = match(l, /^([0-9a-f:]+) .*lladdr ([0-9a-f:]{17})/);
		if (m && t[m[2]]) push(t[m[2]].ips, m[1]);
	}
	return t;
}

// What is on this router's own Wi-Fi: mac -> { band, signal }.
function wifi_clients() {
	let out = {};
	for (let dev in (ubus_call('iwinfo', 'devices')?.devices ?? [])) {
		const f = ubus_call('iwinfo', 'info', { device: dev })?.frequency ?? 0;
		const band = f >= 5925 ? '6g' : f >= 4900 ? '5g' : f > 0 ? '2g' : '';
		for (let c in (ubus_call('iwinfo', 'assoclist', { device: dev })?.results ?? []))
			if (c.mac) out[lc(c.mac)] = { band, signal: c.signal ?? 0 };
	}
	return out;
}

function minutes(s) {
	const m = match(s ?? '', /^([0-9]{1,2}):([0-9]{2})$/);
	return m && +m[1] < 24 && +m[2] < 60 ? int(m[1], 10) * 60 + int(m[2], 10) : null;
}

// Blocked now by its own schedule? Days are those the block starts on.
function scheduled(s, now) {
	if (!flag(s.schedule)) return false;
	const from = minutes(s.sched_from), to = minutes(s.sched_to), days = as_list(s.sched_days);
	if (from == null || to == null || from == to) return false;
	const m = now.hour * 60 + now.min, wday = now.wday % 7, prev = (wday + 6) % 7;
	const on = (d) => index(days, '' + d) >= 0;
	if (from < to) return on(wday) && m >= from && m < to;
	return (on(wday) && m >= from) || (on(prev) && m < to);
}
function paused(s) {
	if (!flag(s.paused)) return false;
	const until = int(s.paused_until ?? '0');
	return until == 0 || until > time();
}

function blocked_macs() {
	const now = local_now();
	let out = [];
	for (let s in sections('vpnhub_client', 'device'))
		if (match(s.mac ?? '', mac_re) && (paused(s) || scheduled(s, now))) push(out, s.mac);
	return sort(out);
}

// Our own nftables table: who is paused, and a byte counter per device.
// fw4 reloads only replace fw4's own table.
function nft_apply(input) {
	const f = RUN + '/lan.nft';
	system('mkdir -p ' + RUN);
	writefile(f, input);
	return ok('nft -f ' + f);
}
const PRIVATE4 = '{ 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16, 224.0.0.0/4 }';

function nft_table() {
	const dev = lan_info().dev;
	const macs = blocked_macs();
	return nft_apply(`table inet vpnhub_lan {}
delete table inet vpnhub_lan
table inet vpnhub_lan {
	set paused { type ether_addr; ${length(macs) ? 'elements = { ' + join(', ', macs) + ' }' : ''} }
	set up { type ether_addr; size 1024; flags dynamic; counter; }
	set down4 { type ipv4_addr; size 1024; flags dynamic; counter; }
	set down6 { type ipv6_addr; size 2048; flags dynamic; counter; }
	chain pre {
		type filter hook prerouting priority raw; policy accept;
		iifname != "${dev}" return
		ether saddr @paused fib daddr type != { local, broadcast, multicast } drop
		ip daddr != ${PRIVATE4} update @up { ether saddr counter }
		ip6 daddr 2000::/3 update @up { ether saddr counter }
	}
	chain post {
		type filter hook postrouting priority 300; policy accept;
		oifname != "${dev}" return
		ip saddr != ${PRIVATE4} update @down4 { ip daddr counter }
		ip6 saddr 2000::/3 update @down6 { ip6 daddr counter }
	}
}
`);
}

function nft_paused() {
	const macs = blocked_macs(), key = join(' ', macs);
	if (!ok('nft list table inet vpnhub_lan')) return nft_table();
	if ((readfile(RUN + '/paused') ?? '') == key) return true;
	writefile(RUN + '/paused', key);
	return nft_apply('flush set inet vpnhub_lan paused\n' + (length(macs) ? `add element inet vpnhub_lan paused { ${join(', ', macs)} }\n` : ''));
}

const USAGE_RUN = RUN + '/usage.json', USAGE_KEEP = CONF + '/usage.json';

function counters(set) {
	let out = {};
	for (let m in (match(run('nft list set inet vpnhub_lan ' + set).out, /([0-9a-f.:]+) counter packets [0-9]+ bytes ([0-9]+)/g) ?? []))
		out[m[1]] = int(m[2]);
	return out;
}

// Adds what the counters gained since the last look to today's totals.
function usage_collect(table) {
	let u = read_json(USAGE_RUN, null);
	if (!u) { u = read_json(USAGE_KEEP, {}); u.last = {}; u.saved = time(); }
	u.days ??= {};
	u.last ??= {};
	let owner = {};
	for (let mac in table) for (let ip in table[mac].ips) owner[ip] = mac;
	const today = day_key(local_now());
	let day = (u.days[today] ??= {});
	let next = {};
	for (let set in ['up', 'down4', 'down6']) {
		const now = counters(set), was = u.last[set] ?? {};
		next[set] = now;
		for (let k in now) {
			const gain = now[k] >= (was[k] ?? 0) ? now[k] - (was[k] ?? 0) : now[k];
			const mac = set == 'up' ? k : owner[k];
			if (!mac || !gain) continue;
			day[mac] ??= [0, 0];
			day[mac][set == 'up' ? 0 : 1] += gain;
		}
	}
	u.last = next;
	const all = sort(keys(u.days));
	for (let i = 0; i < length(all) - 31; i++) delete u.days[all[i]];
	write_json(USAGE_RUN, u);
	// The flash is written four times a day at most.
	if (time() - (u.saved ?? 0) > 21600) {
		u.saved = time();
		write_json(USAGE_RUN, u);
		write_json(USAGE_KEEP, { days: u.days });
	}
	return u;
}

function usage_of(u, mac, today) {
	let r = { today: [0, 0], month: [0, 0] };
	const month = substr(today, 0, 7);
	for (let d in (u.days ?? {})) {
		const v = u.days[d][mac];
		if (!v || substr(d, 0, 7) != month) continue;
		r.month[0] += v[0]; r.month[1] += v[1];
		if (d == today) r.today = v;
	}
	return r;
}

function rules_json() {
	let j = { multi_hop: match(readfile(CONF + '/sing-box.json') ?? '', /"tag": *"hop"/) != null };
	for (let k in ['proxy', 'direct', 'hop']) j[k] = as_list(cfg(k + '_domain'));
	return j;
}

function lan_json() {
	let t = lan_table();
	const u = usage_collect(t), today = day_key(local_now()), now = local_now(), dflt = cfg('default_mode', 'split');
	const air = wifi_clients();
	let out = [], known = {}, fixed = {};
	for (let h in sections('dhcp', 'host')) if (h.ip) for (let m in as_list(h.mac)) fixed[lc(m)] = h.ip;
	for (let s in sections('vpnhub_client', 'device')) {
		const mac = s.mac ?? '';
		if (!match(mac, mac_re)) continue;
		known[mac] = s;
		t[mac] ??= { mac, ip: '', hostname: '', online: false, ips: [] };
	}
	for (let mac in t) {
		if (air[mac]) t[mac].online = true;
		const s = known[mac] ?? {}, use = usage_of(u, mac, today);
		push(out, {
			mac, ip: t[mac].ip, name: s.name ?? t[mac].hostname, hostname: t[mac].hostname, online: t[mac].online,
			mode: s.mode ?? (known[mac] && s.name == null ? 'split' : dflt),
			paused: paused(s), paused_until: paused(s) ? int(s.paused_until ?? '0') : 0, blocked: paused(s) || scheduled(s, now),
			schedule: s.sched_from ? { enabled: flag(s.schedule), days: map(as_list(s.sched_days), (d) => int(d)), from: s.sched_from, to: s.sched_to } : null,
			fixed_ip: fixed[mac] ?? '', wifi: air[mac] ?? null, usage: use
		});
	}
	return { devices: out, rules: rules_json(), default_mode: dflt };
}

function restart_vpn_rules() { bg(`${CLIENT} apply`); }

// Forget a paused device's open connections, where the kernel lets us.
function drop_connections(mac) {
	for (let ip in (lan_table()[mac]?.ips ?? []))
		if (ip4(ip) != null) ok(`echo ${ip} > /proc/net/nf_conntrack`);
}

// Always the same address for a device: its DHCP reservation.
function fix_ip(mac, ip) {
	let have = null;
	for (let h in sections('dhcp', 'host')) if (index(map(as_list(h.mac), (m) => lc(m)), mac) >= 0) have = h['.name'];
	if (ip) {
		have ??= 'vpnhub_host_' + replace(mac, /:/g, '');
		if (!ctx.get('dhcp', have)) {
			ctx.set('dhcp', have, 'host');
			ctx.set('dhcp', have, 'mac', mac);
		}
		ctx.set('dhcp', have, 'ip', ip);
	} else if (have) ctx.delete('dhcp', have);
	ctx.commit('dhcp');
	bg('/etc/init.d/dnsmasq reload');
}

function op_device_net(a) {
	const mac = lc(replace(a.mac ?? '', /-/g, ':'));
	if (!match(mac, mac_re)) bad('裝置地址無效');
	if (a.fixed_ip != null) {
		const ip = a.fixed_ip === true ? lan_table()[mac]?.ip : a.fixed_ip, lan = lan_info();
		if (ip && (ip4(ip) == null || net_of(ip, lan.mask) != net_of(lan.ip, lan.mask) || ip == lan.ip)) bad(`IP 要在 ${lan.ip}/${lan.mask} 之內`);
		if (a.fixed_ip === true && !ip) bad('這部裝置現在沒有 IP');
		for (let h in sections('dhcp', 'host')) if (ip && h.ip == ip && index(map(as_list(h.mac), (m) => lc(m)), mac) < 0) bad('這個 IP 已經固定給另一部裝置');
		fix_ip(mac, ip || null);
		if (a.paused == null && !exists(a, 'schedule')) reply('200 OK', { ok: true });
	}
	const s = dev_section(mac);
	if (!ctx.get('vpnhub_client', s)) {
		ctx.set('vpnhub_client', s, 'device');
		ctx.set('vpnhub_client', s, 'mac', mac);
		// Saved for the pause only: it keeps the way it goes out now.
		ctx.set('vpnhub_client', s, 'mode', cfg('default_mode', 'split'));
	}
	if (a.paused != null) {
		const until = int(a.minutes ?? 0) > 0 ? time() + int(a.minutes) * 60 : 0;
		set_or_delete('vpnhub_client', s, 'paused', flag(a.paused) ? '1' : null);
		set_or_delete('vpnhub_client', s, 'paused_until', flag(a.paused) && until ? '' + until : null);
	}
	if (exists(a, 'schedule')) {
		const c = a.schedule;
		if (c == null) for (let k in ['schedule', 'sched_from', 'sched_to', 'sched_days']) ctx.delete('vpnhub_client', s, k);
		else {
			if (minutes(c.from) == null || minutes(c.to) == null || c.from == c.to) bad('時間無效');
			const days = filter(map(c.days ?? [], (d) => int(d)), (d) => d >= 0 && d < 7);
			if (flag(c.enabled) && !length(days)) bad('請最少選一日');
			ctx.set('vpnhub_client', s, 'schedule', flag(c.enabled) ? '1' : '0');
			ctx.set('vpnhub_client', s, 'sched_from', c.from);
			ctx.set('vpnhub_client', s, 'sched_to', c.to);
			set_or_delete('vpnhub_client', s, 'sched_days', join(' ', days));
		}
	}
	if (a.tz_offset != null) ctx.set('vpnhub_client', 'main', 'tz_offset', '' + int(a.tz_offset));
	ctx.commit('vpnhub_client');
	nft_paused();
	if (index(blocked_macs(), mac) >= 0) drop_connections(mac);
	reply('200 OK', { ok: true });
}

// The mode for devices that join from now on; those seen so far keep theirs.
function op_default_mode(a) {
	if (index(['global', 'split', 'direct', 'hop'], a.mode) < 0) bad('上網方式無效');
	const was = cfg('default_mode', 'split');
	if (a.mode == was) reply('200 OK', { ok: true });
	for (let mac in lan_table()) {
		const s = dev_section(mac);
		if (ctx.get('vpnhub_client', s, 'mode')) continue;
		ctx.set('vpnhub_client', s, 'device');
		ctx.set('vpnhub_client', s, 'mac', mac);
		ctx.set('vpnhub_client', s, 'mode', was);
	}
	ctx.set('vpnhub_client', 'main', 'default_mode', a.mode);
	ctx.commit('vpnhub_client');
	restart_vpn_rules();
	reply('200 OK', { ok: true });
}

// ---- well-known services, one tap ----

function op_services(method, a) {
	const list = read_json(SHARE + '/services.json', []);
	let set = {};
	for (let v in as_list(cfg('service'))) { const p = split(v, '='); set[p[0]] = p[1]; }
	if (method == 'POST') {
		if (!length(filter(list, (s) => s.id == a.id))) bad('找不到這個服務');
		if (a.target == null || a.target == 'none') delete set[a.id];
		else if (index(['proxy', 'direct', 'hop'], a.target) >= 0) set[a.id] = a.target;
		else bad('設定無效');
		set_or_delete('vpnhub_client', 'main', 'service', map(sort(keys(set)), (k) => k + '=' + set[k]));
		ctx.commit('vpnhub_client');
		restart_vpn_rules();
	}
	reply('200 OK', { services: map(list, (s) => ({ id: s.id, name: s.name, target: set[s.id] ?? 'none' })), multi_hop: rules_json().multi_hop });
}

// ---- ports: forwards to a device, and ports open on the router ----

const PORT_PREFIX = 'vpnhub_port_';

function port_range(s) {
	const m = match(trim('' + (s ?? '')), /^([0-9]{1,5})([-:]([0-9]{1,5}))?$/);
	if (!m) return null;
	const a = int(m[1], 10), b = m[3] ? int(m[3], 10) : a;
	return a >= 1 && b <= 65535 && a <= b ? [a, b] : null;
}
function range_str(r) { return r[0] == r[1] ? '' + r[0] : r[0] + '-' + r[1]; }
function protos(v) {
	const l = as_list(v ?? 'tcp udp');
	if (index(l, 'tcpudp') >= 0 || index(l, 'all') >= 0) return ['tcp', 'udp'];
	return filter(['tcp', 'udp'], (p) => index(l, p) >= 0);
}

// Everything from outside that no other rule wants, to one device. It must be
// the last one, or the forwards after it would never be asked.
function dmz_json() {
	const d = ctx.get_all('firewall', 'vpnhub_dmz');
	return { enabled: d != null, ip: d?.dest_ip ?? '' };
}
function dmz_write(ip) {
	ctx.delete('firewall', 'vpnhub_dmz');
	if (!ip) return;
	ctx.set('firewall', 'vpnhub_dmz', 'redirect');
	const o = { name: 'VPN-HUB DMZ', src: zone_of(wan_name(), 'wan'), dest: zone_of('lan', 'lan'), proto: 'all', family: 'ipv4', target: 'DNAT', dest_ip: ip };
	for (let k in o) ctx.set('firewall', 'vpnhub_dmz', k, o[k]);
}

function ports_json() {
	let out = [];
	const wan = zone_of(wan_name(), 'wan');
	for (let kind in ['redirect', 'rule'])
		for (let s in sections('firewall', kind)) {
			if (s.src != wan || index(s['.name'], 'vpnhub_guest_') == 0) continue;
			const ours = index(s['.name'], PORT_PREFIX) == 0, forward = kind == 'redirect';
			if (forward ? (s.target ?? 'DNAT') != 'DNAT' || !s.src_dport : s.target != 'ACCEPT' || s.dest || !s.dest_port) continue;
			// OpenWrt's own rules (DHCP renewal and the like) are not ports people opened.
			if (!ours && !forward && index(['68', '546'], '' + s.dest_port) >= 0) continue;
			push(out, {
				id: s['.name'], kind: forward ? 'forward' : 'open', name: s.name ?? '', proto: join(' ', protos(s.proto)),
				port: replace('' + (forward ? s.src_dport : s.dest_port), ':', '-'), ip: s.dest_ip ?? '',
				to_port: forward ? replace('' + (s.dest_port ?? s.src_dport), ':', '-') : '', enabled: s.enabled != '0', managed: ours
			});
		}
	const w = wan_info();
	return { ports: out, wan_ip: w.ip, public: w.public, dmz: dmz_json() };
}

function op_dmz(method, a) {
	if (method == 'POST') {
		if (flag(a.enabled)) {
			const lan = lan_info();
			if (cfg('mode') == 'server') bad('這部路由器正在做伺服器，外面的連線要到路由器本身，不可以同時用 DMZ');
			if (ip4(a.ip) == null || net_of(a.ip, lan.mask) != net_of(lan.ip, lan.mask) || a.ip == lan.ip) bad(`裝置 IP 要是 ${lan.ip}/${lan.mask} 內的一部裝置`);
			const mac = lc(a.mac ?? '');
			if (match(mac, mac_re)) fix_ip(mac, a.ip);
			dmz_write(a.ip);
		} else dmz_write(null);
		ctx.commit('firewall');
		system('/etc/init.d/firewall reload >/dev/null 2>&1');
	}
	reply('200 OK', dmz_json());
}

function op_ports(method, a) {
	if (method == 'GET') reply('200 OK', ports_json());
	if (a.delete) {
		if (index(a.delete, PORT_PREFIX) != 0 || !ctx.get('firewall', a.delete)) bad('找不到這條規則');
		ctx.delete('firewall', a.delete);
	} else {
		const forward = a.kind == 'forward';
		if (!forward && a.kind != 'open') bad('類型無效');
		const p = port_range(a.port), pr = protos(a.proto);
		if (!p) bad('端口要在 1 至 65535 之間，或者一個範圍，例如 5000-5010');
		if (!length(pr)) bad('請揀 TCP 或 UDP');
		let id = a.id;
		if (id && index(id, PORT_PREFIX) != 0) bad('找不到這條規則');
		// Two rules for one port: only the first would ever work.
		for (let o in ports_json().ports) {
			const r = port_range(o.port);
			if (o.id == id || !r || r[0] > p[1] || r[1] < p[0] || !length(filter(pr, (x) => index(o.proto, x) >= 0))) continue;
			bad(`端口 ${o.port} 已經有規則「${o.name || o.id}」`);
		}
		let to = null;
		if (forward) {
			const lan = lan_info();
			if (ip4(a.ip) == null || net_of(a.ip, lan.mask) != net_of(lan.ip, lan.mask) || a.ip == lan.ip) bad(`裝置 IP 要是 ${lan.ip}/${lan.mask} 內的一部裝置`);
			to = a.to_port ? port_range(a.to_port) : p;
			if (!to || to[1] - to[0] != p[1] - p[0]) bad('內部端口無效，範圍要同外部端口一樣長');
		}
		if (id) ctx.delete('firewall', id);
		id ??= PORT_PREFIX + random_hex(4);
		ctx.set('firewall', id, forward ? 'redirect' : 'rule');
		let o = { name: plain_text('' + (a.name ?? ''), 60) || (forward ? 'forward ' : 'open ') + range_str(p), src: zone_of(wan_name(), 'wan'), proto: pr };
		if (forward) {
			o = { ...o, target: 'DNAT', family: 'ipv4', dest: zone_of('lan', 'lan'), src_dport: range_str(p), dest_ip: a.ip, dest_port: range_str(to) };
			// The device must keep its address, or the port leads nowhere.
			const mac = lc(a.mac ?? '');
			if (match(mac, mac_re)) {
				fix_ip(mac, a.ip);
			}
		} else o = { ...o, target: 'ACCEPT', dest_port: range_str(p) };
		for (let k in o) ctx.set('firewall', id, k, o[k]);
		if (a.enabled != null && !flag(a.enabled)) ctx.set('firewall', id, 'enabled', '0');
		if (dmz_json().enabled) dmz_write(dmz_json().ip);
	}
	ctx.commit('firewall');
	system('/etc/init.d/firewall reload >/dev/null 2>&1');
	reply('200 OK', ports_json());
}

// ---- DDNS ----

const DDNS_KEYS = ['provider', 'domain', 'zone', 'username', 'server', 'url'];

function op_ddns(method, a) {
	if (method == 'POST') {
		ctx.set('vpnhub_client', 'ddns', 'ddns');
		for (let k in DDNS_KEYS) if (a[k] != null) set_or_delete('vpnhub_client', 'ddns', k, trim('' + a[k]));
		// Left empty: the saved secret stays.
		for (let k in ['token', 'password']) if (a[k]) ctx.set('vpnhub_client', 'ddns', k, trim('' + a[k]));
		if (a.enabled != null) ctx.set('vpnhub_client', 'ddns', 'enabled', flag(a.enabled) ? '1' : '0');
		if (a.ipv6 != null) ctx.set('vpnhub_client', 'ddns', 'ipv6', flag(a.ipv6) ? '1' : '0');
		ctx.commit('vpnhub_client');
		if (ctx.get('vpnhub_client', 'ddns', 'enabled') == '1') run(`${CLIENT} ddns update force`);
	}
	const s = ctx.get_all('vpnhub_client', 'ddns') ?? {};
	let j = {};
	for (let k in DDNS_KEYS) j[k] = s[k] ?? '';
	j.provider = j.provider || 'cloudflare';
	j.has_token = !!s.token;
	j.has_password = !!s.password;
	j.v6 = flag(s.ipv6);
	let st = {};
	try { st = json(run(`${CLIENT} ddns status --json`).out) ?? {}; } catch (e) {}
	reply('200 OK', { ...j, enabled: flag(s.enabled), ipv4: st.ipv4 ?? '', ipv6: st.ipv6 ?? '', checked_at: st.checked_at ?? 0, updated_at: st.updated_at ?? 0, message: st.message ?? '', error: st.error ?? '' });
}

// ---- diagnosis: where does the internet stop? ----

const DIAG = RUN + '/diagnose.json';

function diagnose_run() {
	system('mkdir -p ' + RUN);
	let steps = [], d = { state: 'running', started: time(), steps };
	const step = (id, name, good, detail) => { push(steps, { id, name, ok: good, detail }); write_json(DIAG, d); return good; };
	const done = (code, title, text, fixes) => {
		d.state = 'done';
		d.verdict = { ok: code == 'ok', code, title, text, fixes };
		write_json(DIAG, d);
	};
	write_json(DIAG, d);

	const w = wan_info();
	const proto = w.proto == 'pppoe' ? 'PPPoE' : uc(w.proto ?? '');
	if (!step('link', '寬頻接駁', w.present && w.link && w.up, !w.present ? '沒有設定 WAN' : !w.link ? '網線沒有訊號' : !w.up ? `未取得地址（${proto}）` : `${proto} ${w.ip}`)) {
		if (w.present && !w.link) return done('cable', '寬頻線未接好', '路由器的 WAN 插口沒有訊號。檢查網線是否插好、寬頻機是否開著。', ['wan']);
		if (w.proto == 'pppoe') return done('pppoe', '寬頻登入失敗', '路由器撥號未成功。檢查寬頻用戶名和密碼，或者重新啟動寬頻機。', ['wan', 'reboot']);
		return done('wan', '寬頻未連接', '路由器向寬頻機拿不到地址。重新啟動寬頻機，等兩分鐘再試。', ['wan', 'reboot']);
	}
	// -I keeps these out of the tunnel.
	const dev = q(w.dev), ping = (ip) => ok(`ping -c 2 -W 2 -I ${dev} ${ip}`);
	if (w.gateway) step('gateway', '寬頻機', ping(w.gateway), w.gateway);
	const net = ok(`ping -c 2 -W 2 -I ${dev} 223.5.5.5 || ping -c 2 -W 2 -I ${dev} 1.1.1.1 || ping -c 2 -W 2 -I ${dev} 8.8.8.8`) || ok(`${CLIENT} online`);
	if (!step('internet', '互聯網', net, net ? '連得到' : '連不到'))
		return done('isp', '寬頻商斷網', '路由器連到寬頻機，但出不到互聯網。通常是寬頻商的問題，可以重新啟動寬頻機，或者聯絡寬頻商。', ['wan', 'reboot']);
	const name = (server) => ok(`nslookup www.qq.com ${server} || nslookup www.cloudflare.com ${server}`);
	const dns = name('127.0.0.1');
	if (!step('dns', '域名解析（DNS）', dns, dns ? '正常' : join('、', w.dns) || '沒有 DNS')) {
		return done('dns', 'DNS 出問題', '路由器上到網，但查不到網站地址，所以打不開網頁。可以改用公共 DNS。', ['dns', 'service']);
	}
	if (!has_vpn()) return done('ok', '網絡正常', '寬頻和 DNS 都正常。這部路由器未導入訂閱，所以未有 VPN。', []);
	if (cfg('enabled', '1') == '0') return done('ok', '網絡正常', '寬頻和 DNS 都正常。路由器的 VPN 是關閉的。', ['vpn_on']);
	const own = own_vpn(), hub = own ? '200' : trim(run(`${CLIENT} hub-test`).out);
	const hub_ok = hub == '200';
	const why = { '404': '訂閱已失效', '403': '用戶已停用或到期', '6': '找不到主機的網域', '7': '主機拒絕連接', '28': '主機沒有回應', '60': '主機的證書不受信任', '90': '主機的證書有變' };
	if (!own) step('hub', 'VPN 主機', hub_ok, hub_ok ? '連得到' : why[hub] ?? `連不到（${hub}）`);
	const running = ok('pidof sing-box');
	if (!step('service', '路由器的 VPN', running, running ? '運行中' : '沒有運行'))
		return done('service', 'VPN 沒有運行', '路由器的 VPN 程式停了，重新啟動就可以。', ['service', 'update']);
	run(`${CLIENT} check`);
	const st = read_json(RUN + '/state.json', {});
	const good = length(filter(st.nodes ?? [], (n) => n.delay >= 0)), all = length(filter(st.nodes ?? [], (n) => n.tested !== false));
	if (!step('lines', '線路', good > 0, `${good} / ${all} 條用得`)) {
		if (hub == '404' || hub == '403') return done('sub', why[hub], '請向管理員拿新的連結，再在「進階」導入。', []);
		if (own) return done('hub', '連不到 VPN', '寬頻正常，但這個 VPN 沒有回應。可以選另一個地點，或者暫時關閉 VPN 直接上網。', ['update', 'vpn_off']);
		if (hub_ok) return done('blocked', '線路全部被封', '主機開著，但每條線路都連不到，可能是端口被封。更新訂閱會請主機換端口。', ['update']);
		return done('hub', '連不到 VPN 主機', '寬頻正常，但主機沒有回應。可能是主機關機、斷網，或者 IP 被封。可以暫時關閉 VPN 直接上網。', ['update', 'vpn_off']);
	}
	const via = ok('curl -fsS -m 10 -o /dev/null https://www.gstatic.com/generate_204');
	if (!step('via', '經 VPN 上網', via, via ? '正常' : '打不開網站'))
		return done('via', '經 VPN 上不到網', '線路連得到，但經它打不開網站。可以換一條線路，或者重新啟動 VPN。', ['service', 'update', 'vpn_off']);
	return done('ok', '一切正常', '寬頻、DNS、主機和線路都正常。如果只是某一部裝置有問題，可以重新連接它的 Wi-Fi。', []);
}

function op_fix(a) {
	switch (a.what) {
	case 'wan': bg(`sleep 1; ifup ${q(wan_name())}`); break;
	case 'dns': {
		const w = wan_name();
		ctx.set('network', w, 'peerdns', '0');
		ctx.set('network', w, 'dns', ['223.5.5.5', '1.1.1.1']);
		ctx.commit('network');
		bg('sleep 1; /etc/init.d/network reload; /etc/init.d/dnsmasq restart');
		break;
	}
	case 'service': bg('/etc/init.d/vpnhub-client restart'); break;
	case 'update': bg(`${CLIENT} update force; ${CLIENT} check`); break;
	case 'vpn_off': case 'vpn_on':
		ctx.set('vpnhub_client', 'main', 'enabled', a.what == 'vpn_on' ? '1' : '0');
		ctx.commit('vpnhub_client');
		bg('/etc/init.d/vpnhub-client reload');
		break;
	case 'reboot': bg('sleep 2; reboot'); break;
	default: bad('不支援的修復');
	}
	reply('202 Accepted', { ok: true });
}

// ---- backup: settings by meaning, so another router model can take them ----

function backup_json() {
	let c = { main: {}, devices: [] };
	for (let k, v in (ctx.get_all('vpnhub_client', 'main') ?? {})) if (substr(k, 0, 1) != '.' && k != 'router_id') c.main[k] = v;
	const plain = (s) => { let o = {}; for (let k in s) if (substr(k, 0, 1) != '.') o[k] = s[k]; return o; };
	for (let s in sections('vpnhub_client', 'device')) push(c.devices, plain(s));
	// Client or server is this router's own matter.
	delete c.main.mode;
	for (let k in ['ddns', 'guest', 'notify', 'reboot']) { const s = ctx.get_all('vpnhub_client', k); if (s) c[k] = plain(s); }
	const own = read_json(CONF + '/own.json', null);
	if (own) c.own = own;
	let wifi = [];
	for (let r in wifi_json().radios) if (r.ssid) push(wifi, { band: r.band, enabled: r.enabled, ssid: r.ssid, key: r.key, encryption: r.encryption, hidden: r.hidden, channel: r.channel, htmode: r.htmode, country: r.country });
	let hosts = [];
	for (let h in sections('dhcp', 'host')) if (h.mac && h.ip) push(hosts, { mac: as_list(h.mac)[0], ip: h.ip, name: h.name ?? '' });
	return {
		vpnhub_router_backup: 1, time: time(), name: ctx.get('system', '@system[0]', 'hostname') ?? 'OpenWrt',
		model: trim(readfile('/tmp/sysinfo/model') ?? ''), client: c, wifi, hosts, ports: filter(ports_json().ports, (p) => p.managed)
	};
}

function op_restore(a) {
	const b = a.backup;
	if (type(b) != 'object' || b.vpnhub_router_backup != 1 || type(b.client) != 'object') bad('這不是路由器備份');
	if (pending()) fail('409 Conflict', '上一次更改還未確認，請稍等');
	const p = has_wifi() && length(b.wifi ?? []) ? begin_change('restore', ['wireless']) : null;
	if (p) {
		let used = {};
		for (let r in sections('wireless', 'wifi-device')) {
			const band = band_of(r), w = filter(b.wifi, (x) => x.band == band)[used[band] ?? 0] ?? filter(b.wifi, (x) => x.band == band)[0];
			if (!w) continue;
			used[band] = (used[band] ?? 0) + 1;
			const caps = radio_caps(r), enc = index(encryptions(band), w.encryption) >= 0 ? w.encryption : 'psk2';
			set_radio({
				id: r['.name'], enabled: w.enabled, ssid: w.ssid, key: w.key, encryption: enc, hidden: w.hidden,
				channel: index(map(caps.channels, (c) => '' + c), w.channel) >= 0 ? w.channel : 'auto',
				htmode: index(caps.htmodes, w.htmode) >= 0 ? w.htmode : null, country: w.country || null
			});
		}
		ctx.commit('wireless');
	}
	const id = cfg('router_id'), mode = cfg('mode');
	for (let s in ['main', 'ddns', 'guest', 'notify', 'reboot']) ctx.delete('vpnhub_client', s);
	for (let s in sections('vpnhub_client', 'device')) ctx.delete('vpnhub_client', s['.name']);
	const put = (name, kind, o) => {
		ctx.set('vpnhub_client', name, kind);
		for (let k in o) if (match(k, /^[a-z0-9_]+$/) && index(['string', 'array', 'int'], type(o[k])) >= 0) set_or_delete('vpnhub_client', name, k, type(o[k]) == 'int' ? '' + o[k] : o[k]);
	};
	put('main', 'vpnhub', b.client.main ?? {});
	set_or_delete('vpnhub_client', 'main', 'mode', mode);
	if (type(b.client.own?.list) == 'array') write_json(CONF + '/own.json', b.client.own);
	else if (own_vpn()) ctx.delete('vpnhub_client', 'main', 'source');
	if (id) ctx.set('vpnhub_client', 'main', 'router_id', id);
	for (let d in (b.client.devices ?? [])) if (match(d.mac ?? '', mac_re)) put(dev_section(d.mac), 'device', d);
	for (let k in ['ddns', 'notify', 'reboot']) if (b.client[k]) put(k, k, b.client[k]);
	ctx.commit('vpnhub_client');
	const lan = lan_info(), in_lan = (ip) => ip4(ip) != null && net_of(ip, lan.mask) == net_of(lan.ip, lan.mask);
	for (let h in (b.hosts ?? [])) {
		if (!match(lc(h.mac ?? ''), mac_re) || !in_lan(h.ip)) continue;
		const s = 'vpnhub_host_' + replace(lc(h.mac), /:/g, '');
		ctx.set('dhcp', s, 'host'); ctx.set('dhcp', s, 'mac', lc(h.mac)); ctx.set('dhcp', s, 'ip', h.ip);
	}
	ctx.commit('dhcp');
	for (let s in [...sections('firewall', 'redirect'), ...sections('firewall', 'rule')]) if (index(s['.name'], PORT_PREFIX) == 0) ctx.delete('firewall', s['.name']);
	let skipped = 0;
	for (let o in (b.ports ?? [])) {
		const r = port_range(o.port), pr = protos(o.proto);
		if (!r || !length(pr) || (o.kind == 'forward' && !in_lan(o.ip))) { skipped++; continue; }
		const s = PORT_PREFIX + random_hex(4);
		ctx.set('firewall', s, o.kind == 'forward' ? 'redirect' : 'rule');
		ctx.set('firewall', s, 'name', plain_text('' + (o.name ?? ''), 60));
		ctx.set('firewall', s, 'src', zone_of(wan_name(), 'wan'));
		ctx.set('firewall', s, 'proto', pr);
		if (o.kind == 'forward') {
			for (let k, v in { target: 'DNAT', family: 'ipv4', dest: zone_of('lan', 'lan'), src_dport: range_str(r), dest_ip: o.ip, dest_port: '' + (o.to_port || range_str(r)) }) ctx.set('firewall', s, k, v);
		} else { ctx.set('firewall', s, 'target', 'ACCEPT'); ctx.set('firewall', s, 'dest_port', range_str(r)); }
		if (o.enabled === false) ctx.set('firewall', s, 'enabled', '0');
	}
	ctx.commit('firewall');
	if (b.client.guest && has_wifi() && !p) guest_save(b.client.guest);
	nft_paused();
	bg(`sleep 1; /etc/init.d/firewall reload; /etc/init.d/dnsmasq reload; ${CLIENT} update force; ${CLIENT} check`);
	reply('200 OK', { ok: true, skipped_ports: skipped, pending: p ? finish_change(p) : null });
}

// ---- notices ----

function op_notices(method, a) {
	if (method == 'POST') {
		if (a.clear) { write_json(NOTICES, []); reply('200 OK', { ok: true }); }
		const had = push_conf();
		ctx.set('vpnhub_client', 'notify', 'notify');
		if (index(['zh-Hant', 'zh-Hans', 'yue', 'en'], a.lang) >= 0) ctx.set('vpnhub_client', 'notify', 'lang', a.lang);
		if (a.service != null) {
			if (index(['', 'bark', 'ntfy', 'telegram'], a.service) < 0) bad('不支援這個通知服務');
			let target = trim('' + (a.target ?? ''));
			if (!target && a.service == had.service) target = had.target; // unchanged
			// A pasted address is fine: https://api.day.app/KEY/..., https://ntfy.sh/topic
			if (a.service != 'telegram') target = split(replace(target, /^https?:\/\/[^\/]+\//, ''), '/')[0];
			if (a.service && !match(target, a.service == 'telegram' ? /^[0-9]+:[A-Za-z0-9_-]+$/ : /^[A-Za-z0-9_-]{3,80}$/)) bad('通知服務的金鑰格式不對');
			if (a.service == 'telegram' && !match('' + (a.chat ?? had.chat), /^-?[0-9]+$/)) bad('請填寫 Telegram 的 Chat ID（數字）');
			set_or_delete('vpnhub_client', 'notify', 'service', a.service);
			set_or_delete('vpnhub_client', 'notify', 'target', a.service ? target : null);
			set_or_delete('vpnhub_client', 'notify', 'chat', a.service == 'telegram' ? '' + (a.chat ?? had.chat) : null);
		}
		if (type(a.kinds) == 'array') ctx.set('vpnhub_client', 'notify', 'kinds', join(' ', filter(a.kinds, (k) => index(NOTICE_KINDS, k) >= 0)) || 'none');
		ctx.commit('vpnhub_client');
		if (a.test) {
			const n = ctx.get('system', '@system[0]', 'hostname') ?? 'OpenWrt';
			if (!push_send(push_conf(), `路由器「${n}」`, '通知設定成功')) fail('502 Bad Gateway', '通知發送失敗，請檢查金鑰');
		}
		bg(`ucode ${SHARE}/router.uc beat`);
	}
	const p = push_conf();
	reply('200 OK', { notices: reverse(read_json(NOTICES, [])), push: { service: p.service, set: !!p.target, chat: p.chat, kinds: p.kinds } });
}

// Tells the hub this router is alive, so the hub can say when it is not.
function beat() {
	const p = push_conf();
	if (!cfg('sub_url') || cfg('mode') == 'server') return;
	const on = p.service && index(p.kinds, 'router') >= 0;
	if (!on && !stat(RUN + '/beating')) return;
	const j = sprintf('%J', {
		id: cfg('router_id', ''), name: ctx.get('system', '@system[0]', 'hostname') ?? 'OpenWrt',
		push: on ? { service: p.service, target: p.target, chat: p.chat, lang: p.lang } : null
	});
	writefile(RUN + '/beat.json', j);
	system('chmod 600 ' + RUN + '/beat.json');
	run(`${CLIENT} beat ${RUN}/beat.json`);
	if (on) writefile(RUN + '/beating', '1'); else unlink(RUN + '/beating');
}

// ---- first-time setup ----

function setup_state() { return read_json(SETUP, null); }

function root_password_set() {
	const m = match(readfile('/etc/shadow') ?? '', /^root:([^:]*):/);
	return m != null && length(m[1]) > 1;
}
function set_root_password(pw) {
	if (type(pw) != 'string' || length(pw) < 6 || length(pw) > 100 || !match(pw, /^[ -~]+$/)) bad('路由器密碼要最少 6 個英文字母、數字或符號');
	return ok(`printf '%s\\n%s\\n' ${q(pw)} ${q(pw)} | passwd root`);
}

function setup_ssid() {
	const mac = trim(readfile('/sys/class/net/' + lan_info().dev + '/address') ?? '') || random_hex(6);
	return 'VPN-HUB-Setup-' + uc(substr(replace(mac, /:/g, ''), -4));
}

// The bands to set up (6 GHz needs WPA3).
function setup_radios() {
	return map(filter(sections('wireless', 'wifi-device'), (r) => band_of(r) != '6g' || wpa3()), (r) => {
		const caps = radio_caps(r);
		return {
			id: r['.name'], band: band_of(r), enabled: true, channel: '' + (r.channel ?? 'auto'), htmode: r.htmode ?? '',
			channels: caps.channels, htmodes: caps.htmodes, encryptions: filter(encryptions(band_of(r)), (e) => e != 'none')
		};
	});
}

function setup_json() {
	const s = setup_state();
	if (!s) return { setup: false };
	const w = wan_info();
	return {
		setup: true, scope: s.scope, model: trim(readfile('/tmp/sysinfo/model') ?? ''), id: cfg('router_id', ''),
		name: ctx.get('system', '@system[0]', 'hostname') ?? 'OpenWrt', lan_ip: lan_info().ip,
		wan: { present: w.present, up: w.up, link: w.link, proto: w.proto, ip: w.ip, error: w.error },
		wifi: has_wifi(), wpa3: has_wifi() && wpa3(), radios: has_wifi() ? setup_radios() : [],
		configured: has_vpn(), password_set: root_password_set()
	};
}

function default_config(name) {
	for (let f in ['/rom/etc/config/' + name, SHARE + '/defaults/' + name])
		if (stat(f)?.size) { system(`cp ${f} /etc/config/${name}`); return true; }
	return false;
}

// Puts the network back to this board's defaults and opens the setup
// Wi-Fi; scope "all" also forgets VPN-HUB's settings and the password.
// The caller restarts the router.
function setup_enter(scope) {
	const w = wan_info(), keep = CONF + '/before-setup';
	system(`rm -rf ${keep} ${PENDING}`);
	if (scope == 'network') system(`mkdir -p ${keep}; chmod 700 ${keep}; cp /etc/config/network /etc/config/dhcp /etc/config/firewall ${keep}/; cp /etc/config/wireless ${keep}/`);
	const was_wifi = has_wifi();
	system('rm -f /etc/config/network; config_generate >/dev/null 2>&1');
	if (!stat('/etc/config/network')?.size) { system(`cp ${keep}/network /etc/config/network`); }
	default_config('dhcp');
	default_config('firewall');
	if (was_wifi) {
		system('cp /etc/config/wireless /tmp/wireless.was; rm -f /etc/config/wireless; wifi config >/dev/null 2>&1');
		if (!stat('/etc/config/wireless')?.size) system('cp /tmp/wireless.was /etc/config/wireless');
		unlink('/tmp/wireless.was');
	}
	for (let c in ['network', 'dhcp', 'firewall', 'wireless']) { ctx.unload(c); ctx.load(c); }

	// The default 192.168.1.1 is no good behind a router that uses it too.
	const lan = split(as_list(ctx.get('network', 'lan', 'ipaddr'))[0] ?? '192.168.1.1', '/')[0];
	if (w.ip && net_of(w.ip, 24) == net_of(lan, 24)) {
		const base = net_of(w.ip, 24) == net_of('192.168.8.1', 24) ? '192.168.9.1' : '192.168.8.1';
		ctx.set('network', 'lan', 'ipaddr', base);
		ctx.set('network', 'lan', 'netmask', '255.255.255.0');
	}
	ctx.commit('network');

	const st = { scope, since: time(), ssid: setup_ssid(), key: sprintf('%08d', int(random_hex(4), 16) % 100000000), wifi: false };
	for (let r in sections('wireless', 'wifi-device')) {
		if (band_of(r) == '6g') { ctx.set('wireless', r['.name'], 'disabled', '1'); continue; }
		set_radio({ id: r['.name'], enabled: true, ssid: st.ssid, key: st.key, encryption: 'psk2', hidden: false });
		st.wifi = true;
	}
	if (st.wifi) ctx.commit('wireless');

	if (scope == 'all') {
		// The server of this package too, with its users.
		system('[ -x /etc/init.d/vpnhub ] && { /etc/init.d/vpnhub stop; /etc/init.d/vpnhub disable; } >/dev/null 2>&1; rm -rf /etc/vpnhub');
		system(`rm -f ${CONF}/sing-box.json ${CONF}/events ${CONF}/app_tokens ${CONF}/usage.json ${CONF}/notices.json ${CONF}/known_devices ${CONF}/ddns.* ${CONF}/pending_server ${CONF}/cache.db ${CONF}/api_secret ${CONF}/own.json ${CONF}/own.prev.json ${CONF}/region ${CONF}/geosite-cn.srs ${CONF}/geoip-cn.srs`);
		system(`rm -f ${RUN}/usage.json /etc/dropbear/authorized_keys`);
		writefile('/etc/config/vpnhub_client', '');
		ctx.unload('vpnhub_client');
		ctx.load('vpnhub_client');
		ctx.set('vpnhub_client', 'main', 'vpnhub');
		ctx.set('vpnhub_client', 'main', 'mode', 'client');
		ctx.commit('vpnhub_client');
		const shadow = readfile('/etc/shadow');
		if (shadow) writefile('/etc/shadow', replace(shadow, /^root:[^:]*:/, 'root::'));
		ctx.set('system', '@system[0]', 'hostname', 'OpenWrt');
		ctx.commit('system');
	}
	write_json(SETUP, st);
	return st;
}

function setup_cancel() {
	const keep = CONF + '/before-setup';
	if (!setup_state()) return false;
	if (stat(keep + '/network')) system(`for f in network dhcp firewall wireless; do [ -f ${keep}/$f ] && cp ${keep}/$f /etc/config/$f; done; rm -rf ${keep}`);
	unlink(SETUP);
	return true;
}

function op_setup_wan(a) {
	if (!setup_state()) fail('409 Conflict', '不在首次設定模式');
	set_wan(a);
	reply('202 Accepted', { ok: true });
}

// Everything is checked before anything changes.
function op_setup_finish(a) {
	const s = setup_state();
	if (!s) fail('409 Conflict', '不在首次設定模式');
	const wifi = has_wifi();
	let radios = [];
	if (wifi) {
		// The name and password are for every band; one in radios may have its own.
		const own = type(a.radios) == 'array' ? a.radios : [];
		radios = map(setup_radios(), (r) => {
			const v = filter(own, (o) => o?.id == r.id)[0] ?? {};
			return {
				id: r.id, enabled: v.enabled == null || flag(v.enabled), ssid: v.ssid ?? a.ssid ?? '', key: v.key ?? a.key ?? '',
				encryption: r.band == '6g' ? 'sae' : v.encryption ?? a.encryption ?? 'psk2', hidden: flag(v.hidden),
				channel: v.channel ?? null, htmode: v.htmode ?? null, country: a.country || null
			};
		});
		const on = filter(radios, (r) => r.enabled);
		if (!length(on)) bad('要最少開啟一個 Wi-Fi 頻段');
		for (let r in on) {
			if (r.encryption == 'none') bad('這部路由器不支援這種加密方式');
			check_radio(r);
		}
		// A band that stays off keeps nothing of the setup Wi-Fi either.
		radios = map(radios, (r) => r.enabled ? r : { id: r.id, enabled: false, ssid: on[0].ssid, key: on[0].key, encryption: r.encryption });
		for (let r in radios) check_radio(r);
	}
	const ssid = filter(radios, (r) => r.enabled)[0]?.ssid ?? '';
	const link = trim(a.link ?? '');
	if (link && !match(link, /^(vpnhub:\/\/import\?|https?:\/\/[^ ]+\/s\/)/)) bad('連結無效，要以 vpnhub:// 開頭');
	if (a.default_mode != null && index(['global', 'split', 'direct'], a.default_mode) < 0) bad('上網方式無效');
	if (a.country && !match(a.country, /^[A-Z]{2}$/)) bad('國家代碼無效');
	if (a.password) { if (!set_root_password(a.password)) bad('改不到路由器密碼'); }
	else if (!root_password_set()) bad('請設定路由器密碼');
	if (a.tz_offset != null) ctx.set('vpnhub_client', 'main', 'tz_offset', '' + int(a.tz_offset));
	if (a.default_mode) ctx.set('vpnhub_client', 'main', 'default_mode', a.default_mode);
	if (a.bypass_cn != null) ctx.set('vpnhub_client', 'main', 'bypass_cn', flag(a.bypass_cn) ? '1' : '0');
	ctx.commit('vpnhub_client');
	write_json(RUN + '/setup-finish.json', { ssid, radios, link, wifi });
	bg(`sleep 2; ucode ${SHARE}/router.uc setup-apply`);
	reply('200 OK', { ok: true, ssid, lan_ip: lan_info().ip });
}

function setup_apply() {
	const a = read_json(RUN + '/setup-finish.json', null), s = setup_state();
	if (!a || !s) return;
	if (a.wifi) {
		system(`cp /etc/config/wireless ${RUN}/setup-wireless`);
		for (let r in a.radios) set_radio(r);
		ctx.commit('wireless');
	}
	system(`mv ${SETUP} ${RUN}/setup.was`);
	system('/etc/init.d/vpnhub-router restart; ' + (a.wifi ? 'wifi reload' : 'true'));
	unlink(RUN + '/setup-finish.json');
	if (a.link) system(`${CLIENT} mode client; ${CLIENT} import ${q(a.link)} >/dev/null 2>&1`);
	else system(`${CLIENT} update force >/dev/null 2>&1`);
	system(`${CLIENT} mode restore >/dev/null 2>&1`);
	if (a.wifi) {
		// A Wi-Fi that does not come up would leave nobody a way in.
		system('sleep 45');
		let up = null;
		for (let r in sections('wireless', 'wifi-device')) { const u = radio_up(r['.name']); if (u != null) up = up || u; }
		if (up === false) {
			system(`cp ${RUN}/setup-wireless /etc/config/wireless; mv ${RUN}/setup.was ${SETUP}; wifi reload; /etc/init.d/vpnhub-router restart`);
			return;
		}
	}
	system(`rm -rf ${CONF}/before-setup ${RUN}/setup.was ${RUN}/setup-wireless`);
	notice('router', '首次設定完成', a.wifi ? `Wi-Fi「${a.ssid}」已啟用` : '路由器可以使用');
}

function op_reset(a) {
	// The API script checked the password.
	const st = setup_enter('all');
	bg('sleep 3; sync; reboot');
	reply('200 OK', { ok: true, ssid: st.wifi ? st.ssid : '', key: st.wifi ? st.key : '', lan_ip: split(as_list(ctx.get('network', 'lan', 'ipaddr'))[0] ?? '192.168.1.1', '/')[0] });
}

// ---- the LAN: the router's address, DHCP, fixed addresses ----

function ip_str(n) { return join('.', map([24, 16, 8, 0], (b) => int(n / (1 << b)) % 256)); }
function mask_str(bits) { return ip_str(4294967296 - (1 << (32 - bits))); }
function mask_bits(v) {
	if (match('' + (v ?? ''), /^[0-9]{1,2}$/)) return int(v);
	const n = ip4(v);
	for (let b = 1; b <= 30; b++) if (n != null && n == 4294967296 - (1 << (32 - b))) return b;
	return null;
}
function lease_minutes(v) {
	const m = match(v ?? '12h', /^([0-9]+)([smhd]?)$/);
	return m ? max(1, int(int(m[1]) * { s: 1, m: 60, h: 3600, d: 86400 }[m[2] || 's'] / 60)) : 720;
}
function lan_dhcp() { return filter(sections('dhcp', 'dhcp'), (d) => d.interface == 'lan')[0]; }

// Options 3 (gateway) and 6 (DNS) are the ones on the page; others stay.
function dhcp_option(d, n) {
	for (let o in as_list(d?.dhcp_option)) {
		const m = match(o, /^(option:)?([a-z0-9-]+),(.*)$/);
		if (m && index(n == 3 ? ['3', 'router'] : ['6', 'dns-server'], m[2]) >= 0) return split(m[3], ',');
	}
	return [];
}

function fixed_hosts() {
	const t = lan_table();
	return map(filter(sections('dhcp', 'host'), (h) => h.mac && h.ip), (h) => {
		const mac = lc(as_list(h.mac)[0]);
		return { mac, ip: h.ip, name: ctx.get('vpnhub_client', dev_section(mac), 'name') ?? h.name ?? t[mac]?.hostname ?? '', online: t[mac]?.online ?? false };
	});
}

function lan_net_json() {
	const lan = lan_info(), d = lan_dhcp(), size = 1 << (32 - lan.mask), base = ip4(lan.ip) - ip4(lan.ip) % size, p = pending();
	const from = int(d?.start ?? 100), n = int(d?.limit ?? 150);
	return {
		ip: lan.ip, mask: lan.mask, netmask: mask_str(lan.mask), mac: trim(readfile(`/sys/class/net/${lan.dev}/address`) ?? ''),
		dhcp: {
			enabled: d != null && !flag(d.ignore) && (d.dhcpv4 ?? 'server') != 'disabled', start: ip_str(base + min(from, size - 2)), end: ip_str(base + min(from + n - 1, size - 2)),
			lease: lease_minutes(d?.leasetime), gateway: dhcp_option(d, 3)[0] ?? '', dns: dhcp_option(d, 6)
		},
		hosts: fixed_hosts(), pending: p ? { id: p.id, kind: p.kind, seconds: max(0, p.deadline - time()) } : null
	};
}

// All of it is checked before anything changes; what is not given is kept.
function op_lan_net(method, a) {
	if (method == 'GET') reply('200 OK', lan_net_json());
	const was = lan_net_json(), clean = (v) => trim('' + (v ?? ''));
	const ip = a.ip != null ? clean(a.ip) : was.ip, n = ip4(ip);
	const bits = a.netmask != null || a.mask != null ? mask_bits(clean(a.netmask ?? a.mask)) : was.mask;
	const top = n == null ? 0 : n >> 24;
	if (n == null || !(top == 10 || (top == 192 && (n >> 16) % 256 == 168) || (top == 172 && (n >> 20) % 16 == 1)))
		bad('內網 IP 要用 192.168.x.x、10.x.x.x 或者 172.16 至 172.31 開頭的地址');
	if (bits == null || bits < 8 || bits > 29) bad('子網掩碼無效');
	const size = 1 << (32 - bits), base = n - n % size;
	if (n == base || n == base + size - 1) bad('這個 IP 不可以給路由器用，試試用 1 結尾');
	const moved = ip != was.ip || bits != was.mask;
	if (moved) for (let i in (ubus_call('network.interface', 'dump')?.interface ?? []))
		if (i.interface != 'lan') for (let x in (i['ipv4-address'] ?? [])) {
			const m = min(bits, x.mask);
			if (m && net_of(x.address, m) == net_of(ip, m)) bad(`這個網段和「${i.interface}」（${x.address}/${x.mask}）重疊，請用另一個`);
		}
	const inside = (x) => ip4(x) != null && ip4(x) > base && ip4(x) < base + size - 1;
	// A device keeps the end of its address on the new network.
	const old_size = 1 << (32 - was.mask), old_base = ip4(was.ip) - ip4(was.ip) % old_size;
	const move = (x) => {
		if (!moved || ip4(x) == null || ip4(x) < old_base || ip4(x) >= old_base + old_size) return x;
		const to = ip_str(base + (ip4(x) - old_base) % size);
		return inside(to) && to != ip ? to : null;
	};

	const h = a.dhcp ?? {}, on = h.enabled != null ? flag(h.enabled) : was.dhcp.enabled;
	let start = clean(h.start ?? move(was.dhcp.start)), end = clean(h.end ?? move(was.dhcp.end));
	if (h.start == null && h.end == null && (!inside(start) || !inside(end) || ip4(start) > ip4(end))) {
		start = ip_str(base + min(int(size / 2), 100));
		end = ip_str(base + min(size - 2, 249));
	}
	if (on && (!inside(start) || !inside(end))) bad(`DHCP 地址範圍要在 ${ip_str(base + 1)} 至 ${ip_str(base + size - 2)} 之內`);
	if (on && ip4(start) > ip4(end)) bad('DHCP 開始地址要小過結束地址');
	const lease = h.lease != null ? int(h.lease) : was.dhcp.lease;
	if (!(lease >= 2 && lease <= 43200)) bad('租期要在 2 分鐘至 30 日之間');
	const gw = clean(h.gateway ?? move(was.dhcp.gateway)), dns = h.dns != null ? filter(type(h.dns) == 'array' ? map(h.dns, clean) : split(clean(h.dns), /[ ,]+/), length) : was.dhcp.dns;
	if (gw && !inside(gw)) bad('閘道要是內網入面的一個 IP');
	for (let x in dns) if (ip4(x) == null) bad('DNS 要填 IP 地址');

	const p = moved ? begin_change('lan', ['network', 'dhcp', 'firewall']) : null;
	if (moved) {
		ctx.set('network', 'lan', 'proto', 'static');
		ctx.set('network', 'lan', 'ipaddr', ip);
		ctx.set('network', 'lan', 'netmask', mask_str(bits));
		for (let x in sections('dhcp', 'host')) if (x.ip) set_or_delete('dhcp', x['.name'], 'ip', move(x.ip));
		for (let x in sections('firewall', 'redirect')) if (x.dest_ip) {
			const to = move(x.dest_ip);
			if (to) ctx.set('firewall', x['.name'], 'dest_ip', to);
			else ctx.set('firewall', x['.name'], 'enabled', '0');
		}
		ctx.commit('network');
		ctx.commit('firewall');
	}
	let d = lan_dhcp()?.['.name'];
	if (!d) { d = 'lan'; ctx.set('dhcp', d, 'dhcp'); ctx.set('dhcp', d, 'interface', 'lan'); }
	set_or_delete('dhcp', d, 'ignore', on ? null : '1');
	if (on && ctx.get('dhcp', d, 'dhcpv4') == 'disabled') ctx.set('dhcp', d, 'dhcpv4', 'server');
	if (on) {
		ctx.set('dhcp', d, 'start', '' + (ip4(start) - base));
		ctx.set('dhcp', d, 'limit', '' + (ip4(end) - ip4(start) + 1));
		ctx.set('dhcp', d, 'leasetime', lease % 60 ? lease + 'm' : (lease / 60) + 'h');
		const rest = filter(as_list(ctx.get('dhcp', d, 'dhcp_option')), (o) => !match(o, /^(option:)?(3|6|router|dns-server),/));
		set_or_delete('dhcp', d, 'dhcp_option', [...rest, ...(gw && gw != ip ? ['3,' + gw] : []), ...(length(dns) ? ['6,' + join(',', dns)] : [])]);
	}
	ctx.commit('dhcp');
	if (!moved) bg('/etc/init.d/dnsmasq restart');
	reply('200 OK', { ok: true, ip, pending: p ? finish_change(p) : null });
}

// ---- static routes ----

const ROUTE_PREFIX = 'vpnhub_route_';

function routes_json() {
	let out = [];
	for (let r in sections('network', 'route')) {
		let target = r.target ?? '';
		if (r.netmask && index(target, '/') < 0) target += '/' + (mask_bits(r.netmask) ?? 32);
		push(out, { id: r['.name'], target, gateway: r.gateway ?? '', via: r.interface ?? '', enabled: !flag(r.disabled), managed: index(r['.name'], ROUTE_PREFIX) == 0 });
	}
	let table = [];
	for (let l in split(run('ip -4 route show').out, '\n')) {
		const m = match(l, /^([^ ]+)/);
		if (m) push(table, { target: m[1], gateway: match(l, / via ([^ ]+)/)?.[1] ?? '', dev: match(l, / dev ([^ ]+)/)?.[1] ?? '' });
	}
	return { routes: out, table };
}

function op_routes(method, a) {
	if (method == 'GET') reply('200 OK', routes_json());
	if (a.delete) {
		if (index(a.delete, ROUTE_PREFIX) != 0 || !ctx.get('network', a.delete)) bad('找不到這條規則');
		ctx.delete('network', a.delete);
	} else {
		const t = split(trim('' + (a.target ?? '')), '/'), bits = length(t) > 1 ? mask_bits(t[1]) : a.netmask ? mask_bits(a.netmask) : 32;
		if (ip4(t[0]) == null || bits == null || bits < 1) bad('目的網絡要好似 10.0.5.0/24');
		const size = 1 << (32 - bits), target = ip_str(ip4(t[0]) - ip4(t[0]) % size) + '/' + bits, gw = trim('' + (a.gateway ?? ''));
		if (ip4(gw) == null) bad('請填寫閘道的 IP');
		let via = null;
		for (let i in (ubus_call('network.interface', 'dump')?.interface ?? []))
			for (let x in (i['ipv4-address'] ?? [])) if (net_of(x.address, x.mask) == net_of(gw, x.mask)) {
				if (x.address == gw) bad('閘道不可以是路由器自己');
				via = i.interface;
			}
		if (!via) bad('閘道要是內網或者寬頻網絡入面的一部裝置');
		const id = a.id || ROUTE_PREFIX + random_hex(4);
		if (index(id, ROUTE_PREFIX) != 0) bad('找不到這條規則');
		for (let r in routes_json().routes) if (r.id != id && r.target == target) bad('這個目的網絡已經有一條路由');
		ctx.delete('network', id);
		ctx.set('network', id, 'route');
		for (let k, v in { interface: via, target, gateway: gw }) ctx.set('network', id, k, v);
		if (a.enabled != null && !flag(a.enabled)) ctx.set('network', id, 'disabled', '1');
	}
	ctx.commit('network');
	system('/etc/init.d/network reload >/dev/null 2>&1; sleep 1');
	restart_vpn_rules();
	reply('200 OK', routes_json());
}

// ---- UPnP: games and downloads open their own ports ----

const PKG = RUN + '/pkg.json';

function upnp_json() {
	const have = !!stat('/etc/init.d/miniupnpd'), s = have ? ctx.get_all('upnpd', 'config') ?? {} : {};
	let open = [];
	for (let l in split(readfile(s.upnp_lease_file ?? '/var/run/miniupnpd.leases') ?? '', '\n')) {
		const m = match(l, /^(TCP|UDP):([0-9]+):([0-9.]+):([0-9]+):[0-9]+:(.*)$/);
		if (m) push(open, { proto: lc(m[1]), port: int(m[2]), ip: m[3], to_port: int(m[4]), name: plain_text(m[5], 60) });
	}
	let p = read_json(PKG, { state: 'none', error: '' });
	if (p.state == 'running' && time() - p.started > 300) p = { state: 'failed', error: '安裝未能完成，請檢查路由器能否上網' };
	return { installed: have, enabled: have && flag(s.enabled ?? '0'), ports: open, install: p.state, error: p.error ?? '' };
}

function op_upnp(method, a) {
	if (method == 'POST') {
		if (!stat('/etc/init.d/miniupnpd')) {
			if (!flag(a.enabled)) reply('200 OK', upnp_json());
			if (upnp_json().install != 'running') {
				system('mkdir -p ' + RUN);
				write_json(PKG, { state: 'running', started: time(), error: '' });
				bg(`ucode ${SHARE}/router.uc upnp-install`);
			}
		} else {
			ctx.load('upnpd');
			ctx.set('upnpd', 'config', 'enabled', flag(a.enabled) ? '1' : '0');
			ctx.commit('upnpd');
			system('/etc/init.d/miniupnpd ' + (flag(a.enabled) ? 'enable; /etc/init.d/miniupnpd restart' : 'stop; /etc/init.d/miniupnpd disable') + ' >/dev/null 2>&1');
		}
	}
	reply('200 OK', upnp_json());
}

function upnp_install() {
	const done = ok('command -v apk') ? ok('apk update && apk add miniupnpd-nftables') : ok('opkg update && opkg install miniupnpd-nftables');
	if (done && stat('/etc/init.d/miniupnpd')) {
		ctx.load('upnpd');
		ctx.set('upnpd', 'config', 'enabled', '1');
		ctx.commit('upnpd');
		system('/etc/init.d/miniupnpd enable; /etc/init.d/miniupnpd restart');
		write_json(PKG, { state: 'done', error: '' });
	} else write_json(PKG, { state: 'failed', error: '下載不到 UPnP 套件，請檢查路由器能否上網，或者空間是否足夠' });
}

// ---- time, lights, restarting on a schedule, the log ----

const ZONES = {
	'Asia/Hong_Kong': 'HKT-8', 'Asia/Shanghai': 'CST-8', 'Asia/Taipei': 'CST-8', 'Asia/Macau': 'CST-8', 'Asia/Singapore': '<+08>-8', 'Asia/Kuala_Lumpur': '<+08>-8', 'Asia/Manila': 'PST-8',
	'Asia/Tokyo': 'JST-9', 'Asia/Seoul': 'KST-9', 'Asia/Bangkok': '<+07>-7', 'Asia/Ho_Chi_Minh': '<+07>-7', 'Asia/Jakarta': 'WIB-7', 'Asia/Kolkata': 'IST-5:30', 'Asia/Dubai': '<+04>-4',
	'Europe/Moscow': 'MSK-3', 'Europe/Istanbul': '<+03>-3', 'Europe/Berlin': 'CET-1CEST,M3.5.0,M10.5.0/3', 'Europe/Paris': 'CET-1CEST,M3.5.0,M10.5.0/3', 'Europe/London': 'GMT0BST,M3.5.0/1,M10.5.0', 'UTC': 'UTC0',
	'America/Sao_Paulo': '<-03>3', 'America/Toronto': 'EST5EDT,M3.2.0,M11.1.0', 'America/New_York': 'EST5EDT,M3.2.0,M11.1.0', 'America/Chicago': 'CST6CDT,M3.2.0,M11.1.0', 'America/Denver': 'MST7MDT,M3.2.0,M11.1.0',
	'America/Los_Angeles': 'PST8PDT,M3.2.0,M11.1.0', 'America/Vancouver': 'PST8PDT,M3.2.0,M11.1.0', 'Australia/Perth': 'AWST-8', 'Australia/Sydney': 'AEST-10AEDT,M10.1.0,M4.1.0/3', 'Pacific/Auckland': 'NZST-12NZDT,M9.5.0,M4.1.0/3'
};
const LEDS = getenv('VPNHUB_LEDS') || '/sys/class/leds';

function led_names() { return filter(split(trim(run(`ls ${LEDS}`).out), '\n'), length); }

// What each light showed is kept, to give it back.
function set_leds(on) {
	const f = RUN + '/leds.json';
	let was = read_json(f, null);
	if (on) {
		for (let n in (was ?? {})) {
			writefile(`${LEDS}/${n}/trigger`, was[n][0]);
			if (was[n][0] == 'none') writefile(`${LEDS}/${n}/brightness`, was[n][1]);
		}
		unlink(f);
		if (was) system('/etc/init.d/led restart >/dev/null 2>&1');
		return;
	}
	if (!was) {
		was = {};
		for (let n in led_names()) was[n] = [match(readfile(`${LEDS}/${n}/trigger`) ?? '', /\[([^\]]+)\]/)?.[1] ?? 'none', trim(readfile(`${LEDS}/${n}/brightness`) ?? '0')];
		system('mkdir -p ' + RUN);
		write_json(f, was);
	}
	for (let n in was) { writefile(`${LEDS}/${n}/trigger`, 'none'); writefile(`${LEDS}/${n}/brightness`, '0'); }
}

function sys_json() {
	const s = ctx.get_all('system', '@system[0]') ?? {}, r = ctx.get_all('vpnhub_client', 'reboot') ?? {}, t = localtime();
	const ntp = ctx.get_all('system', 'ntp') ?? {};
	return {
		name: s.hostname ?? 'OpenWrt', time: sprintf('%04d-%02d-%02d %02d:%02d:%02d', t.year, t.mon, t.mday, t.hour, t.min, t.sec), zone: s.zonename ?? 'UTC', zones: keys(ZONES),
		ntp: flag(ntp.enabled ?? '1'), servers: as_list(ntp.server),
		reboot: { enabled: flag(r.enabled), days: map(as_list(r.days), (d) => int(d)), time: r.time ?? '04:30' },
		leds: { supported: length(led_names()) > 0, on: !flag(cfg('leds_off')) }
	};
}

function op_sys(method, a) {
	if (method == 'GET') reply('200 OK', sys_json());
	if (a.zone != null && !exists(ZONES, a.zone)) bad('時區無效');
	if (a.name != null && !match(a.name, /^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/)) bad('路由器名稱只可以用英文字母、數字和連字號');
	const r = a.reboot, days = filter(map(r?.days ?? [], (d) => int(d)), (d) => d >= 0 && d < 7);
	if (r && minutes(r.time) == null) bad('時間無效');
	if (r && flag(r.enabled) && !length(days)) bad('請最少選一日');
	if (a.now != null && !(int(a.now) > 1700000000)) bad('時間無效');
	if (!ctx.get('system', '@system[0]')) { ensure('system'); ctx.add('system', 'system'); }
	if (a.zone != null) {
		ctx.set('system', '@system[0]', 'zonename', replace(a.zone, '_', ' '));
		ctx.set('system', '@system[0]', 'timezone', ZONES[a.zone]);
	}
	if (a.name != null) ctx.set('system', '@system[0]', 'hostname', a.name);
	if (a.ntp != null) {
		if (!ctx.get('system', 'ntp')) ctx.set('system', 'ntp', 'timeserver');
		ctx.set('system', 'ntp', 'enabled', flag(a.ntp) ? '1' : '0');
	}
	if (a.zone != null || a.name != null || a.ntp != null) {
		ctx.commit('system');
		system('/etc/init.d/system reload >/dev/null 2>&1');
		if (a.ntp != null) bg('/etc/init.d/sysntpd ' + (flag(a.ntp) ? 'enable; /etc/init.d/sysntpd restart' : 'stop; /etc/init.d/sysntpd disable'));
	}
	// The phone's or computer's clock, for a router that is not online yet.
	if (a.now != null) system(`date -s @${int(a.now)} >/dev/null 2>&1; /etc/init.d/sysfixtime stop >/dev/null 2>&1`);
	if (r) {
		ctx.set('vpnhub_client', 'reboot', 'reboot');
		ctx.set('vpnhub_client', 'reboot', 'enabled', flag(r.enabled) ? '1' : '0');
		ctx.set('vpnhub_client', 'reboot', 'time', r.time);
		set_or_delete('vpnhub_client', 'reboot', 'days', join(' ', days));
	}
	if (a.leds != null) {
		set_or_delete('vpnhub_client', 'main', 'leds_off', flag(a.leds) ? null : '1');
		set_leds(flag(a.leds));
	}
	ctx.commit('vpnhub_client');
	// This program read the time zone when it started.
	print('200 OK\n');
	system(`ucode ${SHARE}/router.uc sys-json`);
	exit(0);
}

// Not in the first ten minutes: the clock may still jump.
function reboot_due() {
	const r = ctx.get_all('vpnhub_client', 'reboot'), t = localtime();
	if (!flag(r?.enabled) || (ubus_call('system', 'info')?.uptime ?? 0) < 600 || pending()) return false;
	return index(as_list(r.days), '' + t.wday % 7) >= 0 && minutes(r.time) == t.hour * 60 + t.min;
}

function op_log() {
	const l = filter(split(run('logread -l 400').out, '\n'), length);
	reply('200 OK', { lines: reverse(l) });
}

// ---- overview ----

function op_system() {
	const b = ubus_call('system', 'board') ?? {}, i = ubus_call('system', 'info') ?? {}, w = wan_info(), lan = lan_info();
	const t = lan_table(), u = usage_collect(t), today = day_key(local_now());
	let used = [0, 0];
	for (let mac in (u.days[today] ?? {})) { used[0] += u.days[today][mac][0]; used[1] += u.days[today][mac][1]; }
	const p = pending();
	let ssids = [];
	if (has_wifi()) for (let r in sections('wireless', 'wifi-device')) {
		const m = main_iface(r['.name']);
		if (m && !flag(r.disabled) && !flag(m.disabled) && index(ssids, m.ssid) < 0) push(ssids, m.ssid);
	}
	reply('200 OK', {
		name: ctx.get('system', '@system[0]', 'hostname') ?? 'OpenWrt', model: b.model ?? '', firmware: b.release?.description ?? '',
		uptime: i.uptime ?? 0, load: (i.load?.[0] ?? 0) / 65536.0, memory: { total: i.memory?.total ?? 0, available: i.memory?.available ?? 0 },
		wan: w, lan_ip: lan.ip, online: length(filter(values(t), (d) => d.online)), today: used, ssids, wifi: has_wifi() ? true : false,
		notice: read_json(NOTICES, [])[-1] ?? null, pending: p ? { id: p.id, seconds: max(0, p.deadline - time()) } : null,
		password_set: root_password_set()
	});
}

// ---- every minute ----

function tick() {
	if (setup_state()) return;
	if (reboot_due()) { notice('router', '按時間表重新啟動', '路由器約兩分鐘後恢復'); system('sync; sleep 2; reboot'); return; }
	const p = pending();
	if (p && time() > p.deadline + 5) rollback(p.id);
	nft_paused();
	const t = lan_table();
	usage_collect(t);

	// Devices never seen before. The first look only learns.
	const known_file = CONF + '/known_devices', had = readfile(known_file);
	let known = split(trim(had ?? ''), '\n'), fresh = [];
	for (let mac in t) if (index(known, mac) < 0) push(fresh, mac);
	if (length(fresh)) {
		writefile(known_file, join('\n', slice([...filter(known, length), ...fresh], -500)) + '\n');
		if (had) for (let mac in slice(fresh, 0, 5)) {
			const n = ctx.get('vpnhub_client', dev_section(mac), 'name') ?? t[mac].hostname;
			notice('device', '有新裝置連入', `${n || uc(mac)}（${t[mac].ip || uc(mac)}）`);
		}
	}

	let s = read_json(RUN + '/tick.json', { n: 0, wan: true, vpn: true, wan_off: 0 });
	const up = wan_info().up;
	if (!up) { s.wan_off ||= time(); if (s.wan && time() - s.wan_off >= 60) { s.wan = false; notice('wan', '寬頻斷線', '路由器連不到寬頻'); } }
	else {
		if (!s.wan) notice('wan', '寬頻已恢復', `斷線約 ${max(1, int((time() - s.wan_off) / 60))} 分鐘`);
		s.wan = true; s.wan_off = 0;
	}
	const cond = read_json(RUN + '/state.json', {}).condition;
	if (cfg('enabled', '1') != '0' && has_vpn() && up) {
		if (cond == 'serverUnreachable' && s.vpn) { s.vpn = false; notice('vpn', 'VPN 線路全部連不上', '主機可能離線，或者 IP 被封'); }
		else if ((cond == 'normal' || cond == 'udpRestricted') && !s.vpn) { s.vpn = true; notice('vpn', 'VPN 已恢復', '線路可以使用'); }
	}
	if (s.n % 3 == 0 && up) beat();
	s.n++;
	write_json(RUN + '/tick.json', s);
}

function boot() {
	system('mkdir -p ' + RUN);
	// Restarted with a change nobody confirmed: the old files come back.
	const p = pending();
	if (p) rollback(p.id, '路由器重新啟動時，新設定還未確認，已還原舊設定');
	unlink(RUN + '/paused');
	nft_table();
	if (flag(cfg('leds_off'))) set_leds(false);
}

// ---- dispatch ----

const op = ARGV[0], method = ARGV[1] ?? 'GET';

switch (op) {
case 'boot': boot(); exit(0);
case 'tick': tick(); exit(0);
case 'beat': beat(); exit(0);
case 'rollback': rollback(ARGV[1]); exit(0);
case 'push-send': push_send(push_conf(), ARGV[1], ARGV[2]); exit(0);
case 'diagnose-run': diagnose_run(); exit(0);
case 'setup-enter': print(sprintf('%J\n', setup_enter(ARGV[1] == 'all' ? 'all' : 'network'))); exit(0);
case 'upnp-install': upnp_install(); exit(0);
case 'sys-json': print(sprintf('%J', sys_json()), '\n'); exit(0);
case 'guest-off':
	guest_remove();
	for (let c in ['network', 'dhcp', 'firewall', 'wireless']) ctx.commit(c);
	exit(0);
case 'setup-apply': setup_apply(); exit(0);
case 'setup-cancel': exit(setup_cancel() ? 0 : 1);
case 'setup-info': print(sprintf('%J\n', { ...(setup_state() ?? {}), lan_ip: lan_info().ip, http: PORTAL_HTTP, dns: PORTAL_DNS, dev: lan_info().dev })); exit(0);
}

let a = {};
if (method == 'POST') {
	const text = readfile('/dev/stdin') ?? '';
	try { a = length(trim(text)) ? json(text) : {}; } catch (e) { bad('invalid JSON'); }
	if (type(a) != 'object') bad('invalid JSON');
}
if (op != 'confirm' && op != 'setup') reached();
function post_only() { if (method != 'POST') fail('405 Method Not Allowed', 'use POST'); }

switch (op) {
case 'system': op_system();
case 'lan': reply('200 OK', lan_json());
case 'wan': op_wan(method, a);
case 'wifi': op_wifi(method, a);
case 'guest': post_only(); op_guest(a);
case 'confirm': post_only(); op_confirm(a);
case 'device_net': post_only(); op_device_net(a);
case 'default_mode': post_only(); op_default_mode(a);
case 'services': op_services(method, a);
case 'ports': op_ports(method, a);
case 'dmz': op_dmz(method, a);
case 'upnp': op_upnp(method, a);
case 'lan_net': op_lan_net(method, a);
case 'routes': op_routes(method, a);
case 'sys': op_sys(method, a);
case 'log': op_log();
case 'ddns': op_ddns(method, a);
case 'diagnose':
	if (method == 'POST') {
		system('mkdir -p ' + RUN);
		write_json(DIAG, { state: 'running', started: time(), steps: [] });
		bg(`ucode ${SHARE}/router.uc diagnose-run`);
	}
	{
		let d = read_json(DIAG, { state: 'none', steps: [] });
		if (d.state == 'running' && time() - d.started > 150) d.state = 'failed';
		reply('200 OK', d);
	}
case 'fix': post_only(); op_fix(a);
case 'reboot': post_only(); bg('sleep 2; sync; reboot'); reply('202 Accepted', { ok: true });
case 'backup': reply('200 OK', backup_json());
case 'restore': post_only(); op_restore(a);
case 'notices': op_notices(method, a);
case 'password': post_only(); reply('200 OK', { ok: set_root_password(a.new) });
case 'reset': post_only(); op_reset(a);
case 'setup': reply('200 OK', setup_json());
case 'setup_wan': post_only(); op_setup_wan(a);
case 'setup_finish': post_only(); op_setup_finish(a);
default: fail('404 Not Found', 'unknown op');
}
