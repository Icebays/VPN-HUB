'use strict';
'require baseclass';
'require fs';
'require ui';

/*
 * vhOS: what the simple and advanced pages share. The router API is the one the VPN-HUB
 * app uses (vpnhub-client api), so both always offer and refuse the same things.
 */

const BIN = '/usr/bin/vpnhub-client';

const ICONS = {
	globe:    'M12 3.5a8.5 8.5 0 1 0 0 17a8.5 8.5 0 1 0 0-17M3.5 12h17M12 3.5c3 3 3 14 0 17M12 3.5c-3 3-3 14 0 17',
	router:   'M5 13h14a1.5 1.5 0 0 1 1.5 1.5V18a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 18v-3.5A1.5 1.5 0 0 1 5 13zM7.5 16.3h.01M11 16.3h.01M16.5 13V5M7.5 13V8',
	devices:  'M4.2 5h10.6A1.2 1.2 0 0 1 16 6.2v7.1a1.2 1.2 0 0 1-1.2 1.2H4.2A1.2 1.2 0 0 1 3 13.3V6.2A1.2 1.2 0 0 1 4.2 5zM6 18h7M17.7 9.5h2.6a1.2 1.2 0 0 1 1.2 1.2v7.1a1.2 1.2 0 0 1-1.2 1.2h-2.6a1.2 1.2 0 0 1-1.2-1.2v-7.1a1.2 1.2 0 0 1 1.2-1.2z',
	wifi:     'M3.5 9.5a12.4 12.4 0 0 1 17 0M6.5 12.8a8 8 0 0 1 11 0M9.4 16a3.8 3.8 0 0 1 5.2 0M12 19h.01',
	key:      'M8 12a4 4 0 1 0 0 8a4 4 0 1 0 0-8M11 13l8.5-8.5M16 8l2.5 2.5',
	guest:    'M9 5a3.3 3.3 0 1 0 0 6.6A3.3 3.3 0 1 0 9 5M3 19c.4-3.2 2.8-5 6-5 1.6 0 3 .5 4 1.3M15.2 16.2a4 4 0 0 1 5.6 0M18 19h.01',
	port:     'M4 5h7v14H4zM11 12h9M17 9l3 3-3 3',
	name:     'M4 6.5h16v11H4zM8 10.5h8M8 13.5h5',
	split:    'M4 12h5l4-6h7M9 12l4 6h7M17.5 3.5 20 6l-2.5 2.5M17.5 15.5 20 18l-2.5 2.5',
	hop:      'M5 14.5a2.3 2.3 0 1 0 0 4.6a2.3 2.3 0 1 0 0-4.6M19 14.5a2.3 2.3 0 1 0 0 4.6a2.3 2.3 0 1 0 0-4.6M12 4.5a2.3 2.3 0 1 0 0 4.6a2.3 2.3 0 1 0 0-4.6M6.2 14.8l4.4-6M17.8 14.8l-4.4-6',
	server:   'M4 5h16v6H4zM4 13h16v6H4zM7.5 8h.01M7.5 16h.01M11 8h5M11 16h5',
	settings: 'M5 7h14M5 12h14M5 17h14M9 5v4M15 10v4M8 15v4',
	backup:   'M5 4h11l3 3v13H5zM8 4v5h7V4M8 20v-6h8v6',
	phone:    'M8.5 3h7A1.5 1.5 0 0 1 17 4.5v15a1.5 1.5 0 0 1-1.5 1.5h-7A1.5 1.5 0 0 1 7 19.5v-15A1.5 1.5 0 0 1 8.5 3zM11 18h2',
	tablet:   'M7 3.5h10a1.5 1.5 0 0 1 1.5 1.5v14a1.5 1.5 0 0 1-1.5 1.5H7A1.5 1.5 0 0 1 5.5 19V5A1.5 1.5 0 0 1 7 3.5zM11 17.5h2',
	computer: 'M5.3 5h13.4A1.3 1.3 0 0 1 20 6.3v9.2H4V6.3A1.3 1.3 0 0 1 5.3 5zM2.5 19h19',
	nas:      'M6.3 3.5h11.4A1.3 1.3 0 0 1 19 4.8v14.4a1.3 1.3 0 0 1-1.3 1.3H6.3A1.3 1.3 0 0 1 5 19.2V4.8a1.3 1.3 0 0 1 1.3-1.3zM10 7v7M14 7v7M8.5 17.5h.01',
	tv:       'M4.3 5h15.4A1.3 1.3 0 0 1 21 6.3v8.9a1.3 1.3 0 0 1-1.3 1.3H4.3A1.3 1.3 0 0 1 3 15.2V6.3A1.3 1.3 0 0 1 4.3 5zM8 20h8',
	console:  'M7 7h10a5.2 5.2 0 0 1 0 10.5H7A5.2 5.2 0 0 1 7 7zM7 10.5V14M5.2 12.2h3.6M16 11h.01M18 13.5h.01',
	iot:      'M9 17h6M10 20h4M12 3.5a5.7 5.7 0 0 0-3.2 10.4V17h6.4v-3.1A5.7 5.7 0 0 0 12 3.5z',
	printer:  'M7 9V4h10v5M7 17H4V9h16v8h-3M7 14h10v6H7z',
	net:      'M4 14h16v5H4zM7.5 16.5h.01M11 16.5h.01M8 14l-2-6M16 14l2-6M9.5 7a3.5 3.5 0 0 1 5 0',
	lan:      'M12 4v5M6 15v-3h12v3M4 15h4v5H4zM10 15h4v5h-4zM16 15h4v5h-4zM9 4h6',
	route:    'M6 15.5a2.3 2.3 0 1 0 0 4.6a2.3 2.3 0 1 0 0-4.6M18 4a2.3 2.3 0 1 0 0 4.6A2.3 2.3 0 1 0 18 4M8.3 17.8H15a3 3 0 0 0 0-6H9a3 3 0 0 1 0-6h6.7',
	system:   'M12 3.5a8.5 8.5 0 1 0 0 17a8.5 8.5 0 1 0 0-17M12 7.5V12l3 2',
	other:    'M12 8.5a3.5 3.5 0 1 0 0 7a3.5 3.5 0 1 0 0-7M12 3v2.5M12 18.5V21M3 12h2.5M18.5 12H21'
};

const KINDS = {
	phone: '手機', tablet: '平板', computer: '電腦', nas: 'NAS', tv: '電視／串流', console: '遊戲機',
	iot: '智能家居', printer: '打印機', net: '網絡設備', other: '其他'
};

/* Host-name patterns, checked in this order. */
const NAME_RULES = [
	[ 'tablet',   /平板|ipad|galaxy-?tab|\btab[-_ ]|matepad|mipad|xiaomi-?pad|kindle|fire-?hd/i ],
	[ 'nas',      /\bnas\b|synology|diskstation|qnap|truenas|unraid|openmediavault/i ],
	[ 'console',  /遊戲機|playstation|\bps[345]\b|ps[345]-|xbox|nintendo|switch-?lite|(?:^|\s)switch|steam-?deck/i ],
	[ 'tv',       /電視|機頂盒|\btv\b|-tv|tv-|smarttv|chromecast|roku|apple-?tv|fire-?tv|firestick|shield|bravia|webos|tizen|mibox|mi-?box|xiaomi-?tv|hisense|tcl/i ],
	[ 'phone',    /手機|iphone|android|galaxy|\bsm-[a-z]\d|pixel|redmi|xiaomi|\bmi-?\d|poco|huawei|honor|oppo|vivo|oneplus|realme|nokia|motorola|moto-|nothing-?phone|meizu/i ],
	[ 'computer', /電腦|筆電|macbook|imac|mac-?mini|mac-?studio|mac-?pro|desktop-|laptop-|thinkpad|surface|windows|ubuntu|debian|fedora|\barch\b|manjaro|\bmint\b|raspberrypi|\bpi\b|-pc\b|^pc-|workstation/i ],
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

const PROTO = {
	'vless-reality': 'VLESS-Reality', 'hysteria2': 'Hysteria2', 'shadowsocks': 'Shadowsocks',
	'vmess-ws': 'VMess-WS', 'vless': 'VLESS', 'vmess': 'VMess', 'trojan': 'Trojan', 'tuic': 'TUIC', 'anytls': 'AnyTLS', 'wireguard': 'WireGuard', 'openvpn': 'OpenVPN'
};

const MODES = [ [ 'global', '全部經 VPN' ], [ 'split', '分流' ], [ 'direct', '直接' ] ];
const HOP_MODE = [ 'hop', '多跳' ];

const regionName = (() => {
	try {
		const dn = new Intl.DisplayNames([ 'zh-Hant' ], { type: 'region' });
		return (cc) => { try { return cc ? dn.of(cc.toUpperCase()) : ''; } catch (e) { return cc; } };
	} catch (e) { return (cc) => cc || ''; }
})();

function append(el, children) {
	(Array.isArray(children) ? children : [ children ]).forEach(c => {
		if (Array.isArray(c)) append(el, c);
		else if (c != null && c !== false && c !== '') el.appendChild(c.nodeType ? c : document.createTextNode(String(c)));
	});
	return el;
}

/* h('div.card', { on: { click } }, children): text is always text, never HTML. */
function h(tag, attrs, children) {
	const parts = tag.split('.');
	const el = document.createElement(parts[0] || 'div');

	if (parts.length > 1)
		el.className = parts.slice(1).join(' ');

	for (const k in attrs || {}) {
		const v = attrs[k];
		if (k == 'on') for (const ev in v) el.addEventListener(ev, v[ev]);
		else if (k == 'value' || k == 'checked' || k == 'disabled' || k == 'selected') el[k] = v;
		else if (typeof v == 'boolean' && k.startsWith('aria-')) el.setAttribute(k, v);
		else if (v === true) el.setAttribute(k, '');
		else if (v != null && v !== false) el.setAttribute(k, v);
	}

	return append(el, children == null ? [] : children);
}

function svg(tag, attrs, children) {
	const el = document.createElementNS('http://www.w3.org/2000/svg', tag);
	for (const k in attrs)
		if (attrs[k] != null) el.setAttribute(k, attrs[k]);
	(children || []).forEach(c => el.appendChild(c));
	return el;
}

let serial = 0;

return baseclass.extend({
	KINDS, MODES, PROTO, regionName, h, svg,

	icon(name) {
		return svg('svg', { 'viewBox': '0 0 24 24', 'class': 'vh-ico', 'aria-hidden': 'true' }, [ svg('path', { d: ICONS[name] || ICONS.other }) ]);
	},

	/* The device type is a best guess from the host name and the MAC address. */
	guess(name, mac) {
		mac = mac.toUpperCase();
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
	},

	/* ---- the router API ---- */

	/* Resolves to the JSON; an error carries the API's own words and its status. */
	api(op, body) {
		const args = [ 'api', op ];
		if (body !== undefined) args.push(JSON.stringify(body));
		return fs.exec(BIN, args).then(r => {
			const out = r.stdout || '';
			const at = out.indexOf('\n');
			const code = parseInt(out);
			let j = null;
			try { j = JSON.parse(out.substring(at + 1)); } catch (e) { /* below */ }
			if (!code || j == null)
				throw new Error((r.stderr || out || '路由器沒有回應').trim().substring(0, 200));
			if (code >= 300) {
				const e = new Error(j.error || out);
				e.status = code;
				throw e;
			}
			return j;
		});
	},

	/* ---- messages ---- */

	fail(e) {
		if (e && e.message) this.note(e.message, 9000, 'danger');
	},

	say(text) { this.note(text, 3500, 'info'); },

	/* A message that goes away by itself (LuCI has its own only since 24.10). */
	note(text, ms, kind) {
		const n = ui.addNotification(null, h('p', {}, text), kind);
		window.setTimeout(() => { if (n && n.parentNode) n.remove(); }, ms);
	},

	ask(title, text, ok, danger) {
		return new Promise(resolve => {
			const end = (v) => () => { ui.hideModal(); resolve(v); };
			ui.showModal(title, [
				h('p', {}, text),
				h('div.right', {}, [
					h('button.btn', { type: 'button', on: { click: end(false) } }, '取消'),
					h('button.btn.' + (danger ? 'danger' : 'primary'), { type: 'button', on: { click: end(true) } }, ok)
				])
			]);
		});
	},

	/* ---- pieces ---- */

	button(text, fn, cls) {
		const b = h('button.btn' + (cls ? '.' + cls : ''), { type: 'button' }, text);
		b.addEventListener('click', () => {
			if (b.classList.contains('spinning')) return;
			b.classList.add('spinning');
			b.disabled = true;
			Promise.resolve().then(fn).catch(e => this.fail(e)).then(() => { b.classList.remove('spinning'); b.disabled = false; });
		});
		return b;
	},

	/* A card; "sub" explains it in a line. What a list is added to with goes at its top right,
	   what a form is saved with (button.wide) at its foot. */
	card(title, children, sub, action) {
		const top = title ? h('h3', {}, title) : null;
		return h('section.vh-box', {}, [ action ? h('header', {}, [ top, action ]) : top, sub ? h('p.vh-sub', {}, sub) : null, children ]);
	},

	row(label, value, cls) {
		return h('div.vh-row' + (cls ? '.' + cls : ''), {}, [ h('span', {}, label), h('span.vh-val', {}, value) ]);
	},

	/* A row that leads to another page. */
	link_row(label, value, page) {
		return h('a.vh-row', { href: this.link(page) }, [ h('span', {}, label), h('span.vh-val', {}, value) ]);
	},

	field(label, input, hint) {
		const id = 'vhf' + (++serial);
		const ctl = input.matches('input,select,textarea') ? input : input.querySelector('input,select,textarea');
		if (ctl && !ctl.id) ctl.id = id;
		return h('div.vh-f', {}, [ h('label', { 'for': ctl ? ctl.id : null }, label), input, hint ? h('small', {}, hint) : null ]);
	},

	input(value, attrs) {
		return h('input', Object.assign({ type: 'text', autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false', value: value == null ? '' : value }, attrs));
	},

	/* A password with a button that shows it. */
	secret(value, attrs) {
		const i = this.input(value, Object.assign({ type: 'password', autocomplete: 'new-password' }, attrs));
		const b = h('button.vh-show', { type: 'button', on: { click: () => {
			const show = i.type == 'password';
			i.type = show ? 'text' : 'password';
			b.textContent = show ? '隱藏' : '顯示';
		} } }, '顯示');
		const box = h('div.vh-secret', {}, [ i, b ]);
		box.input = i;
		return box;
	},

	select(options, value, onchange) {
		const s = h('select', { on: onchange ? { change: () => onchange(s.value, s) } : {} },
			options.map(o => h('option', { value: o[0], selected: String(o[0]) == String(value) }, o[1])));
		return s;
	},

	/* An on/off row: the switch goes back when the change is refused. */
	toggle(label, on, fn, sub) {
		const i = h('input', { type: 'checkbox', checked: !!on });
		i.addEventListener('change', () => {
			if (!fn) return;
			i.disabled = true;
			Promise.resolve(fn(i.checked)).catch(e => { i.checked = !i.checked; this.fail(e); }).then(() => { i.disabled = false; });
		});
		const r = h('label.vh-row.vh-toggle', {}, [ h('span', {}, [ label, sub ? h('small', {}, sub) : null ]), i ]);
		r.input = i;
		return r;
	},

	/* One of a few choices, side by side. */
	segment(options, value, fn, label) {
		const box = h('div.vh-seg', { role: 'radiogroup', 'aria-label': label });
		const set = (v) => { box.value = v; Array.from(box.children).forEach((b, i) => b.setAttribute('aria-checked', options[i][0] == v)); };
		options.forEach(o => box.appendChild(h('button', { type: 'button', role: 'radio', on: { click: () => {
			const was = box.value;
			if (was == o[0]) return;
			set(o[0]);
			Promise.resolve(fn && fn(o[0])).catch(e => { set(was); this.fail(e); });
		} } }, o[1])));
		set(value);
		return box;
	},

	link(page) { return L.url('admin/vhos', page); },

	/* ---- numbers ---- */

	bytes(n) {
		if (n < 1024) return '%d B'.format(n || 0);
		const u = [ 'KB', 'MB', 'GB', 'TB' ];
		let i = -1;
		do { n /= 1024; i++; } while (n >= 1000 && i < 3);
		return '%s %s'.format(n >= 100 ? n.toFixed(0) : n.toFixed(1), u[i]);
	},

	/* bytes per second -> [ '38.4', 'Mbps' ] */
	rate(b) {
		const k = b * 8 / 1000;
		return k >= 1000 ? [ (k / 1000).toFixed(k >= 100000 ? 0 : 1), 'Mbps' ] : [ k.toFixed(0), 'Kbps' ];
	},

	time(s) {
		const d = Math.floor(s / 86400), hr = Math.floor(s / 3600), m = Math.floor(s / 60);
		return d ? d + ' 日' : hr ? hr + ' 小時' : m ? m + ' 分鐘' : '不足 1 分鐘';
	},

	/* ---- the VPN ---- */

	line(s) {
		const n = ((s.state || {}).nodes || []).filter(x => x.tag == s.current)[0];
		return n ? { name: PROTO[n.proto] || n.proto, delay: n.tested === false || n.delay < 0 ? null : n.delay } : null;
	},

	/* Is there a subscription? Said by the page itself (header.ut), before any request. */
	hasVpn() { return document.body.dataset.vpn == '1'; },

	/* What the VPN is doing, in a word: [ class, text, detail ] */
	vpnState(s, exit) {
		if (!s.configured) return [ 'off', '未加入 VPN', '加入之後，全屋裝置就可以經 VPN 上網' ];
		if (!s.enabled) return [ 'off', '已關閉', '所有裝置現在直接上網' ];
		if (s.trying) return [ 'off', '測試中', '路由器正在連接並測試，最多約一分鐘。用不到就會還原' ];
		if (!s.running) return [ 'bad', '未運行', '路由器的 VPN 程式沒有啟動' ];
		const c = (s.state || {}).condition;
		if (c == 'offline') return [ 'bad', '路由器沒有網絡', '檢查寬頻線和寬頻機' ];
		if (c == 'serverUnreachable') return [ 'bad', '連不到主機', '路由器上到網，但每條線路都沒有回應' ];
		const l = this.line(s);
		if (s.source == 'own' && s.vpn) exit = s.vpn.place;
		const via = exit ? '經 ' + ([ regionName(exit.country), exit.city ].filter((x, i, a) => x && a.indexOf(x) == i).join(' ') || exit.country_name || exit.id) : '';
		return [ 'ok', '已連接', [ via, l ? l.name : '', l && l.delay != null ? l.delay + ' 毫秒' : '' ].filter(x => x).join('，') ];
	},

	/* Mainland sites around the VPN: of use, and to be had, only on a mainland network.
	   A router that could not find out where it is leaves it to the person. */
	bypass(s, fn) {
		const away = s.region && s.region != 'CN';
		const t = this.toggle('國內網站直接上網', !away && s.bypass_cn, fn, away ? '你不處於中國境內' : '只影響用「分流」的裝置');
		if (away) { t.input.disabled = true; t.classList.add('off'); }
		return t;
	},

	/* Where a VPN of one's own goes out: 日本 Tokyo */
	/* The places of a VPN provider to pick from, before there is a VPN of it. */
	placeSelect(kind) {
		const s = this.select([ [ '', '自動選擇（最近的）' ] ], '');
		this.api('vpn', { places: kind }).then(j => s.append(...j.places.map(p => [ p.id, this.place(p) ])
			.sort((x, y) => x[1].localeCompare(y[1], 'zh-Hant')).map(o => h('option', { value: o[0] }, o[1])))).catch(() => {});
		return s;
	},

	place(p) { return p ? [ regionName(p.country) || p.country_name, p.city ].filter((x, i, a) => x && a.indexOf(x) == i).join(' ') : ''; },

	/* ---- client or server ---- */

	isServer() { return document.body.dataset.mode == 'server'; },

	/* The VPN-HUB server on this router: its admin API over the local socket. */
	hub(method, path, body) {
		const args = [ 'api', method, path ];
		if (body !== undefined) args.push(JSON.stringify(body));
		return fs.exec_direct('/usr/bin/vpnhub', args, 'text').then(t => {
			t = String(t || '').trim();
			if (t.startsWith('data:')) return t; /* a QR code */
			const r = JSON.parse(t || 'null');
			if (r && r.error) throw new Error(r.error);
			return r;
		});
	},

	/* Which of the two this router is: one at a time. m: what "mode" answers. */
	modeCard(m) {
		const v = m.server, two = m.mode == 'both';
		const box = this.segment([ [ 'client', '客戶端' ], [ 'server', '伺服器' ] ], two ? '' : m.mode, (to) => this.become(to, m).then(ok => { if (!ok) throw null; }), '這部路由器用作');
		if (!v.ready) box.lastChild.disabled = true;
		return this.card('這部路由器用作', [
			box,
			two ? h('p.vh-bad', {}, '兩個都在運行。揀一個，另一個就會停止。') : null,
			h('p.vh-note', {}, v.ready ? '客戶端：家裏的裝置經 VPN 上網。伺服器：你在外面的手機和電腦連回這部路由器上網。兩個只可以用一個，設定會各自保留。'
				: '客戶端：家裏的裝置經 VPN 上網。這部路由器空間不足，沒有安裝伺服器程式。')
		]);
	},

	/* Resolves to false when the person changed their mind. */
	become(to, m) {
		const v = m.server, fresh = to == 'server' && !v.set;
		const host = this.input(v.host, { placeholder: '例如 home.example.com', inputmode: 'url' }), pw = this.secret('');
		const text = to == 'client' ? '伺服器會停止，連接著它的手機和電腦會斷線。用戶和設定會保留。'
			: fresh ? [ '路由器自己的 VPN 會停止，全屋直接上網。訂閱和設定會保留。', h('div.vh-form', {}, [
				this.field('公開 IP 或域名', host, '其他裝置用它連回來。寬頻 IP 會變的話，先在 DDNS 頁設定域名。'), this.field('管理密碼', pw, '最少 8 個字，用來登入管理面板，用戶名稱是 admin。') ]) ]
			: '路由器自己的 VPN 會停止，全屋直接上網。伺服器會用回之前的用戶和設定。';
		return this.ask(to == 'client' ? '改做客戶端？' : '改做伺服器？', text, to == 'client' ? '改做客戶端' : '改做伺服器').then(ok => {
			if (!ok) return false;
			const wait = () => new Promise(r => window.setTimeout(r, 2000)).then(() => this.api('mode')).then(n => n.state == 'running' ? wait() : n);
			return this.api('mode', fresh ? { mode: to, host: host.value.trim(), password: pw.input.value } : { mode: to }).then(() => {
				ui.showModal(to == 'client' ? '正在改做客戶端' : '正在改做伺服器', [ h('p.spinning', {}, '約半分鐘，請不要關閉這一頁') ]);
				return wait();
			}).then(n => {
				ui.hideModal();
				if (n.state == 'failed') throw new Error(n.error);
				window.location = this.link(to == 'server' ? 'server' : 'home');
				return true;
			}, e => { ui.hideModal(); throw e; });
		});
	},

	/* A change of VPN is tried first; resolves once it works, else says why not. */
	tried() {
		return new Promise(r => window.setTimeout(r, 2000)).then(() => this.api('import')).then(j => {
			if (j.state == 'running') return this.tried();
			if (j.state == 'failed' || j.error) throw new Error(j.error || '這個 VPN 用不到，已還原之前的設定');
		});
	},

	modes(hop) { return hop ? MODES.concat([ HOP_MODE ]) : MODES; },

	/* ---- Wi-Fi changes ----
	   The router goes back to the old settings unless someone confirms over the new ones.
	   A phone on this Wi-Fi loses the page's connection meanwhile, so failures only count
	   once the time is up. */
	confirmWifi(p) {
		if (!p) return Promise.resolve();
		const end = Date.now() + p.seconds * 1000;
		const text = h('p');
		const tick = () => { text.textContent = '新的 Wi-Fi 正在啟動。用這個 Wi-Fi 的裝置要用新名稱和密碼重新連接，然後回到這一頁。確認不到的話，路由器會在 %d 秒後還原舊設定。'.format(Math.max(0, Math.round((end - Date.now()) / 1000))); };
		tick();
		const clock = window.setInterval(tick, 1000);
		ui.showModal('正在套用 Wi-Fi 設定', [ h('div.spinning', {}, '等待路由器確認'), text ]);

		const wait = (ms) => new Promise(r => window.setTimeout(r, ms));
		const attempt = () => wait(4000).then(() => {
			const lost = wait(9000).then(() => { throw new Error('timeout'); });
			return Promise.race([ this.api('confirm', { id: p.id }), lost ]);
		}).catch(e => {
			if (e.status == 410 || Date.now() > end) throw e.status ? e : new Error('路由器已還原舊設定');
			return attempt();
		});
		return attempt().then(() => {
			window.clearInterval(clock);
			ui.hideModal();
			this.say('Wi-Fi 已更改');
		}, e => {
			window.clearInterval(clock);
			ui.hideModal();
			throw e;
		});
	},

	/* The router moves to another address, and this page with it. It keeps the new one once
	   somebody reaches it there, else it goes back. */
	moved(p, was, ip) {
		if (window.location.hostname != was)
			return new Promise(r => window.setTimeout(r, 12000)).then(() => this.api('confirm', { id: p.id })).then(() => { this.say('內網 IP 已改為 ' + ip); });
		const to = window.location.protocol + '//' + ip + (window.location.port ? ':' + window.location.port : '');
		const end = Date.now() + p.seconds * 1000, text = h('p.vh-sub');
		const go = h('a.btn.primary', { href: to + this.link('lan') }, '打開 ' + ip);
		ui.showModal('正在搬到 ' + ip, [
			h('p', {}, '這部裝置會重新取得地址，約半分鐘。之後用 ' + to + ' 進入，要再登入一次。'), text, h('div.right', {}, go)
		]);
		return new Promise(() => {
			const look = () => {
				const left = Math.round((end - Date.now()) / 1000);
				if (left <= 0) { text.textContent = '沒有人在新地址登入，路由器已還原舊地址。'; go.href = window.location.href; go.textContent = '回到 ' + was; return; }
				text.textContent = '%d 秒內在新地址登入，否則路由器會還原舊地址。網頁打不開的話，把這部裝置的 Wi-Fi 或網線重新連接一次。'.format(left);
				const stop = new AbortController(), t = window.setTimeout(() => stop.abort(), 2500);
				fetch(to + '/luci-static/vhos/logo.svg?' + Date.now(), { mode: 'no-cors', signal: stop.signal }).then(() => { window.location = go.href; }, () => {})
					.then(() => { window.clearTimeout(t); window.setTimeout(look, 1500); });
			};
			look();
		});
	},

	/* Repeats fn while the page is on screen. */
	every(seconds, fn) {
		let busy = false;
		window.setInterval(() => {
			if (busy || document.hidden) return;
			busy = true;
			Promise.resolve().then(fn).catch(() => {}).then(() => { busy = false; });
		}, seconds * 1000);
	}
});
