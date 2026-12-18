'use strict';
'require baseclass';
'require rpc';
'require fs';
'require network';

/*
 * vhOS: "LAN devices" on the status overview, drawn as a radar scan.
 * Who is online comes from the router's ARP table (LAN side only) and the Wi-Fi
 * association lists; names from DHCP leases and LuCI's host hints. The device type
 * is a best guess from the host name and the MAC address.
 * Shown only while the vhOS theme is in use.
 */

const callHostHints = rpc.declare({ object: 'luci-rpc', method: 'getHostHints', expect: { '': {} } });
const callLeases = rpc.declare({ object: 'luci-rpc', method: 'getDHCPLeases', expect: { '': {} } });

const KINDS = {
	phone:    { label: '手機',     d: 'M8 3h8a1.5 1.5 0 0 1 1.5 1.5v15A1.5 1.5 0 0 1 16 21H8a1.5 1.5 0 0 1-1.5-1.5v-15A1.5 1.5 0 0 1 8 3zM11 18h2' },
	tablet:   { label: '平板',     d: 'M6 3h12a1.5 1.5 0 0 1 1.5 1.5v15A1.5 1.5 0 0 1 18 21H6a1.5 1.5 0 0 1-1.5-1.5v-15A1.5 1.5 0 0 1 6 3zM11 18h2' },
	computer: { label: '電腦',     d: 'M5 5h14a1 1 0 0 1 1 1v9H4V6a1 1 0 0 1 1-1zM2.5 15h19l-1.5 3.5H4z' },
	tv:       { label: '電視／串流', d: 'M3.5 5h17a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-17a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1zM8 20.5h8' },
	console:  { label: '遊戲機',   d: 'M7 8h10a4.5 4.5 0 0 1 4.3 5.8l-.8 2.7a2.2 2.2 0 0 1-3.7.9L15 15.5H9l-1.8 1.9a2.2 2.2 0 0 1-3.7-.9l-.8-2.7A4.5 4.5 0 0 1 7 8zM8 11v3M6.5 12.5h3M15.5 12h.01M17.5 13.5h.01' },
	iot:      { label: '智能家居', d: 'M9 17h6M10 20.5h4M12 3a6 6 0 0 1 3.6 10.8c-.7.5-1.1 1.3-1.1 2.2h-5c0-.9-.4-1.7-1.1-2.2A6 6 0 0 1 12 3z' },
	printer:  { label: '打印機',   d: 'M7 9V4h10v5M7 17H5a1.5 1.5 0 0 1-1.5-1.5v-5A1.5 1.5 0 0 1 5 9h14a1.5 1.5 0 0 1 1.5 1.5v5A1.5 1.5 0 0 1 19 17h-2M7 14h10v6H7z' },
	net:      { label: '網絡設備', d: 'M4 14h16v5H4zM7.5 16.5h.01M11 16.5h.01M8 14l-2-6M16 14l2-6M9.5 7a3.5 3.5 0 0 1 5 0' },
	other:    { label: '其他',     d: 'M12 8.5a3.5 3.5 0 1 0 0 7a3.5 3.5 0 1 0 0-7M12 3v2.5M12 18.5V21M3 12h2.5M18.5 12H21' }
};

/* Host-name patterns, checked in this order. */
const NAME_RULES = [
	[ 'tablet',   /平板|ipad|galaxy-?tab|\btab[-_ ]|matepad|mipad|xiaomi-?pad|kindle|fire-?hd/i ],
	[ 'console',  /遊戲機|playstation|\bps[345]\b|ps[345]-|xbox|nintendo|switch-?lite|^switch|steam-?deck/i ],
	[ 'tv',       /電視|機頂盒|\btv\b|-tv|tv-|smarttv|chromecast|roku|apple-?tv|fire-?tv|firestick|shield|bravia|webos|tizen|mibox|mi-?box|xiaomi-?tv|hisense|tcl/i ],
	[ 'phone',    /手機|iphone|android|galaxy|\bsm-[a-z]\d|pixel|redmi|xiaomi|\bmi-?\d|poco|huawei|honor|oppo|vivo|oneplus|realme|nokia|motorola|moto-|nothing-?phone|meizu/i ],
	[ 'computer', /電腦|筆電|macbook|imac|mac-?mini|mac-?studio|mac-?pro|desktop-|laptop-|thinkpad|surface|windows|ubuntu|debian|fedora|\barch\b|manjaro|\bmint\b|raspberrypi|\bpi\b|-pc\b|^pc-|workstation|\bnas\b|synology|diskstation|qnap|truenas|unraid/i ],
	[ 'printer',  /打印機|印表機|printer|epson|canon|brother|\bhp[0-9a-f]{6}|deskjet|laserjet|officejet/i ],
	[ 'iot',      /插座|燈泡|攝影機|鏡頭|掃地|^esp[_-]|esp32|esp8266|tasmota|shelly|tuya|sonoff|yeelight|\bhue\b|\bnest\b|\becho\b|alexa|homepod|camera|\bcam\b|ipcam|ring-|roborock|roomba|vacuum|\bplug\b|\bbulb\b|zigbee|aqara|xiaomi-?(?:gateway|sensor)/i ],
	[ 'net',      /路由|openwrt|router|\bap\b|-ap\b|unifi|tp-?link|mesh|repeater|extender|asus-?rt|\brt-/i ]
];

/* A few vendor prefixes that say a lot about the device. */
const OUI = {
	'B8:27:EB': [ 'computer', 'Raspberry Pi' ], 'DC:A6:32': [ 'computer', 'Raspberry Pi' ], 'E4:5F:01': [ 'computer', 'Raspberry Pi' ],
	'D8:3A:DD': [ 'computer', 'Raspberry Pi' ], '2C:CF:67': [ 'computer', 'Raspberry Pi' ],
	'24:0A:C4': [ 'iot', 'Espressif' ], '30:AE:A4': [ 'iot', 'Espressif' ], '84:F3:EB': [ 'iot', 'Espressif' ], 'A4:CF:12': [ 'iot', 'Espressif' ],
	'EC:FA:BC': [ 'iot', 'Espressif' ], '24:6F:28': [ 'iot', 'Espressif' ], '7C:9E:BD': [ 'iot', 'Espressif' ], '3C:71:BF': [ 'iot', 'Espressif' ],
	'BC:DD:C2': [ 'iot', 'Espressif' ], 'C8:2B:96': [ 'iot', 'Espressif' ], '08:3A:F2': [ 'iot', 'Espressif' ],
	'00:50:56': [ 'computer', 'VMware' ], '00:0C:29': [ 'computer', 'VMware' ], '52:54:00': [ 'computer', 'QEMU' ], '08:00:27': [ 'computer', 'VirtualBox' ],
	'00:15:5D': [ 'computer', 'Hyper-V' ]
};

function guess(name, mac) {
	const oui = OUI[mac.substring(0, 8)];
	for (const [ kind, re ] of NAME_RULES)
		if (name && re.test(name))
			return { kind, vendor: oui ? oui[1] : null };
	if (oui)
		return { kind: oui[0], vendor: oui[1] };
	/* A "locally administered" address: the private, random MAC that phones
	   (and some laptops) use on Wi-Fi by default. */
	if (parseInt(mac.substring(1, 2), 16) & 2)
		return { kind: 'phone', vendor: null, random: true };
	return { kind: 'other', vendor: null };
}

function hash(s) {
	let h = 2166136261;
	for (let i = 0; i < s.length; i++)
		h = Math.imul(h ^ s.charCodeAt(i), 16777619);
	return h >>> 0;
}

function svg(tag, attrs, children) {
	const el = document.createElementNS('http://www.w3.org/2000/svg', tag);
	for (const k in attrs)
		el.setAttribute(k, attrs[k]);
	(children || []).forEach(c => el.appendChild(c));
	return el;
}

function icon(kind) {
	return svg('svg', { 'viewBox': '0 0 24 24', 'class': 'vh-ico', 'aria-hidden': 'true' }, [ svg('path', { d: KINDS[kind].d }) ]);
}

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
			Object.assign(d, guess(d.name, mac));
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

		const kinds = Object.keys(KINDS).filter(k => counts[k]).map(k =>
			E('li', {}, [ icon(k), E('span', {}, [ KINDS[k].label ]), E('b', {}, [ String(counts[k]) ]) ]));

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
					E('i', { 'class': 'vh-dev-ico' + (d.online ? ' on' : '') }, [ icon(d.kind) ]),
					E('span', {}, [
						E('b', {}, [ d.name || '未命名裝置' ]),
						E('small', {}, [ KINDS[d.kind].label + (d.vendor ? ' · ' + d.vendor : '') + (d.random ? ' · 隨機 MAC' : ''),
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
