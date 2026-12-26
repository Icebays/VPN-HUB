// A VPN of the person's own on this router, instead of a VPN-HUB
// subscription: Surfshark, NordVPN, a WireGuard or OpenVPN file, share links
// or a subscription with such links. The per-device modes and the domain
// rules work the same with it, because compose.uc gets the same kind of
// profile as from the hub.
//
//   ucode own.uc vpn <GET|POST>     the "vpn" op of the LAN API: JSON body on
//                                   stdin; prints "<status>\n<json>"
//   ucode own.uc profile <out> <info> <bypass 0|1> <clash secret> <ipv6 0|1>
//   ucode own.uc refresh            a current server and link list
//   ucode own.uc undo               back to before the last change
//   ucode own.uc other              another server for a VPN just added
//   ucode own.uc smaller            smaller packets through a WireGuard line
//
// Kept in /etc/vpnhub-client/own.json (it holds the keys):
//   { use, list: [{ id, kind, name, key, address, place, lines, url, ... }] }
// vpnhub_client.main.source = 'own' when one of them is in use.

import { readfile, writefile, popen, stat, unlink, rename } from 'fs';
import { cursor } from 'uci';

const CONF = '/etc/vpnhub-client';
const RUN = '/tmp/vpnhub-client';
const CLIENT = '/usr/bin/vpnhub-client';
const OWN = CONF + '/own.json';
// Before a change that is being tried: a power cut must not lose it.
const PREV = CONF + '/own.prev.json';
const SURFSHARK = getenv('VPNHUB_SURFSHARK_API') || 'https://api.surfshark.com';
const NORD = getenv('VPNHUB_NORD_API') || 'https://api.nordvpn.com';
// Their own name servers, reached through the tunnel.
const DNS = { surfshark: ['162.252.172.57', '149.154.159.92'], nordvpn: ['103.86.96.100', '103.86.99.100'] };
const PROBE = getenv('VPNHUB_PROBE_URL') || 'https://www.gstatic.com/generate_204';

const ctx = cursor();

// ---- helpers ----

function reply(status, body) {
	print(status, '\n', sprintf('%J', body), '\n');
	exit(0);
}
function bad(message) { reply('400 Bad Request', { error: message }); }
function q(s) { return "'" + replace('' + s, /'/g, "'\\''") + "'"; }
function run(cmd) {
	const p = popen(cmd + ' 2>/dev/null', 'r');
	if (!p) return { code: 127, out: '' };
	const out = p.read('all') ?? '';
	return { code: p.close(), out };
}
function read_json(path, dflt) {
	const t = readfile(path);
	if (!t) return dflt;
	try { return json(t) ?? dflt; } catch (e) { return dflt; }
}
// False, and the old file stays, when there is no room for the new one.
function write_json(path, v) {
	const text = sprintf('%J\n', v);
	system('mkdir -p ' + CONF);
	writefile(path + '.tmp', '');
	system('chmod 600 ' + q(path + '.tmp'));
	writefile(path + '.tmp', text);
	if (readfile(path + '.tmp') != text) { unlink(path + '.tmp'); return false; }
	return !!rename(path + '.tmp', path);
}
function parse(text) { try { return json(text); } catch (e) { return null; } }
function cfg(opt, dflt) { return ctx.get('vpnhub_client', 'main', opt) ?? dflt; }
function cfg_set(opt, v) {
	if (v == null || v === '') ctx.delete('vpnhub_client', 'main', opt);
	else ctx.set('vpnhub_client', 'main', opt, v);
}

// Names end up in the shell script's tables and in the core's tags.
function clean(s, max) {
	let out = '';
	s = trim('' + (s ?? ''));
	for (let i = 0; i < length(s); i++) {
		const c = ord(s, i);
		out += c < 32 || c == 127 || c == 34 || c == 39 || c == 92 ? ' ' : substr(s, i, 1);
	}
	out = trim(out);
	if (length(out) <= max) return out;
	let end = max;
	while (end > 0 && (ord(out, end) & 0xc0) == 0x80) end--;
	return substr(out, 0, end);
}

function b64(s) {
	s = replace(replace(replace(s ?? '', /[ \t\r\n]+/g, ''), /-/g, '+'), /_/g, '/');
	s = replace(s, /=+$/, '');
	if (!length(s) || !match(s, /^[A-Za-z0-9+\/]+$/)) return null;
	while (length(s) % 4) s += '=';
	return b64dec(s);
}
function unescape(s) {
	return replace(s ?? '', /%([0-9A-Fa-f]{2})/g, (_, h) => chr(hex(h)));
}

// The secret goes through curl's config on stdin, not on its command line,
// which every process can read.
function fetch(url, basic) {
	const conf = RUN + '/own.curl';
	system('mkdir -p ' + RUN);
	writefile(conf, '');
	system('chmod 600 ' + conf);
	writefile(conf, `url = ${sprintf('%J', url)}\n` + (basic ? `user = ${sprintf('%J', basic)}\n` : ''));
	// The VPN in use may be the thing that does not work, or be starting: then
	// around it ("around" in compose.uc), and once more.
	let r;
	for (let way in ['', '-x http://127.0.0.1:2082 --noproxy ""', '']) {
		if (r?.code) system('sleep 1');
		r = run(`curl -sSL --proto =http,https --connect-timeout 6 -m 20 --max-filesize 33554432 -A vpnhub -w '\\n%{http_code}' ${way} -K ${conf}`);
		if (!r.code) break;
	}
	unlink(conf);
	const at = rindex(r.out, '\n');
	return { code: r.code ? 0 : int(substr(r.out, at + 1)), body: at > 0 ? substr(r.out, 0, at) : '' };
}

const key_re = /^[A-Za-z0-9+\/]{42}[AEIMQUYcgkosw048]=$/;
const host_re = /^([A-Za-z0-9_]([A-Za-z0-9_-]*[A-Za-z0-9_])?\.?)+$|^[0-9a-fA-F:]+$/;
const uuid_re = /^[0-9a-fA-F]{8}-?([0-9a-fA-F]{4}-?){3}[0-9a-fA-F]{12}$/;

function good_port(p) { p = +p; return p >= 1 && p <= 65535 && p == int(p); }

// Where the broadband is (written by vpnhub-client), or ''.
function region() { return split(trim(readfile(CONF + '/region') ?? ''), ' ')[0] ?? ''; }

// ---- share links ----

function query(s) {
	let out = {};
	for (let p in split(s ?? '', '&')) {
		const i = index(p, '=');
		if (i > 0) out[substr(p, 0, i)] = unescape(replace(substr(p, i + 1), /\+/g, '%20'));
	}
	return out;
}

function list_of(s) { return filter(map(split(s ?? '', ','), (x) => trim(x)), length); }

function link_parts(l) {
	const m = match(l, /^([a-z0-9]+):\/\/([^#]*)(#(.*))?$/);
	if (!m) return null;
	let body = m[2], qs = '';
	const i = index(body, '?');
	if (i >= 0) { qs = substr(body, i + 1); body = substr(body, 0, i); }
	const at = rindex(body, '@');
	const user = at >= 0 ? substr(body, 0, at) : '', where = replace(substr(body, at + 1), /\/.*$/, '');
	const h = match(where, /^\[([0-9a-fA-F:]+)\](:(.+))?$/) ?? match(where, /^([^:]+)(:(.+))?$/);
	return { scheme: m[1], user, host: h?.[1] ?? '', port: h?.[3] ?? '', q: query(qs), name: unescape(m[4] ?? ''), body };
}

function tls_of(o, host, on) {
	const kind = o.security ?? (on ? 'tls' : '');
	if (kind != 'tls' && kind != 'reality' && kind != 'xtls') return null;
	let t = { enabled: true, server_name: o.sni || o.peer || o.host || host };
	if (o.alpn) t.alpn = list_of(o.alpn);
	if (index(['1', 'true'], o.allowInsecure ?? o.insecure ?? o.allow_insecure ?? '') >= 0) t.insecure = true;
	if (kind == 'reality') t.reality = { enabled: true, public_key: o.pbk ?? '', short_id: o.sid ?? '' };
	if (o.fp || kind == 'reality') t.utls = { enabled: true, fingerprint: o.fp || 'chrome' };
	return t;
}

function transport_of(o) {
	const path = replace(o.path || '/', /\?ed=.*$/, '');
	switch (o.type || 'tcp') {
	case 'tcp': case 'raw':
		if (o.headerType != 'http') return null;
		return { type: 'http', path, ...(o.host ? { host: list_of(o.host) } : {}) };
	case 'ws': return { type: 'ws', path, ...(o.host ? { headers: { Host: o.host } } : {}) };
	case 'httpupgrade': return { type: 'httpupgrade', path, ...(o.host ? { host: o.host } : {}) };
	case 'h2': case 'http': return { type: 'http', path, ...(o.host ? { host: list_of(o.host) } : {}) };
	case 'grpc': return { type: 'grpc', service_name: o.serviceName ?? '' };
	}
	return false; // One the core does not have.
}

// One link -> { name, proto, network, out }, or null.
function parse_link(l) {
	l = trim(l);
	let p, o = {}, proto, network = 'tcp';
	if (substr(l, 0, 8) == 'vmess://') {
		const v = parse(b64(replace(substr(l, 8), /#.*$/, '')) ?? '');
		if (type(v) != 'object') return null;
		const s = (k) => v[k] == null ? '' : '' + v[k];
		p = { host: s('add'), port: s('port'), name: s('ps') };
		if (!match(s('id'), uuid_re)) return null;
		const z = { type: s('net') == 'h2' ? 'h2' : s('net'), path: s('path'), serviceName: s('path'), host: s('host'), headerType: s('type'), sni: s('sni'), alpn: s('alpn'), fp: s('fp'), security: s('tls'), allowInsecure: s('allowInsecure') };
		o = { type: 'vmess', uuid: s('id'), security: s('scy') || 'auto', alter_id: int(s('aid') || '0') };
		const t = tls_of(z, p.host), tr = transport_of(z);
		if (tr === false) return null;
		if (t) o.tls = t;
		if (tr) o.transport = tr;
		proto = tr?.type == 'ws' ? 'vmess-ws' : 'vmess';
	} else {
		p = link_parts(l);
		if (!p) return null;
		const user = unescape(p.user);
		switch (p.scheme) {
		case 'vless': {
			if (!match(user, uuid_re)) return null;
			const t = tls_of(p.q, p.host), tr = transport_of(p.q);
			if (tr === false || (p.q.encryption && p.q.encryption != 'none')) return null;
			o = { type: 'vless', uuid: user, packet_encoding: 'xudp' };
			if (p.q.flow) o.flow = p.q.flow;
			if (t) o.tls = t;
			if (tr) o.transport = tr;
			proto = t?.reality ? 'vless-reality' : 'vless';
			break;
		}
		case 'trojan': {
			const t = tls_of(p.q, p.host, true), tr = transport_of(p.q);
			if (tr === false) return null;
			o = { type: 'trojan', password: user };
			if (t) o.tls = t;
			if (tr) o.transport = tr;
			proto = 'trojan';
			break;
		}
		case 'ss': {
			if (!length(p.user)) {
				// The old way: everything in Base64.
				const whole = b64(p.body);
				const again = whole ? link_parts('ss://' + whole) : null;
				if (!again?.user) return null;
				p = { ...again, name: p.name };
			}
			const plain = index(p.user, ':') >= 0 || match(p.user, /%3[Aa]/) ? unescape(p.user) : b64(unescape(p.user)) ?? '';
			const i = index(plain, ':');
			if (i < 1) return null;
			o = { type: 'shadowsocks', method: substr(plain, 0, i), password: substr(plain, i + 1) };
			if (p.q.plugin) {
				const j = index(p.q.plugin, ';'), name = j < 0 ? p.q.plugin : substr(p.q.plugin, 0, j);
				if (name != 'obfs-local' && name != 'simple-obfs' && name != 'v2ray-plugin') return null;
				o.plugin = name == 'simple-obfs' ? 'obfs-local' : name;
				o.plugin_opts = j < 0 ? '' : substr(p.q.plugin, j + 1);
			}
			proto = 'shadowsocks';
			break;
		}
		case 'hysteria2': case 'hy2': {
			o = { type: 'hysteria2', password: user, tls: tls_of({ ...p.q, security: 'tls', fp: '', alpn: p.q.alpn || 'h3' }, p.host) };
			if (p.q.obfs == 'salamander') o.obfs = { type: 'salamander', password: p.q['obfs-password'] ?? '' };
			// Port hopping: "443,5000-6000" as the port, or in "mport".
			const ports = list_of(p.q.mport || p.port);
			const ranges = map(filter(ports, (x) => match(x, /^[0-9]+-[0-9]+$/)), (x) => replace(x, '-', ':'));
			p.port = filter(list_of(p.port), (x) => match(x, /^[0-9]+$/))[0] ?? match(ports[0] ?? '', /^[0-9]+/)?.[0] ?? '443';
			if (length(ranges)) o.server_ports = ranges;
			proto = 'hysteria2'; network = 'udp';
			break;
		}
		case 'tuic': {
			const i = index(user, ':');
			if (i < 0 || !match(substr(user, 0, i), uuid_re)) return null;
			o = {
				type: 'tuic', uuid: substr(user, 0, i), password: substr(user, i + 1), congestion_control: p.q.congestion_control || 'bbr',
				udp_relay_mode: p.q.udp_relay_mode || 'native', tls: tls_of({ ...p.q, security: 'tls', fp: '', alpn: p.q.alpn || 'h3' }, p.host)
			};
			proto = 'tuic'; network = 'udp';
			break;
		}
		case 'anytls':
			o = { type: 'anytls', password: user, tls: tls_of(p.q, p.host, true) };
			proto = 'anytls';
			break;
		default: return null;
		}
	}
	if (!match(p.host, host_re) || !good_port(p.port)) return null;
	o.server = p.host;
	o.server_port = int(p.port);
	return { name: p.name || `${p.host}:${p.port}`, proto, network, port: o.server_port, out: o };
}

const RESERVED = ['proxy', 'auto', 'direct', 'line', 'hop', 'hop-line', 'block', 'dns'];

// Tags that differ, and none the core uses itself.
function tagged(lines) {
	let used = {};
	return map(lines, (l) => {
		const base = clean(l.name, 60) || l.proto;
		let tag = base, n = 2;
		while (used[tag] || index(RESERVED, tag) >= 0) tag = `${base} ${n++}`;
		used[tag] = true;
		return { ...l, tag, name: null };
	});
}

const KNOWN = { vless: 'tcp', vmess: 'tcp', trojan: 'tcp', shadowsocks: 'tcp', hysteria2: 'udp', tuic: 'udp', anytls: 'tcp' };

// Links as text, in Base64, or a sing-box profile.
function parse_links(text) {
	text = trim(text);
	let lines = [];
	if (substr(text, 0, 1) == '{') {
		for (let o in (parse(text)?.outbounds ?? [])) {
			if (!KNOWN[o.type] || !match(o.server ?? '', host_re) || !good_port(o.server_port ?? 0)) continue;
			// What refers to other parts of that profile does not work here.
			const out = { ...o };
			for (let k in ['tag', 'detour', 'domain_resolver', 'bind_interface', 'routing_mark']) delete out[k];
			push(lines, {
				name: o.tag, network: KNOWN[o.type], port: o.server_port, out,
				proto: o.type == 'vless' && o.tls?.reality ? 'vless-reality' : o.type == 'vmess' && o.transport?.type == 'ws' ? 'vmess-ws' : o.type
			});
		}
		return tagged(lines);
	}
	if (index(text, '://') < 0) text = b64(text) ?? '';
	for (let l in split(text, /[\r\n]+/)) {
		const x = parse_link(l);
		if (x) push(lines, x);
	}
	return tagged(slice(lines, 0, 200));
}

// ---- WireGuard and OpenVPN files ----

function wg_line(c) {
	let peer = { address: c.host, port: c.port, public_key: c.public_key, allowed_ips: ['0.0.0.0/0', '::/0'], persistent_keepalive_interval: c.keepalive ?? 25 };
	if (c.preshared_key) peer.pre_shared_key = c.preshared_key;
	if (c.reserved) peer.reserved = c.reserved;
	return { name: c.name, proto: 'wireguard', network: 'udp', port: c.port, end: { type: 'wireguard', mtu: c.mtu ?? 1420, address: c.address, private_key: c.private_key, peers: [peer] } };
}

function parse_wg(text) {
	let c = { address: [] }, section = '', peers = 0;
	for (let line in split(text, /\r?\n/)) {
		line = trim(replace(line, /[#;].*$/, ''));
		if (!length(line)) continue;
		if (substr(line, 0, 1) == '[') { section = lc(line); if (section == '[peer]') peers++; continue; }
		const i = index(line, '=');
		if (i < 0 || (section == '[peer]' && peers > 1)) continue;
		const k = lc(trim(substr(line, 0, i))), v = trim(substr(line, i + 1));
		switch (section + k) {
		case '[interface]privatekey': c.private_key = v; break;
		case '[interface]address': for (let a in list_of(v)) push(c.address, index(a, '/') < 0 ? a + (index(a, ':') < 0 ? '/32' : '/128') : a); break;
		case '[interface]dns': c.dns = filter(list_of(v), (a) => match(a, /^[0-9]+(\.[0-9]+){3}$/)); break;
		case '[interface]mtu': if (+v >= 576 && +v <= 9000) c.mtu = int(v); break;
		case '[interface]jc': case '[interface]s1': case '[interface]h1': c.amnezia = true; break;
		case '[peer]publickey': c.public_key = v; break;
		case '[peer]presharedkey': c.preshared_key = v; break;
		case '[peer]persistentkeepalive': if (+v > 0 && +v < 65536) c.keepalive = int(v); break;
		case '[peer]endpoint': {
			const m = match(v, /^\[([0-9a-fA-F:]+)\]:([0-9]+)$/) ?? match(v, /^([^:]+):([0-9]+)$/);
			if (m) { c.host = m[1]; c.port = int(m[2]); }
			break;
		}
		}
	}
	if (c.amnezia) bad('這個檔案是 AmneziaWG，路由器只支援標準 WireGuard');
	if (!match(c.private_key ?? '', key_re) || !match(c.public_key ?? '', key_re)) bad('WireGuard 檔案的金鑰不完整');
	if (c.preshared_key && !match(c.preshared_key, key_re)) bad('WireGuard 檔案的金鑰不完整');
	if (!length(c.address)) bad('WireGuard 檔案沒有 Address');
	if (!match(c.host ?? '', host_re) || !good_port(c.port ?? 0)) bad('WireGuard 檔案沒有 Endpoint');
	return c;
}

function parse_ovpn(text, user, password) {
	let block = {}, opts = {}, remotes = [], cur = null;
	for (let line in split(text, /\r?\n/)) {
		line = trim(line);
		let m = match(line, /^<(\/?)([a-z0-9-]+)>$/);
		if (m) {
			if (m[1]) cur = null;
			else { cur = m[2]; block[cur] ??= []; }
			continue;
		}
		if (cur) { if (length(line) && !match(line, /^[#;]/)) push(block[cur], line); continue; }
		if (!length(line) || match(line, /^[#;]/)) continue;
		const w = split(line, /[ \t]+/);
		if (w[0] == 'remote') push(remotes, slice(w, 1));
		else opts[w[0]] = slice(w, 1);
	}
	if (opts.dev && substr(opts.dev[0] ?? '', 0, 3) == 'tap') bad('不支援 TAP 模式的 OpenVPN');
	if (!length(remotes)) bad('OpenVPN 檔案沒有伺服器地址');
	for (let k in ['ca', 'cert', 'key', 'tls-auth', 'tls-crypt', 'tls-crypt-v2'])
		if (opts[k] && !block[k]) bad(`OpenVPN 檔案欠缺 ${k} 的內容，要用內嵌證書的 .ovpn`);
	// Certificates often have a readable copy above the PEM.
	const pem = (k) => {
		const l = block[k] ?? [];
		let out = [], on = false;
		for (let x in l) {
			if (match(x, /^-----BEGIN /)) on = true;
			if (on) push(out, x);
			if (match(x, /^-----END /)) on = false;
		}
		return out;
	};
	const net = (p) => match(p ?? '', /^tcp/) ? 'tcp' : 'udp';
	const servers = map(filter(remotes, (r) => match(r[0] ?? '', host_re)), (r) => ({
		server: r[0], server_port: good_port(r[1] ?? opts.port?.[0] ?? 1194) ? int(r[1] ?? opts.port?.[0] ?? 1194) : 1194,
		network: net(r[2] ?? opts.proto?.[0])
	}));
	if (!length(servers)) bad('OpenVPN 檔案沒有伺服器地址');
	let tls = { certificate: pem('ca') };
	if (!length(tls.certificate)) bad('OpenVPN 檔案沒有 CA 證書');
	if (block.cert) tls.client_certificate = pem('cert');
	if (block.key) tls.client_key = pem('key');
	if (opts['remote-cert-tls']) tls.remote_certificate_tls = opts['remote-cert-tls'][0];
	if (opts['verify-x509-name']) {
		tls.server_name = replace(opts['verify-x509-name'][0] ?? '', /["']/g, '');
		tls.server_name_type = opts['verify-x509-name'][1] ?? 'subject';
	}
	for (let k, kind in { 'tls-crypt-v2': 'tls_crypt_v2', 'tls-crypt': 'tls_crypt', 'tls-auth': 'tls_auth' }) {
		if (!block[k]) continue;
		tls.control_wrap = { type: kind, key: pem(k) };
		const d = opts['key-direction']?.[0];
		if (kind == 'tls_auth' && d != null) tls.control_wrap.direction = d == '1' ? 'client' : 'server';
		break;
	}
	let end = { type: 'openvpn-client', servers, tls };
	if (opts['auth-user-pass']) {
		if (!length(user ?? '') || !length(password ?? '')) reply('400 Bad Request', { error: '這個 OpenVPN 檔案要用戶名和密碼', need: 'login' });
		end.username = user; end.password = password;
	}
	if (opts.cipher) { end.cipher = uc(opts.cipher[0]); end.data_ciphers_fallback = uc(opts.cipher[0]); }
	const dc = opts['data-ciphers'] ?? opts['ncp-ciphers'];
	if (dc) end.data_ciphers = filter(split(uc(dc[0]), ':'), length);
	if (opts.auth) end.auth = uc(opts.auth[0]);
	if (opts['remote-random'] != null) end.remote_random = true;
	// Never compresses what is sent, but understands a server that insists.
	if (opts['comp-lzo']) end.compression_lzo = 'asym';
	if (opts.compress) end.compression = opts.compress[0] ? 'stub-v2' : 'stub';
	return { name: servers[0].server, proto: 'openvpn', network: servers[0].network, port: servers[0].server_port, end };
}

// ---- Surfshark and NordVPN ----

function surfshark_places() {
	const r = fetch(SURFSHARK + '/v4/server/clusters/generic');
	const l = r.code == 200 ? parse(r.body) : null;
	if (type(l) != 'array') return null;
	let out = [];
	for (let s in l) {
		if (!match(s.connectionName ?? '', host_re) || !match(s.pubKey ?? '', key_re)) continue;
		push(out, {
			id: s.connectionName, provider: 'surfshark', country: uc(s.countryCode ?? ''), country_name: s.country ?? '', city: s.location ?? '',
			lat: s.coordinates?.latitude, lon: s.coordinates?.longitude, load: s.load ?? 0, ready: true, key: s.pubKey
		});
	}
	return length(out) ? out : null;
}

function nord_places() {
	const r = fetch(NORD + '/v1/servers/countries');
	const l = r.code == 200 ? parse(r.body) : null;
	if (type(l) != 'array') return null;
	let out = [];
	for (let c in l) for (let t in (c.cities ?? []))
		if (t.serverCount !== 0) push(out, {
			id: '' + t.id, provider: 'nordvpn', country: uc(c.code ?? ''), country_name: c.name ?? '', city: t.name ?? '',
			lat: t.latitude, lon: t.longitude, ready: true
		});
	return length(out) ? out : null;
}

// The server NordVPN recommends in a city, or anywhere.
function nord_server(city, not) {
	const r = fetch(NORD + '/v1/servers/recommendations?filters%5Bservers_technologies%5D%5Bidentifier%5D=wireguard_udp&limit=5' +
		(city ? '&filters%5Bcountry_city_id%5D=' + city : ''));
	for (let s in ((r.code == 200 ? parse(r.body) : null) ?? []))
		for (let t in (s.technologies ?? []))
			if (t.identifier == 'wireguard_udp') for (let m in (t.metadata ?? []))
				if (m.name == 'public_key' && s.station != not && match(m.value ?? '', key_re) && match(s.station ?? '', host_re)) {
					const c = s.locations?.[0]?.country;
					return { host: s.station, public_key: m.value, place: { id: '' + (city ?? c?.city?.id ?? ''), country: uc(c?.code ?? ''), country_name: c?.name ?? '', city: c?.city?.name ?? '' } };
				}
	return null;
}

function place_of(p) { return { id: p.id, country: p.country, country_name: p.country_name, city: p.city }; }

// The rest of the list, the closest to p first.
function near(all, p) {
	const far = (x) => {
		const a = (x.lat ?? 0) - (p.lat ?? 0);
		let b = (x.lon ?? 0) - (p.lon ?? 0);
		if (b < 0) b = -b;
		if (b > 180) b = 360 - b;
		return a * a + b * b * 0.6;
	};
	return sort(filter(all, (x) => x.id != p.id), (x, y) => far(x) - far(y));
}

// Where Surfshark has nothing in the country itself.
const NEXT_DOOR = { CN: 'HK', MO: 'HK' };

const NO_LIST = '拿不到伺服器清單。這個網絡可能連不到服務商，可以改為導入它的 WireGuard 檔案。';

// Puts v on the place [id]; without one, near this router or the quietest.
// not: a server that did not answer.
function set_place(v, id, not) {
	if (v.kind == 'surfshark') {
		const all = surfshark_places();
		if (!all) return NO_LIST;
		let l = id ? filter(all, (p) => p.id == id) : filter(all, (p) => p.country == region());
		if (!length(l) && id) return '已沒有這個地點，請選另一個';
		if (!length(l)) l = filter(all, (p) => p.country == NEXT_DOOR[region()]);
		if (!length(l)) l = all;
		const p = not ? near(all, filter(all, (p) => p.id == not)[0] ?? all[0])[0] : sort(l, (a, b) => a.load - b.load)[0];
		v.place = place_of(p);
		v.lines = [{ ...wg_line({ host: p.id, port: 51820, public_key: p.key, private_key: v.key, address: v.address }), name: null, tag: clean('Surfshark ' + p.city, 60) }];
		return null;
	}
	const s = nord_server(id, not);
	if (!s) return id ? '這個城市暫時沒有伺服器，請選另一個' : NO_LIST;
	if (s.place.country || !v.place) v.place = s.place;
	v.lines = [{ ...wg_line({ host: s.host, port: 51820, public_key: s.public_key, private_key: v.key, address: ['10.5.0.2/32'] }), name: null, tag: clean('NordVPN ' + v.place.city, 60) }];
	return null;
}

// ---- what is kept ----

function load() { const o = read_json(OWN, {}); return { use: o.use ?? '', list: o.list ?? [] }; }
function active(o) { return cfg('source') == 'own' ? filter(o.list, (v) => v.id == o.use)[0] : null; }

function view(o) {
	const v = active(o), hub = cfg('sub_url', '');
	return {
		source: v ? 'own' : length(hub) ? 'hub' : '', use: v?.id ?? '',
		hub: length(hub) ? replace(replace(hub, /^[a-z]+:\/\//, ''), /\/.*$/, '') : '',
		list: map(o.list, (x) => ({ id: x.id, kind: x.kind, name: x.name, place: x.place ?? null, lines: length(x.lines), active: x.id == v?.id, places: !!x.key, failed: x.failed ?? '' }))
	};
}

// The change is tried in the background; when no line answers, everything
// is as before (own-try in vpnhub-client).
// any: the place is this router's choice, so another one will do as well.
function attempt(o, source, any) {
	const m = ctx.get_all('vpnhub_client', 'main') ?? {};
	if (!write_json(PREV, { any: !!any, own: load(), source: m.source ?? '', selection: m.selection ?? '', node: m.node ?? '', node_proto: m.node_proto ?? '' }) || !write_json(OWN, o)) {
		unlink(PREV);
		reply('507 Insufficient Storage', { error: '路由器的儲存空間不足，儲存不到。請先移除不需要的套件' });
	}
	cfg_set('source', source);
	// A line of the other VPN means nothing here.
	for (let k in ['node', 'node_proto']) cfg_set(k, null);
	if (cfg('selection') == 'manual') cfg_set('selection', 'smart');
	ctx.commit('vpnhub_client');
	system('mkdir -p ' + RUN);
	writefile(RUN + '/import.json', '{"state":"running","error":""}\n');
	system(`( ${CLIENT} own-try ) </dev/null >/dev/null 2>&1 &`);
	reply('202 Accepted', { ...view(o), state: 'running' });
}

// What did not work stays in the list, not in use, with the reason: its key
// or file need not be given again to try once more or at another place.
function undo(why) {
	const p = read_json(PREV, null);
	if (!p) return;
	const now = load(), id = now.use, was = p.own.list ?? [];
	const tried = filter(now.list, (v) => v.id == id)[0];
	if (tried && (id != p.own.use || p.source != 'own')) {
		const old = filter(was, (v) => v.id == id)[0];
		if (old) old.failed = why || '連不到';
		else push(was, { ...tried, failed: why || '連不到' });
	}
	write_json(OWN, { ...p.own, list: was });
	for (let k in ['source', 'selection', 'node', 'node_proto']) cfg_set(k, p[k]);
	ctx.commit('vpnhub_client');
	unlink(PREV);
}

function keep() {
	let o = load();
	const v = active(o);
	if (v?.failed) { delete v.failed; write_json(OWN, o); }
	unlink(PREV);
}

function new_id() { return trim(run(`head -c 4 /dev/urandom | hexdump -v -e '/1 "%02x"'`).out); }

function add(o, a) {
	let v = { id: new_id(), kind: a.kind ?? '', name: clean(a.name, 40) };
	const text = trim('' + (a.text ?? ''));
	if (!length(text)) bad('請先填寫內容');
	if (length(o.list) >= 20) bad('最多可以加 20 個 VPN');
	if (match(text, /^vpnhub:\/\//)) bad('這是 VPN-HUB 的連結，請選「VPN-HUB」');
	if (v.kind == 'surfshark' || v.kind == 'nordvpn' ? !match(text, /\[[Ii]nterface\]/) : false) {
		if (v.kind == 'surfshark') {
			if (!match(text, key_re)) bad('這不是 WireGuard 私鑰（44 個字，以 = 結尾）');
			v.key = text;
			v.address = ['10.14.0.2/16'];
		} else {
			if (!match(text, /^[A-Za-z0-9]{32,128}$/)) bad('這不是 NordVPN 的 Access token');
			const r = fetch(NORD + '/v1/users/services/credentials', 'token:' + text);
			if (r.code == 401 || r.code == 403) bad('NordVPN 不接受這個 token，請檢查是否已過期或複製完整');
			const key = r.code == 200 ? parse(r.body)?.nordlynx_private_key : null;
			if (!match(key ?? '', key_re)) bad(r.code == 200 ? 'NordVPN 沒有給出金鑰，請確認訂閱仍然有效' : '連不到 NordVPN，請稍後再試');
			v.key = key;
		}
	} else if (match(text, /\[[Ii]nterface\]/)) {
		const c = parse_wg(text);
		v.kind = 'wireguard';
		if (match(c.host, /\.prod\.surfshark\.com$/)) {
			// Its key works at every location.
			v.kind = 'surfshark'; v.key = c.private_key; v.address = c.address;
			v.place = { id: c.host, country: uc(substr(c.host, 0, 2)), country_name: '', city: '' };
		}
		if (length(c.dns)) v.dns = c.dns;
		v.lines = [{ ...wg_line(c), name: null, tag: v.name || (v.key ? 'Surfshark ' + split(c.host, '.')[0] : clean(c.host, 60)) }];
	} else if (match(text, /(^|\n)[ \t]*remote[ \t]+[^ \t\r\n]+/)) {
		v.kind = 'openvpn';
		const l = parse_ovpn(text, a.username, a.password);
		v.lines = [{ ...l, name: null, tag: v.name || clean(l.name, 60) }];
	} else {
		v.kind = 'links';
		let from = text;
		if (match(text, /^https?:\/\/[^ \t\r\n]+$/)) {
			const r = fetch(text);
			if (r.code != 200) bad(r.code ? `訂閱網址有問題（HTTP ${r.code}）` : '連不到這個訂閱網址');
			from = r.body;
			v.url = text;
		}
		v.lines = parse_links(from);
		if (!length(v.lines)) bad('找不到可以用的線路。支援 Shadowsocks、VLESS、VMess、Trojan、Hysteria2、TUIC 和 AnyTLS。');
	}
	if (v.key && !v.lines) {
		const e = set_place(v, length(a.place ?? '') ? '' + a.place : null);
		if (e) bad(e);
	}
	v.name ||= { surfshark: 'Surfshark', nordvpn: 'NordVPN', wireguard: 'WireGuard', openvpn: 'OpenVPN' }[v.kind] ??
		(v.url ? match(v.url, /^https?:\/\/([^\/:]+)/)?.[1] : v.lines[0].tag);
	// The same one again after it did not work: in place of that.
	const lines = sprintf('%J', v.lines), had = length(o.list);
	o.list = filter(o.list, (x) => !(x.failed && x.kind == v.kind && (v.key ? x.key == v.key : sprintf('%J', x.lines) == lines)));
	if (length(o.list) < had) write_json(OWN, o);
	push(o.list, v);
	o.use = v.id;
	attempt(o, 'own', !length(a.place ?? ''));
}

function op_vpn(method, a) {
	let o = load();
	if (method != 'POST') reply('200 OK', view(o));
	const find = (id) => filter(o.list, (v) => v.id == id)[0] ?? bad('找不到這個 VPN');
	if (a.places != null) {
		// By the id of a VPN, or by its kind before there is one.
		const v = a.places == 'surfshark' || a.places == 'nordvpn' ? { kind: a.places, key: a.places } : find(a.places);
		if (!v.key) bad('這個 VPN 沒有地點可以選');
		const l = v.kind == 'surfshark' ? surfshark_places() : nord_places();
		if (!l) reply('502 Bad Gateway', { error: NO_LIST });
		for (let p in l) delete p.key;
		reply('200 OK', { place: v.place ?? null, places: l });
	}
	if (a.rename != null) {
		const v = find(a.rename), n = clean(a.name, 40);
		if (!length(n)) bad('請填寫名稱');
		v.name = n;
		write_json(OWN, o);
		reply('200 OK', view(o));
	}
	if (read_json(RUN + '/import.json', {}).state == 'running' && run('pgrep -f "vpnhub-client (own-try|import-safe)"').code == 0)
		reply('409 Conflict', { error: '上一次更改還未完成，請稍等' });
	if (a.remove != null) {
		const was = active(o);
		if (a.remove == 'hub') {
			for (let k in ['sub_url', 'pin']) cfg_set(k, null);
			if (was) { ctx.commit('vpnhub_client'); reply('200 OK', view(o)); }
		} else {
			find(a.remove);
			o.list = filter(o.list, (v) => v.id != a.remove);
			if (a.remove == o.use) o.use = '';
			write_json(OWN, o);
			if (was?.id != a.remove) reply('200 OK', view(o));
		}
		// The one in use is gone: the internet goes on without a VPN.
		cfg_set('source', null);
		const left = length(cfg('sub_url', '')) > 0;
		if (left) cfg_set('enabled', '0');
		ctx.commit('vpnhub_client');
		system(`( ${CLIENT} ${left ? 'update force' : 'forget'} ) </dev/null >/dev/null 2>&1 &`);
		reply('200 OK', view(o));
	}
	if (a.add != null) add(o, a.add);
	if (a.use != null) {
		if (a.use == 'hub') { if (!length(cfg('sub_url', ''))) bad('未加入 VPN-HUB'); attempt(o, ''); }
		o.use = find(a.use).id;
		attempt(o, 'own');
	}
	if (a.place != null) {
		const v = find(a.id);
		if (!v.key) bad('這個 VPN 沒有地點可以選');
		const e = set_place(v, '' + a.place);
		if (e) bad(e);
		o.use = v.id;
		attempt(o, 'own');
	}
	bad('不明的要求');
}

// ---- for vpnhub-client ----

function refresh() {
	let o = load();
	const v = active(o);
	if (!v) return 1;
	const was = sprintf('%J', v.lines);
	if (v.key && v.place?.id) set_place(v, v.place.id);
	else if (v.url) {
		const r = fetch(v.url), l = r.code == 200 ? parse_links(r.body) : [];
		if (length(l)) v.lines = l;
	}
	if (sprintf('%J', v.lines) == was) return 1;
	write_json(OWN, o);
	return 0;
}

// A VPN just added gets a second server before its key is blamed. A place
// that was picked stays.
function other() {
	let o = load();
	const v = active(o), p = read_json(PREV, null);
	if (!v?.key || !p?.any) return 1;
	const host = v.lines[0].end.peers[0].address;
	if (set_place(v, null, host) || v.lines[0].end.peers[0].address == host) return 1;
	write_json(OWN, o);
	return 0;
}

// Some broadband (PPPoE, DS-Lite, mobile) loses full-size packets on the way
// without a word: the handshake works, then nothing else gets through.
const SMALL = 1280;
function smaller() {
	let o = load();
	const v = active(o), l = v?.lines?.[0];
	if (l?.end?.type != 'wireguard' || (v.mtu ?? l.end.mtu) <= SMALL) return 1;
	v.mtu = SMALL;
	write_json(OWN, o);
	return 0;
}

// What fits in one packet of the broadband.
function wan_mtu() {
	const dev = match(run('ip -4 route show default').out, / dev ([^ \n]+)/)?.[1];
	const n = +trim((dev ? readfile(`/sys/class/net/${dev}/mtu`) : null) ?? '');
	return n >= SMALL ? n : 1500;
}

// WireGuard's own tools make private keys with these bits set; a key
// without them that no server answers is most likely the public one.
function looks_public(key) {
	const k = b64(key ?? '');
	return length(k) == 32 && !!((ord(k, 0) & 7) || (ord(k, 31) & 0xc0) != 0x40);
}

// The same shape as the hub's profile (gen/client.go), so that compose.uc
// can add the devices, the domains and the quiet line groups.
function profile(out, info, bypass, secret, ipv6) {
	const v = active(load());
	if (!v) return 1;
	let outs = [], ends = [], tags = [], tunnels = [];
	for (let l in v.lines) {
		if (l.end) {
			let e = { ...l.end, tag: l.tag };
			if (e.type == 'wireguard') e.mtu = min(e.mtu, v.mtu ?? e.mtu, max(SMALL, wan_mtu() - (index(e.peers[0].address, ':') < 0 ? 60 : 80)));
			push(ends, e); push(tunnels, l.tag);
		}
		else { push(outs, { ...l.out, tag: l.tag }); push(tags, l.tag); }
	}
	const all = [...(length(tags) ? ['auto'] : []), ...tags, ...tunnels, 'direct'];
	let groups = [{ type: 'selector', tag: 'proxy', outbounds: all, default: all[0], interrupt_exist_connections: false }];
	if (length(tags)) push(groups, { type: 'urltest', tag: 'auto', outbounds: tags, url: PROBE, interval: '3m', tolerance: 100, idle_timeout: '5m', interrupt_exist_connections: false });

	let rules = [
		{ action: 'sniff' },
		{ protocol: 'dns', action: 'hijack-dns' },
		{ ip_is_private: true, outbound: 'direct' }
	], dns = [{ domain_suffix: ['vpnhub-router.internal'], action: 'route', server: 'system' }], sets = [];
	if (bypass) for (let t in ['geosite-cn', 'geoip-cn'])
		if (stat(`${CONF}/${t}.srs`)?.size > 0) push(sets, { type: 'local', tag: t, format: 'binary', path: `${CONF}/${t}.srs` });
	if (length(sets)) push(rules, { rule_set: map(sets, (s) => s.tag), outbound: 'direct' });
	if (filter(sets, (s) => s.tag == 'geosite-cn')[0]) push(dns, { rule_set: 'geosite-cn', action: 'route', server: 'local' });
	// Browsers fall back to HTTPS at once where the line carries no UDP.
	if (length(tags)) push(rules, { network: ['udp'], port: [443], action: 'reject' });
	// The provider's own name servers too: some let no others through.
	const own_dns = map(length(ends) ? DNS[v.kind] ?? v.dns ?? [] : [], (a, i) => ({ type: 'udp', tag: 'remote-own-' + i, server: a, detour: 'proxy' }));
	const ask = ['remote', 'remote-2', ...map(own_dns, (d) => d.tag)];
	for (let t in ask) push(dns, { action: 'evaluate', tag: t, server: t, timeout: '3s' });
	for (let t in ask) for (let code in ['NOERROR', 'NXDOMAIN'])
		push(dns, { match_response: t, response_rcode: code, action: 'respond', race: true });

	const here = region();
	let p = {
		log: { level: 'warn', timestamp: true },
		dns: {
			servers: [
				{ type: 'https', tag: 'remote', server: '1.1.1.1', detour: 'proxy' },
				{ type: 'udp', tag: 'local', server: here == 'CN' || !length(here) ? '223.5.5.5' : '1.1.1.1' },
				{ type: 'local', tag: 'system' },
				{ type: 'https', tag: 'remote-2', server: '8.8.8.8', detour: 'proxy' },
				...own_dns,
				{ type: 'tcp', tag: 'remote-last', server: '8.8.8.8', detour: 'proxy' }
			],
			rules: dns, final: 'remote-last', strategy: 'ipv4_only'
		},
		inbounds: [
			{
				type: 'tun', tag: 'tun-in', address: ipv6 ? ['172.19.0.1/30', 'fdfe:dcba:9876::1/126'] : ['172.19.0.1/30'], mtu: 9000,
				auto_route: true, strict_route: true, auto_redirect: true, stack: 'system'
			},
			{ type: 'mixed', tag: 'mixed-in', listen: '127.0.0.1', listen_port: 2080 }
		],
		outbounds: [...groups, ...outs, { type: 'direct', tag: 'direct' }],
		route: { rules, final: 'proxy', default_domain_resolver: 'local', auto_detect_interface: true },
		experimental: { cache_file: { enabled: true }, clash_api: { external_controller: '127.0.0.1:9090', secret } }
	};
	if (length(sets)) p.route.rule_set = sets;
	if (length(ends)) p.endpoints = ends;
	writefile(out, sprintf('%.J\n', p));
	system('chmod 600 ' + q(out));
	write_json(info, { nodes: map(v.lines, (l) => ({ tag: l.tag, proto: l.proto, port: l.port, network: l.network })) });
	return 0;
}

// For status --json.
function about() {
	const v = active(load());
	if (!v) return 1;
	const p = v.place;
	print(sprintf('%J', { id: v.id, kind: v.kind, name: v.name, place: p ?? null, places: !!v.key }));
	return 0;
}

const method = ARGV[1] ?? 'GET';
switch (ARGV[0]) {
case 'vpn': {
	const a = method == 'POST' ? parse(readfile('/dev/stdin') ?? '') : {};
	if (type(a) != 'object') bad('invalid JSON');
	op_vpn(method, a);
	break;
}
case 'profile': exit(profile(ARGV[1], ARGV[2], ARGV[3] == '1', ARGV[4], ARGV[5] == '1'));
case 'refresh': exit(refresh());
case 'undo': undo(ARGV[1]); exit(0);
case 'other': exit(other());
case 'smaller': exit(smaller());
case 'public-key': exit(looks_public(active(load())?.lines?.[0]?.end?.private_key) ? 0 : 1);
case 'keep': keep(); exit(0);
case 'about': exit(about());
}
