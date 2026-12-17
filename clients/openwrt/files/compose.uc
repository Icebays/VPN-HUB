// Builds the sing-box config the router runs from the hub profile plus the
// local rules kept in UCI (/etc/config/vpnhub_client):
//
//   config device             one per LAN device with its own mode
//     option mac  'aa:bb:cc:dd:ee:ff'
//     option name 'iPad'
//     option mode 'global' | 'direct'   (no section = split, the router default)
//   config vpnhub 'main'
//     list proxy_domain  'example.com'   always through the VPN
//     list direct_domain 'bank.hk'       never through the VPN
//
// Rule order, inserted after the hub's sniff / DNS / private-address rules:
// direct devices, direct domains, proxy domains, global devices, then the
// hub's own rules (mainland bypass) and its final proxy.
//
//   ucode compose.uc <hub profile> <output>

import { readfile, writefile } from 'fs';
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

let global_macs = [], direct_macs = [];
ctx.foreach('vpnhub_client', 'device', (s) => {
	const mac = lc(s.mac ?? '');
	if (!match(mac, mac_re)) return;
	if (s.mode == 'global') push(global_macs, mac);
	else if (s.mode == 'direct') push(direct_macs, mac);
});

const direct = split_targets(ctx.get('vpnhub_client', 'main', 'direct_domain'));
const proxy = split_targets(ctx.get('vpnhub_client', 'main', 'proxy_domain'));

const route = profile.route ??= {};
const rules = route.rules ??= [];
const proxy_tag = route.final ?? 'proxy';
const direct_tag = 'direct';

function target_rules(t, outbound) {
	let r = [];
	if (length(t.domains)) push(r, { domain_suffix: t.domains, action: 'route', outbound });
	if (length(t.cidrs)) push(r, { ip_cidr: t.cidrs, action: 'route', outbound });
	return r;
}

let added = [];
if (length(direct_macs)) push(added, { source_mac_address: direct_macs, action: 'route', outbound: direct_tag });
push(added, ...target_rules(direct, direct_tag));
push(added, ...target_rules(proxy, proxy_tag));
if (length(global_macs)) push(added, { source_mac_address: global_macs, action: 'route', outbound: proxy_tag });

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

// MAC rules need sing-box to look LAN addresses up in the neighbour table.
if (length(global_macs) || length(direct_macs))
	route.find_neighbor = true;

// Resolve custom domains like their traffic goes: direct ones with the local
// resolver, proxied ones with the remote one.
const dns = profile.dns;
if (dns && (length(direct.domains) || length(proxy.domains))) {
	let tags = {};
	for (let s in as_list(dns.servers)) tags[s.tag] = true;
	let dr = dns.rules ??= [];
	let first = [];
	if (length(direct.domains) && tags.local) push(first, { domain_suffix: direct.domains, action: 'route', server: 'local' });
	if (length(proxy.domains) && tags.remote) push(first, { domain_suffix: proxy.domains, action: 'route', server: 'remote' });
	splice(dr, 0, 0, ...first);
}

writefile(out, sprintf('%.J\n', profile));
print(sprintf('%d device rule(s), %d direct and %d proxy target(s)\n',
	length(global_macs) + length(direct_macs),
	length(direct.domains) + length(direct.cidrs),
	length(proxy.domains) + length(proxy.cidrs)));
