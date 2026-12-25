'use strict';
'require baseclass';
'require rpc';
'require fs';
'require network';
'require vhos.kit as kit';

/*
 * vhOS: "LAN devices" on the status overview, drawn as a radar scan.
 * Who is online comes from the router's ARP table (LAN side only) and the Wi-Fi
 * association lists; names from DHCP leases and LuCI's host hints. The device type
 * is a best guess from the host name and the MAC address.
 * Shown only while the vhOS theme is in use.
 */

const callHostHints = rpc.declare({ object: 'luci-rpc', method: 'getHostHints', expect: { '': {} } });
const callLeases = rpc.declare({ object: 'luci-rpc', method: 'getDHCPLeases', expect: { '': {} } });

function hash(s) {
	let h = 2166136261;
	for (let i = 0; i < s.length; i++)
		h = Math.imul(h ^ s.charCodeAt(i), 16777619);
	return h >>> 0;
}

const { svg } = kit;

const SWEEP = 4; /* seconds per turn */

return baseclass.extend({
	title: '區域網絡裝置',

	active() {
		return /\/vhos\/?$/.test(L.env.media || '');
	},

	load() {
		if (!this.active())
			return Promise.resolve(null);

		return Promise.all([
			L.resolveDefault(callHostHints(), {}),
			L.resolveDefault(callLeases(), {}),
			L.resolveDefault(fs.read_direct('/proc/net/arp'), ''),
			L.resolveDefault(network.getWANNetworks(), []),
			L.resolveDefault(network.getWAN6Networks(), []),
			L.resolveDefault(network.getNetworks(), []),
			L.resolveDefault(network.getWifiNetworks(), []).then(nets => Promise.all(nets.map(n =>
				L.resolveDefault(n.getAssocList(), []).then(list => ({ net: n, list: list }))
			)))
		]);
	},

	collect(data) {
		const [ hints, leases, arp, wan, wan6, nets, wifi ] = data;
		const wanDevs = {};
		const devices = {};
		const dev = n => { const d = n.getL3Device && n.getL3Device(); return d ? d.getName() : null; };
		const wanNames = {};

		/* Skip neighbours on upstream-only interfaces: the ISP gateway is not a
		   LAN device. An interface that also carries a LAN network stays, and so
		   does "lan" itself when it holds the default route (access-point mode). */
		wan.concat(wan6).filter(n => n.getName() != 'lan').forEach(n => { wanNames[n.getName()] = true; if (dev(n)) wanDevs[dev(n)] = true; });
		nets.forEach(n => { if (!wanNames[n.getName()] && n.getName() != 'loopback' && dev(n)) delete wanDevs[dev(n)]; });

		const get = (mac) => {
			mac = mac.toUpperCase();
			if (!devices[mac])
				devices[mac] = { mac: mac, ips: [], name: null, online: false, wifi: null };
			return devices[mac];
		};

		String(arp || '').split('\n').slice(1).forEach(line => {
			const f = line.trim().split(/\s+/);
			/* IP, HW type, flags, MAC, mask, device; flags 0x2 = complete */
			if (f.length < 6 || f[3] == '00:00:00:00:00:00' || wanDevs[f[5]])
				return;
			const d = get(f[3]);
			if (f[2] != '0x0') d.online = true;
			if (d.ips.indexOf(f[0]) < 0) d.ips.push(f[0]);
		});

		(wifi || []).forEach(w => (w.list || []).forEach(sta => {
			const d = get(sta.mac);
			const f = w.net.getFrequency ? w.net.getFrequency() : null;
			d.online = true;
			d.wifi = { band: f ? (f >= 5.9 ? '6 GHz' : f >= 4.9 ? '5 GHz' : '2.4 GHz') : 'Wi-Fi', signal: sta.signal };
		}));

		(Array.isArray(leases.dhcp_leases) ? leases.dhcp_leases : []).forEach(l => {
			if (!l.macaddr) return;
			const d = get(l.macaddr);
			if (l.hostname && !d.name) d.name = l.hostname;
			if (l.ipaddr && d.ips.indexOf(l.ipaddr) < 0) d.ips.unshift(l.ipaddr);
		});

		Object.keys(devices).forEach(mac => {
			const h = hints[mac];
			const d = devices[mac];
			if (h && h.name && !d.name) d.name = h.name;
			Object.assign(d, kit.guess(d.name, mac));
			/* A private MAC that is online but not on Wi-Fi (or on a router without
			   Wi-Fi) is more often a VM or container than a phone. */
			if (d.random && !d.wifi && (d.online || !wifi.length))
				d.kind = 'other';
		});

		return Object.values(devices).sort((a, b) =>
			(b.online - a.online) || (!a.name - !b.name) || String(a.name || '').localeCompare(String(b.name || '')) || a.mac.localeCompare(b.mac));
	},

	renderRadar(list, online) {
		const rings = [ 30, 58, 86 ].map(r => svg('circle', { 'class': 'vh-ring', r: r }));
		const dots = list.map(d => {
			const h = hash(d.mac);
			const a = (h % 360) * Math.PI / 180;
			const r = 22 + (h >>> 9) % 64;
			const x = (Math.cos(a) * r).toFixed(1), y = (Math.sin(a) * r).toFixed(1);
			/* the dot lights up when the beam passes over it */
			const delay = -(((Date.now() / 1000) % SWEEP) - ((h % 360) / 360) * SWEEP + SWEEP) % SWEEP;
			return svg('circle', { 'class': 'vh-dot' + (d.online ? '' : ' off'), cx: x, cy: y, r: d.online ? 3.6 : 2.8,
				'style': d.online ? 'animation-delay:%.2fs'.format(delay) : '' }, [ svg('title', {}, []) ]);
		});
		dots.forEach((c, i) => { c.firstChild.textContent = list[i].name || list[i].mac; });

		const sweep = svg('g', { 'class': 'vh-sweep', 'style': 'animation-delay:-%.2fs'.format((Date.now() / 1000) % SWEEP) }, [
			svg('path', { 'class': 'vh-wedge', d: 'M0 0 L90 0 A90 90 0 0 0 63.6 -63.6 Z' }),
			svg('line', { 'class': 'vh-beamline', x1: 0, y1: 0, x2: 90, y2: 0 })
		]);

		return E('div', { 'class': 'vh-radar' }, [
			svg('svg', { 'viewBox': '-100 -100 200 200', 'aria-hidden': 'true' }, rings.concat([
				svg('line', { 'class': 'vh-ring', x1: -90, y1: 0, x2: 90, y2: 0 }),
				svg('line', { 'class': 'vh-ring', x1: 0, y1: -90, x2: 0, y2: 90 }),
				sweep
			], dots, [ svg('circle', { 'class': 'vh-core', r: 4 }) ])),
			E('div', { 'class': 'vh-radar-count' }, [ E('b', {}, [ String(online) ]), E('span', {}, [ '部裝置在線' ]) ])
		]);
	},

	render(data) {
		if (!data || !this.active())
			return null;

		const list = this.collect(data);
		const online = list.filter(d => d.online);
		const counts = {};
		online.forEach(d => { counts[d.kind] = (counts[d.kind] || 0) + 1; });
		const wifi = online.filter(d => d.wifi).length;

		const kinds = Object.keys(kit.KINDS).filter(k => counts[k]).map(k =>
			E('li', {}, [ kit.icon(k), E('span', {}, [ kit.KINDS[k] ]), E('b', {}, [ String(counts[k]) ]) ]));

		const now = new Date();
		const side = E('div', { 'class': 'vh-scan-side' }, [
			kinds.length ? E('ul', { 'class': 'vh-kinds' }, kinds) : E('p', { 'class': 'vh-scan-empty' }, [ '暫時未有裝置連接' ]),
			E('p', { 'class': 'vh-scan-meta' }, [
				E('span', {}, [ 'Wi-Fi %d 部'.format(wifi) ]),
				E('span', {}, [ '有線 %d 部'.format(online.length - wifi) ]),
				E('span', {}, [ '曾連接 %d 部'.format(list.length - online.length) ]),
				E('span', {}, [ '%02d:%02d:%02d 更新'.format(now.getHours(), now.getMinutes(), now.getSeconds()) ])
			])
		]);

		const rows = list.map(d => E('tr', { 'class': 'tr' + (d.online ? '' : ' vh-offline') }, [
			E('td', { 'class': 'td', 'data-title': '裝置' }, [
				E('span', { 'class': 'vh-dev' }, [
					E('i', { 'class': 'vh-dev-ico' + (d.online ? ' on' : '') }, [ kit.icon(d.kind) ]),
					E('span', {}, [
						E('b', {}, [ d.name || '未命名裝置' ]),
						E('small', {}, [ kit.KINDS[d.kind] + (d.vendor ? ' · ' + d.vendor : '') + (d.random ? ' · 隨機 MAC' : ''),
							E('span', { 'class': 'vh-ip' }, [ d.ips[0] ? ' · ' + d.ips[0] : '' ]) ])
					])
				])
			]),
			E('td', { 'class': 'td', 'data-title': 'IP 位址' }, [ d.ips.join('\n') || '—' ]),
			E('td', { 'class': 'td', 'data-title': 'MAC 位址' }, [ E('code', {}, [ d.mac ]) ]),
			E('td', { 'class': 'td', 'data-title': '連接' }, [
				!d.online ? E('span', { 'class': 'vh-pill off' }, [ '離線' ])
				: d.wifi ? E('span', { 'class': 'vh-pill' }, [ d.wifi.band + (d.wifi.signal ? ' %d dBm'.format(d.wifi.signal) : '') ])
				: E('span', { 'class': 'vh-pill' }, [ '有線／在線' ])
			])
		]));

		return E('div', { 'class': 'vh-scan-wrap' }, [
			E('div', { 'class': 'vh-scan' }, [ this.renderRadar(list, online.length), side ]),
			list.length ? E('table', { 'class': 'table vh-devices' }, [
				E('tr', { 'class': 'tr table-titles' }, [
					E('th', { 'class': 'th' }, [ '裝置' ]), E('th', { 'class': 'th' }, [ 'IP 位址' ]),
					E('th', { 'class': 'th' }, [ 'MAC 位址' ]), E('th', { 'class': 'th' }, [ '連接' ])
				])
			].concat(rows)) : ''
		]);
	}
});
