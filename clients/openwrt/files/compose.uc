// Builds the sing-box config the router runs from the hub profile plus the
// local rules kept in UCI (/etc/config/vpnhub_client):
//
//   config device             one per LAN device with its own mode
//     option mac  'aa:bb:cc:dd:ee:ff'
//     option name 'iPad'
//     option mode 'global' | 'direct' | 'hop'  (no section = split, the router default)
//   config vpnhub 'main'
//     list proxy_domain  'example.com'   always through the VPN
//     list direct_domain 'bank.hk'       never through the VPN
//     list hop_domain    'netflix.com'   through the VPN and on to the Multi Hop exit
//     list service       'youtube=proxy' the same for a service in services.json
//     option default_mode 'global'       devices without a section of their own
//   config guest 'guest'      guest Wi-Fi: cidr, mode 'direct' | 'split' | 'vpn'
//
// Rule order, inserted after the hub's sniff / DNS / private-address rules:
// direct devices, direct domains, hop domains, proxy domains, hop devices,
// global devices, then the hub's own rules (mainland bypass) and its final
// proxy. Without Multi Hop in the hub profile (no "hop" outbound), hop
// devices and domains are treated as global / proxy.
//
// With "quiet" as the third argument the lines are also put the quiet way, as
// the app does (withNode in controller.dart): "line" holds them, the one to
// start on first, and "proxy" is the core's "keep" outbound, which carries the
// traffic over that line and moves on when it stops answering. The hub's own
// groups test every protocol all the time, which gives the hub away on a
// network that watches for it. WireGuard and OpenVPN are easy to recognise and
// greet the hub as soon as they are there: only one picked by hand is.
//
//   ucode compose.uc <hub profile> <output> [quiet]

import { readfile, writefile, lsdir, stat } from 'fs';
import { cursor } from 'uci';

const src = ARGV[0], out = ARGV[1];
const profile = json(readfile(src));
const ctx = cursor();

const mac_re = /^[0-9a-f]{2}(:[0-9a-f]{2}){5}$/;
const domain_re = /^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$/;
const cidr_re = /^[0-9a-f:.]+(\/[0-9]{1,3})?$/;

function as_list(v) {
	if (v == null) return [];
	return type(v) == 'array' ? v : [v];
}

// Domains become domain_suffix (example.com also matches www.example.com);
// IP addresses and CIDRs become ip_cidr.
function split_targets(list) {
	let domains = [], cidrs = [];
	for (let raw in as_list(list)) {
		let v = lc(trim(raw));
		v = replace(v, /^\*?\./, '');
		if (match(v, domain_re) && !match(v, /^[0-9.]+$/))
			push(domains, v);
		else if (match(v, cidr_re) && (index(v, '.') >= 0 || index(v, ':') >= 0))
			push(cidrs, v);
	}
	return { domains, cidrs };
}

let has_hop = false;
for (let o in as_list(profile.outbounds))
	if (o.tag == 'hop') has_hop = true;

let global_macs = [], direct_macs = [], hop_macs = [], listed_macs = [];
ctx.foreach('vpnhub_client', 'device', (s) => {
	const mac = lc(s.mac ?? '');
	if (!match(mac, mac_re)) return;
	if (s.mode) push(listed_macs, mac);
	if (s.mode == 'global' || (s.mode == 'hop' && !has_hop)) push(global_macs, mac);
	else if (s.mode == 'direct') push(direct_macs, mac);
	else if (s.mode == 'hop') push(hop_macs, mac);
});

// Services picked in the app add their addresses to the same lists; the
// person's own domains come first.
let by_service = { proxy: [], direct: [], hop: [] };
let service_list = [];
try { service_list = json(readfile('/usr/share/vpnhub-client/services.json')) ?? []; } catch (e) {}
for (let v in as_list(ctx.get('vpnhub_client', 'main', 'service'))) {
	const p = split(v, '=');
	for (let s in service_list)
		if (s.id == p[0] && by_service[p[1]]) push(by_service[p[1]], ...s.domains, ...(s.cidrs ?? []));
}
function targets(kind) {
	return split_targets([...as_list(ctx.get('vpnhub_client', 'main', kind + '_domain')), ...by_service[kind]]);
}
const direct = targets('direct'), proxy = targets('proxy'), hop = targets('hop');

const default_mode = ctx.get('vpnhub_client', 'main', 'default_mode') ?? 'split';
const guest = ctx.get_all('vpnhub_client', 'guest');
const guest_cidr = guest?.enabled == '1' && match(guest.cidr ?? '', cidr_re) ? guest.cidr : null;

const route = profile.route ??= {};
const rules = route.rules ??= [];
const proxy_tag = route.final ?? 'proxy';
const direct_tag = 'direct';
const hop_tag = has_hop ? 'hop' : proxy_tag;

function target_rules(t, outbound) {
	let r = [];
	if (length(t.domains)) push(r, { domain_suffix: t.domains, action: 'route', outbound });
	if (length(t.cidrs)) push(r, { ip_cidr: t.cidrs, action: 'route', outbound });
	return r;
}

let added = [];
if (length(direct_macs)) push(added, { source_mac_address: direct_macs, action: 'route', outbound: direct_tag });
push(added, ...target_rules(direct, direct_tag));
push(added, ...target_rules(hop, hop_tag));
push(added, ...target_rules(proxy, proxy_tag));
if (length(hop_macs)) push(added, { source_mac_address: hop_macs, action: 'route', outbound: hop_tag });
if (length(global_macs)) push(added, { source_mac_address: global_macs, action: 'route', outbound: proxy_tag });
if (guest_cidr && guest.mode != 'split') push(added, { source_ip_cidr: [guest_cidr], action: 'route', outbound: guest.mode == 'vpn' ? proxy_tag : direct_tag });
// Devices nobody has set: what new ones get. LAN addresses only, so the
// router's own traffic is left alone.
function lan_cidr() {
	const parts = split(as_list(ctx.get('network', 'lan', 'ipaddr'))[0] ?? '192.168.1.1', '/');
	if (length(parts) > 1) return parts[0] + '/' + parts[1];
	let bits = 0;
	for (let o in split(ctx.get('network', 'lan', 'netmask') ?? '255.255.255.0', '.'))
		for (let n = +o; n > 0; n = (n * 2) & 255) bits++;
	return parts[0] + '/' + bits;
}
const default_out = { global: proxy_tag, direct: direct_tag, hop: hop_tag }[default_mode];
if (default_out) {
	const lan = { source_ip_cidr: [lan_cidr()], action: 'route', outbound: default_out };
	if (!length(listed_macs)) push(added, lan);
	else push(added, {
		type: 'logical', mode: 'and', action: 'route', outbound: default_out,
		rules: [{ source_ip_cidr: lan.source_ip_cidr }, { source_mac_address: listed_macs, invert: true }]
	});
}

if (length(added)) {
	// After the last of sniff / hijack-dns / private addresses.
	let at = 0;
	for (let i = 0; i < length(rules); i++) {
		const r = rules[i];
		if (r.action == 'sniff' || r.action == 'hijack-dns' || r.ip_is_private)
			at = i + 1;
	}
	splice(rules, at, 0, ...added);
}
if (guest_cidr) {
	// Ahead of the private-address rule: sing-box would carry a guest to
	// the home network from the router's side, past the firewall.
	let at = length(rules);
	for (let i = length(rules) - 1; i >= 0; i--) if (rules[i].ip_is_private) at = i;
	splice(rules, at, 0, { source_ip_cidr: [guest_cidr], ip_is_private: true, action: 'reject' });
}

// MAC rules need sing-box to look LAN addresses up in the neighbour table.
if (length(global_macs) || length(direct_macs) || length(hop_macs) || (default_out && length(listed_macs)))
	route.find_neighbor = true;

// Resolve custom domains like their traffic goes: direct ones with the local
// resolver, proxied ones with the remote one.
const dns = profile.dns;
const remote_domains = [...proxy.domains, ...hop.domains];
if (dns && (length(direct.domains) || length(remote_domains))) {
	let tags = {};
	for (let s in as_list(dns.servers)) tags[s.tag] = true;
	let dr = dns.rules ??= [];
	let first = [];
	if (length(direct.domains) && tags.local) push(first, { domain_suffix: direct.domains, action: 'route', server: 'local' });
	if (length(remote_domains) && tags.remote) {
		// Ahead of the mainland rule, with the profile's own fallbacks (a
		// rule per DNS server asked, then its answer); tags are unique.
		for (let r in dr) {
			if (r.action == 'evaluate') push(first, { ...r, tag: r.tag + '-listed', domain_suffix: remote_domains });
			else if (r.match_response) push(first, { ...r, match_response: r.match_response + '-listed', domain_suffix: remote_domains });
		}
		push(first, { domain_suffix: remote_domains, action: 'route', server: dns.final ?? 'remote' });
	}
	splice(dr, 0, 0, ...first);
}

function quiet_lines() {
	const outs = as_list(profile.outbounds);
	const find = (tag, kind) => filter(outs, (o) => o.tag == tag && o.type == kind)[0];
	const sel = find('proxy', 'selector');
	if (!sel) return;
	const proto_of = (o) => o.type == 'vless' ? (o.tls?.reality ? 'vless-reality' : 'vless')
		: o.type == 'vmess' ? (o.transport?.type == 'ws' ? 'vmess-ws' : 'vmess') : o.type == 'openvpn-client' ? 'openvpn' : o.type;
	let proto = {}, tunnel = {};
	for (let o in outs) proto[o.tag] = proto_of(o);
	for (let o in as_list(profile.endpoints)) { proto[o.tag] = proto_of(o); tunnel[o.tag] = true; }
	const all = filter(sel.outbounds, (t) => t != 'auto' && t != 'direct');

	const main = (k) => ctx.get('vpnhub_client', 'main', k);
	let want = null;
	if (main('selection') == 'manual' && main('node'))
		want = index(all, main('node')) >= 0 ? main('node') : filter(all, (t) => proto[t] == main('node_proto'))[0];
	// The hardest to spot first.
	const order = ['vless-reality', 'hysteria2', 'shadowsocks', 'vmess-ws'];
	const rank = (t) => {
		if (want && t == want) return -2;
		if (want && proto[t] == proto[want]) return -1;
		const i = index(order, proto[t]);
		return i < 0 ? 9 : i;
	};
	const place = (list, r) => {
		let by = {};
		for (let i = 0; i < length(list); i++) by[list[i]] = i;
		return sort([...list], (a, b) => (r(a) - r(b)) || (by[a] - by[b]));
	};
	let lines = filter(all, (t) => !tunnel[t] || t == want);
	if (!length(lines)) lines = slice(all, 0, 1);
	if (!length(lines)) return;
	lines = place(lines, rank);

	const url = find('auto', 'urltest')?.url ?? 'https://www.gstatic.com/generate_204';
	let front = [
		{ type: 'keep', tag: 'proxy', outbound: 'line', default: lines[0], url },
		{ type: 'selector', tag: 'line', outbounds: lines, interrupt_exist_connections: false }
	];
	const twin = find('hop', 'urltest');
	if (twin) {
		const tags = place(twin.outbounds, (t) => {
			const i = index(lines, replace(t, /^多跳 /, ''));
			return i < 0 ? length(lines) : i;
		});
		push(front, { type: 'keep', tag: 'hop', outbound: 'hop-line', default: tags[0], url: twin.url ?? url },
			{ type: 'selector', tag: 'hop-line', outbounds: tags, interrupt_exist_connections: false });
	}
	const drop = twin ? ['proxy', 'auto', 'hop'] : ['proxy', 'auto'];
	profile.outbounds = [...front, ...filter(outs, (o) => index(drop, o.tag) < 0)];

	if (profile.endpoints) {
		profile.endpoints = filter(profile.endpoints, (e) => index(all, e.tag) < 0 || index(lines, e.tag) >= 0);
		for (let e in profile.endpoints)
			if (e.type == 'wireguard') for (let peer in as_list(e.peers)) peer.persistent_keepalive_interval ??= 25;
	}
	// The rule lists are fetched while the core starts, before a tunnel is up.
	const plain = filter(lines, (t) => !tunnel[t])[0];
	for (let c in as_list(profile.http_clients))
		if (c.detour == 'proxy' || c.detour == 'auto') c.detour = plain && plain != lines[0] ? plain : 'proxy';
}
if (ARGV[2] == 'quiet') quiet_lines();

// The router's own way around the VPN ("around" in vpnhub-client).
// Static routes lead to networks behind another device: not the VPN's.
let around = [];
ctx.foreach('network', 'route', (r) => {
	const m = match(r.target ?? '', /^([0-9.]+)(\/[0-9]{1,2})?$/);
	if (!m || r.disabled == '1' || m[1] == '0.0.0.0') return;
	let bits = m[2];
	if (!bits && r.netmask) {
		let n = 0;
		for (let o in split(r.netmask, '.')) for (let b = +o; b > 0; b >>= 1) n += b & 1;
		bits = '/' + n;
	}
	push(around, m[1] + (bits || '/32'));
});
if (length(around)) for (let i in as_list(profile.inbounds)) if (i.type == 'tun')
	i.route_exclude_address = [...as_list(i.route_exclude_address), ...around];

profile.inbounds = [...as_list(profile.inbounds), { type: 'mixed', tag: 'around', listen: '127.0.0.1', listen_port: 2082 }];
splice(rules, 0, 0, { inbound: ['around'], action: 'route', outbound: direct_tag });

// No certificates on this router: the core's own list.
let have_ca = false;
for (let f in [...map(lsdir('/etc/ssl/certs') ?? [], (n) => '/etc/ssl/certs/' + n), '/etc/ssl/cert.pem']) if (stat(f)?.size > 0) have_ca = true;
if (!have_ca) profile.certificate ??= { store: 'mozilla' };

writefile(out, sprintf('%.J\n', profile));
print(sprintf('%d device rule(s), %d direct, %d proxy and %d hop target(s)%s\n',
	length(global_macs) + length(direct_macs) + length(hop_macs),
	length(direct.domains) + length(direct.cidrs),
	length(proxy.domains) + length(proxy.cidrs),
	length(hop.domains) + length(hop.cidrs),
	has_hop ? '' : ' (no Multi Hop in the hub profile)'));
