'use strict';
'require view';
'require fs';
'require ui';
'require poll';

// LuCI-styled confirmation instead of window.confirm(). Resolves true for OK.
function ask(title, text, ok, danger) {
	return new Promise(function(resolve) {
		ui.showModal(title, [
			E('p', {}, text),
			E('div', { 'class': 'right' }, [
				E('button', { 'class': 'btn', 'click': function() { ui.hideModal(); resolve(false); } }, '取消'), ' ',
				E('button', { 'class': 'btn ' + (danger ? 'cbi-button-negative' : 'cbi-button-action'), 'click': function() { ui.hideModal(); resolve(true); } }, ok)
			])
		]);
	});
}

// VPN-HUB router client: connection, node health and recent events.

var BIN = '/usr/bin/vpnhub-client';
var PROTO = {
	'vless-reality': 'VLESS-Reality', 'hysteria2': 'Hysteria2', 'shadowsocks': 'Shadowsocks',
	'vmess-ws': 'VMess-WS', 'wireguard': 'WireGuard', 'openvpn': 'OpenVPN'
};
var COND = {
	normal: [ 'vh-ok', '正常', '' ],
	udpRestricted: [ 'vh-warn', 'UDP 受限', '上游網絡限制 UDP，已改用 TCP 協議（VLESS、Shadowsocks、VMess）。' ],
	serverUnreachable: [ 'vh-bad', '伺服器無法連接', '路由器可以上網，但所有節點都失敗：伺服器 IP 可能被封鎖。恢復連接後會自動通知管理員。' ],
	offline: [ 'vh-bad', '路由器沒有網絡', '請檢查 WAN 連接。偵測暫停，不會誤報。' ],
	trying: [ 'vh-warn', '測試中', '路由器正在連接並測試，最多約一分鐘。用不到就會還原。' ],
	unknown: [ 'vh-off', '未偵測', '' ]
};
var MODE = { smart: '智能選擇', auto: '最低延遲', manual: '手動' };

var CSS = '' +
	'.vh-badge{display:inline-block;padding:1px 8px;border-radius:999px;font-size:12px;line-height:1.6;margin-right:4px;white-space:nowrap}' +
	'.vh-ok{background:rgba(95,208,176,.2);color:#1e7c63}.vh-warn{background:rgba(242,181,68,.2);color:#8a5d00}' +
	'.vh-bad{background:rgba(255,107,94,.15);color:#c0392b}.vh-off{background:rgba(140,156,181,.2);color:#55657d}' +
	'.vh-best{background:#f2b544;color:#2a1d00}.vh-muted{opacity:.7;font-size:90%}' +
	'.vh-cur td{font-weight:bold}.vh-ev{list-style:none;margin:0;padding:0}.vh-ev li{padding:4px 0;border-bottom:1px solid rgba(140,156,181,.2)}' +
	'.vh-ev time{display:inline-block;width:110px;opacity:.7}.vh-ev .warn{color:#b9770e}';

function run(args) {
	return fs.exec(BIN, args).then(function(r) {
		if (r.code !== 0) throw new Error((r.stdout || r.stderr || '').trim() || ('exit ' + r.code));
		return r.stdout;
	});
}
// qrcode-generator (MIT, Kazuhiko Arase), vendored next to this view.
function loadQR() {
	if (window.qrcode) return Promise.resolve(window.qrcode);
	return new Promise(function(resolve, reject) {
		var el = document.createElement('script');
		el.src = L.resource('vpnhub-client/qrcode.js');
		el.onload = function() { resolve(window.qrcode); };
		el.onerror = function() { reject(new Error('無法載入二維碼元件')); };
		document.head.appendChild(el);
	});
}
function fail(e) { ui.addNotification(null, E('p', e.message), 'danger'); }
function ago(ts) {
	if (!ts) return '尚未偵測';
	var m = Math.round(Date.now() / 60000 - ts / 60);
	return m < 1 ? '剛剛' : m + ' 分鐘前';
}

// The router's own API (the one the app uses): "<status>\n<json>".
function api(op, body) {
	return fs.exec(BIN, [ 'api', op ].concat(body ? [ JSON.stringify(body) ] : [])).then(function(r) {
		var out = r.stdout || '', j = null;
		try { j = JSON.parse(out.substring(out.indexOf('\n') + 1)); } catch (e) { /* below */ }
		if (!j) throw new Error((r.stderr || out || '路由器沒有回應').trim().substring(0, 200));
		if (parseInt(out) >= 300) throw new Error(j.error || out);
		return j;
	});
}
// Kinds of VPN, what to paste for each, and how to get it.
var OWN = {
	surfshark: [ 'Surfshark', '私鑰（Private key）', '在 my.surfshark.com 的「手動設定」選 WireGuard，產生一組金鑰，把私鑰貼到這裡。' ],
	nordvpn: [ 'NordVPN', 'Access token', '在 my.nordaccount.com 的 NordVPN 選「手動設定」，產生一個 access token，貼到這裡。' ],
	file: [ 'WireGuard 或 OpenVPN 檔案', '檔案內容', '貼上任何服務商的 .conf 或 .ovpn 檔案的全部內容。' ],
	links: [ '分享連結或訂閱網址', '連結', '每行一條，或者一個訂閱網址。支援 Shadowsocks、VLESS、VMess、Trojan、Hysteria2、TUIC、AnyTLS。' ]
};

// The name of a place in Chinese: "日本 Tokyo".
var regions = window.Intl && Intl.DisplayNames ? new Intl.DisplayNames([ 'zh-Hant' ], { type: 'region' }) : null;
function placeName(p) {
	var c = p.country_name;
	try { c = regions.of(p.country); } catch (e) { /* the name in the list */ }
	return c == p.city ? c : c + ' ' + p.city;
}
// The places of Surfshark and NordVPN, asked for once.
// What was picked, for when the page is drawn again.
var places = {}, picked = {};
function placesOf(kind) {
	return places[kind] = places[kind] || api('vpn', { places: kind }).then(function(j) {
		return j.places.map(function(p) { return [ p.id, placeName(p) ]; }).sort(function(a, b) { return a[1].localeCompare(b[1], 'zh-Hant'); });
	}).catch(function() { places[kind] = null; return []; });
}

// The boxes to type in; clear() empties them.
var FIELDS = [ 'vh-link', 'vh-kind', 'vh-text', 'vh-user', 'vh-pass' ];
function clear() { FIELDS.forEach(function(id) { var e = document.getElementById(id); if (e && id != 'vh-kind') e.value = ''; }); }

return view.extend({
	load: function() {
		return Promise.all([ fs.exec_direct(BIN, [ 'status', '--json' ], 'json'), api('vpn').catch(function() { return null; }) ]).then(function(r) {
			r[0].own = r[1];
			return r[0];
		});
	},

	// Sends a change of the VPN and follows it: the router keeps the old
	// one when the new one does not work.
	changeVpn: function(body) {
		var self = this;
		var follow = function() {
			return new Promise(function(r) { window.setTimeout(r, 2000); }).then(function() { return api('import'); }).then(function(j) {
				if (j.state == 'running') return follow();
				if (j.error) throw new Error(j.error);
			});
		};
		return api('vpn', body).then(function() {
			ui.addTimeLimitedNotification(null, E('p', '正在連接並測試，最多約一分鐘'), 6000, 'info');
			return follow();
		}).then(function() {
			ui.addTimeLimitedNotification(null, E('p', '已連接'), 4000, 'info');
			clear();
			return self.refresh();
		}).catch(function(e) { fail(e); return self.refresh(); });
	},

	addVpn: function() {
		var v = function(id) { return document.getElementById(id).value; };
		var kind = v('vh-kind'), text = v('vh-text').trim();
		if (!text) return fail(new Error('請貼上' + OWN[kind][1]));
		return this.changeVpn({ add: { kind: kind, text: text, place: v('vh-place'), username: v('vh-user'), password: v('vh-pass') } });
	},

	removeVpn: function(v) {
		return ask('移除「' + v.name + '」？', v.active ? '它正在使用。移除之後，全屋裝置會直接上網。' : '之後要用就要重新加入。', '移除', true).then(function(yes) {
			if (!yes) return;
			return api('vpn', { remove: v.id }).then(function() { return new Promise(function(r) { window.setTimeout(r, v.active ? 2500 : 0); }); })
				.then(this.refresh.bind(this)).catch(fail);
		}.bind(this));
	},

	// A VPN of the person's own on this router: the list, and adding one.
	ownBox: function(s) {
		var o = s.own;
		if (!o) return '';
		var kind = E('select', { 'id': 'vh-kind', 'class': 'cbi-input-select' }, Object.keys(OWN).map(function(k) { return E('option', { 'value': k }, OWN[k][0]); }));
		var help = E('p', { 'class': 'cbi-section-descr' }), label = E('label', { 'class': 'cbi-value-title', 'for': 'vh-text' });
		var text = E('textarea', { 'id': 'vh-text', 'class': 'cbi-input-textarea', 'rows': 4, 'spellcheck': 'false', 'autocapitalize': 'off', 'style': 'width:100%' });
		var login = E('div', { 'style': 'display:none' }, [
			E('input', { 'id': 'vh-user', 'class': 'cbi-input-text', 'placeholder': '用戶名', 'autocomplete': 'off' }), ' ',
			E('input', { 'id': 'vh-pass', 'class': 'cbi-input-text', 'type': 'password', 'placeholder': '密碼', 'autocomplete': 'new-password' })
		]);
		var place = E('select', { 'id': 'vh-place', 'class': 'cbi-input-select', 'aria-label': '地點', 'data-kind': '' });
		var where = E('div', { 'style': 'margin-top:12px' }, [ E('label', { 'for': 'vh-place', 'style': 'display:block; margin-bottom:4px' }, '地點'), place ]);
		var show = function() {
			var k = kind.value, has = k == 'surfshark' || k == 'nordvpn';
			where.style.display = has ? '' : 'none';
			if (place.dataset.kind != k) {
				place.dataset.kind = k;
				place.replaceChildren(E('option', { 'value': '' }, '自動選擇（最近的）'));
				if (has) placesOf(k).then(function(l) {
					if (place.dataset.kind != k) return;
					l.forEach(function(p) { place.appendChild(E('option', { 'value': p[0] }, p[1])); });
					place.value = picked[k] || '';
				});
			}
			help.textContent = OWN[kind.value][2];
			label.textContent = OWN[kind.value][1];
			login.style.display = /^\s*auth-user-pass/m.test(text.value) ? '' : 'none';
		};
		place.addEventListener('change', function() { picked[kind.value] = place.value; });
		kind.addEventListener('change', show);
		text.addEventListener('input', show);
		text.addEventListener('change', show);
		show();
		return E('div', { 'class': 'cbi-section', 'style': 'margin-top:2em' }, [
			E('h3', {}, '加入 Surfshark、WireGuard 或其他 VPN'),
			o.list.length ? E('table', { 'class': 'table' }, o.list.map(function(v) {
				var p = v.place;
				return E('tr', { 'class': 'tr' + (v.active ? ' vh-cur' : '') }, [
					E('td', { 'class': 'td left' }, [ v.name, p ? '（' + (p.city || p.country_name || p.country) + '）' : '', ' ', v.active ? E('span', { 'class': 'vh-badge vh-ok' }, s.trying ? '測試中' : '使用中') : '',
						v.failed ? E('div', { 'class': 'cbi-value-description' }, '上次連不到。' + v.failed) : '' ]),
					E('td', { 'class': 'td cbi-section-actions' }, [
						v.active ? '' : E('button', { 'class': 'btn cbi-button', 'click': ui.createHandlerFn(this, 'changeVpn', { use: v.id }) }, '使用'), ' ',
						E('button', { 'class': 'btn cbi-button cbi-button-negative', 'click': ui.createHandlerFn(this, 'removeVpn', v) }, '移除')
					])
				]);
			}, this)) : '',
			E('div', { 'style': 'margin:8px 0' }, kind), help, label, text, login, where,
			E('div', { 'class': 'right', 'style': 'margin-top:8px' }, E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': ui.createHandlerFn(this, 'addVpn') }, '加入並測試'))
		]);
	},

	refresh: function() {
		return this.load().then(function(s) {
			var n = document.getElementById('vh-root');
			if (!n) return;
			// What is being typed stays.
			var was = FIELDS.map(function(id) { var e = document.getElementById(id); return e && [ id, e.value, e == document.activeElement ? e.selectionStart || 0 : -1 ]; });
			n.replaceWith(this.body(s));
			was.forEach(function(w) {
				var e = w && document.getElementById(w[0]);
				if (!e) return;
				e.value = w[1];
				if (w[0] == 'vh-kind' || w[0] == 'vh-text') e.dispatchEvent(new Event('change'));
				if (w[2] >= 0) { e.focus(); if (e.setSelectionRange) e.setSelectionRange(w[2], w[2]); }
			});
		}.bind(this));
	},

	action: function(args, msg) {
		return run(args).then(function() {
			if (args[0] == 'import') clear();
			if (msg) ui.addTimeLimitedNotification(null, E('p', msg), 3000, 'info');
			return this.refresh();
		}.bind(this)).catch(fail);
	},

	importLink: function() {
		var link = document.getElementById('vh-link').value.trim();
		if (!link) return fail(new Error('請貼上 vpnhub:// 鏈接或訂閱網址'));
		return this.action([ 'import', link ], '已匯入，正在連接').then(function() {
			return this.action([ 'check' ]);
		}.bind(this));
	},

	showPairing: function() {
		return Promise.all([ fs.exec_direct(BIN, [ 'pair-code' ], 'json'), loadQR() ]).then(function(r) {
			var p = r[0], qr = r[1](0, 'M');
			qr.addData(p.url);
			qr.make();
			var box = E('div', { 'style': 'text-align:center' });
			box.innerHTML = qr.createSvgTag({ cellSize: 6, margin: 4, scalable: true });
			var svg = box.firstChild;
			svg.setAttribute('style', 'width:260px;height:260px;background:#fff;border-radius:8px');
			ui.showModal('配對 VPN-HUB App', [
				box,
				E('p', {}, '在手機或電腦的 VPN-HUB App 打開「路由器」，按「掃描二維碼」。也可以用手機相機掃描。'),
				E('p', { 'class': 'vh-muted' }, '二維碼 10 分鐘內有效，只能使用一次。沒有相機的電腦可輸入路由器的管理密碼配對。'),
				E('div', { 'class': 'right' }, E('button', { 'class': 'btn', 'click': ui.hideModal }, '完成'))
			]);
		}).catch(fail);
	},

	unpairAll: function() {
		return ask('取消所有配對？', '已配對的 App 需要重新配對才能控制這部路由器。', '取消所有配對', true).then(function(ok) {
			if (ok) return this.action([ 'unpair', 'all' ], '已取消所有配對');
		}.bind(this));
	},

	appBox: function(s) {
		return E('div', { 'class': 'cbi-section', 'style': 'margin-top:2em' }, [
			E('h3', {}, '手機和電腦 App'),
			E('p', { 'class': 'cbi-section-descr' }, '配對一次後，App 可以查看線路、切換節點和修改設定。連上這部路由器（包括其下的子路由或旁路由）的 Wi-Fi 時，App 會自動暫停本機 VPN，避免重複翻牆。'),
			E('div', {}, [
				E('span', { 'style': 'margin-right:12px' }, s.paired_devices ? '已配對 ' + s.paired_devices + ' 部裝置' : '尚未配對任何裝置'),
				E('button', { 'class': 'btn cbi-button cbi-button-action', 'click': ui.createHandlerFn(this, 'showPairing') }, '顯示配對二維碼'), ' ',
				s.paired_devices ? E('button', { 'class': 'btn cbi-button cbi-button-negative', 'click': ui.createHandlerFn(this, 'unpairAll') }, '取消所有配對') : ''
			])
		]);
	},

	// One-tap update of this router's VPN-HUB files (vpnhub-client upgrade).
	checkUpgrade: function(quiet) {
		return fs.exec_direct(BIN, [ 'upgrade', quiet === 'state' ? 'state' : '--json' ], 'json').then(function(u) {
			if (quiet === 'state' && this.up) {
				u.latest = this.up.latest;
				u.available = !!this.up.latest && u.current != this.up.latest;
			}
			this.up = u;
			if (quiet !== true && quiet !== 'state' && !u.latest) fail(new Error('連不上主機和 GitHub，稍後再試'));
			return this.refresh();
		}.bind(this)).catch(function(e) { if (quiet !== true) fail(e); });
	},

	upgrade: function() {
		var u = this.up || {};
		return ask('更新到 ' + u.latest + '？', '會下載新版本並重新安裝這部路由器的 VPN-HUB 檔案，設定和配對都會保留。期間網絡會中斷約一分鐘。', '更新').then(function(ok) {
			if (!ok) return;
			return fs.exec_direct(BIN, [ 'upgrade', 'now' ], 'json').then(function(st) {
				this.up = Object.assign({}, u, st);
				ui.addTimeLimitedNotification(null, E('p', '正在更新，完成後請重新整理這一頁'), 8000, 'info');
				return this.refresh();
			}.bind(this)).catch(fail);
		}.bind(this));
	},

	upgradeBox: function() {
		var u = this.up;
		var text, btn = '';
		if (!u) text = '正在檢查更新…';
		else if (u.state == 'installing') text = '正在更新' + (u.latest ? '到 ' + u.latest : '') + '，完成後請重新整理這一頁…';
		else {
			text = '目前版本：' + (u.current || '未知（舊版安裝）');
			if (u.error) text += '。上次更新失敗：' + u.error;
			if (u.available) {
				text += '。有新版本 ' + u.latest;
				btn = E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': ui.createHandlerFn(this, 'upgrade') }, '更新到 ' + u.latest);
			} else if (u.latest) text += '（已是最新）';
		}
		return E('div', { 'class': 'cbi-section', 'style': 'margin-top:2em' }, [
			E('h3', {}, '更新'),
			E('p', { 'class': 'cbi-section-descr' }, '經你的主機下載最新的 VPN-HUB 路由器版本；主機連不上時改用 GitHub（sing-box、客戶端和這些頁面），設定和配對都會保留。'),
			E('div', { 'class': 'vh-row', 'style': 'display:flex;gap:8px;align-items:center;flex-wrap:wrap' }, [
				E('span', { 'style': 'flex:1' }, text),
				btn,
				u && u.state != 'installing' ? E('button', { 'class': 'btn cbi-button', 'click': ui.createHandlerFn(this, 'checkUpgrade', false) }, '檢查更新') : ''
			])
		]);
	},

	importBox: function(first) {
		return E('div', { 'class': 'cbi-section', 'style': 'margin-top:2em' }, [
			E('h3', {}, first ? '匯入訂閱' : '更換訂閱'),
			E('p', { 'class': 'cbi-section-descr' }, '貼上管理員給你的 vpnhub:// 鏈接（在管理面板「用戶 → 鏈接與二維碼」），或 https://…/s/… 訂閱網址。'),
			E('div', { 'class': 'vh-link', 'style': 'display:flex;gap:6px' }, [
				E('input', { 'id': 'vh-link', 'class': 'cbi-input-text', 'style': 'flex:1', 'placeholder': 'vpnhub://import?…' }),
				E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': ui.createHandlerFn(this, 'importLink') }, '匯入')
			])
		]);
	},

	body: function(s) {
		if (!s.configured) return E('div', { 'id': 'vh-root' }, [ this.importBox(true), this.ownBox(s), this.appBox(s), this.upgradeBox() ]);
		var st = s.state || {};
		var cond = COND[s.trying ? 'trying' : s.running ? st.condition || 'unknown' : 'unknown'] || COND.unknown;
		var nodes = st.nodes || [];
		var cur = s.current;

		var info = E('table', { 'class': 'table' }, [
			[ '狀態', E('span', { 'class': 'vh-badge ' + (s.trying ? 'vh-warn' : s.running ? 'vh-ok' : s.enabled ? 'vh-bad' : 'vh-off') }, s.trying ? '測試中' : s.running ? '已連接' : s.enabled ? '未運行' : '已停用') ],
			[ s.source == 'own' ? 'VPN' : '伺服器', s.hub ],
			[ '網絡狀況', [ E('span', { 'class': 'vh-badge ' + cond[0] }, cond[1]), cond[2] ? E('div', { 'class': 'vh-muted', 'style': 'margin-top:4px' }, cond[2]) : '' ] ],
			[ '目前線路', cur ? cur + ' · ' + (MODE[s.selection] || s.selection) : '—' ],
			[ '上次偵測', ago(st.checked) ]
		].map(function(r) {
			return E('tr', { 'class': 'tr' }, [ E('td', { 'class': 'td left', 'width': '33%' }, r[0]), E('td', { 'class': 'td left' }, r[1]) ]);
		}));

		var rows = [ E('tr', { 'class': 'tr table-titles' }, [
			E('th', { 'class': 'th' }, '協議'), E('th', { 'class': 'th' }, '端口'), E('th', { 'class': 'th' }, '延遲'),
			E('th', { 'class': 'th' }, '成功率'), E('th', { 'class': 'th' }, ''), E('th', { 'class': 'th cbi-section-actions' }, '')
		]) ];
		nodes.forEach(function(n) {
			var inUse = n.tag == cur;
			var tags = [];
			if (inUse) tags.push(E('span', { 'class': 'vh-badge vh-ok' }, '使用中'));
			if (s.selection == 'smart' && n.tag == st.best) tags.push(E('span', { 'class': 'vh-badge vh-best' }, '最佳'));
			if (n.suspect) tags.push(E('span', { 'class': 'vh-badge vh-bad' }, '疑似被封'));
			if (st.condition == 'udpRestricted' && n.network == 'udp') tags.push(E('span', { 'class': 'vh-badge vh-warn' }, 'UDP 受限'));
			rows.push(E('tr', { 'class': 'tr' + (inUse ? ' vh-cur' : '') }, [
				E('td', { 'class': 'td' }, PROTO[n.proto] || n.proto),
				E('td', { 'class': 'td' }, n.network.toUpperCase() + ' ' + n.port),
				E('td', { 'class': 'td' }, n.tested === false ? '未測試' : n.delay < 0 ? E('span', { 'style': 'color:#c0392b' }, '逾時') : n.delay + ' ms'),
				E('td', { 'class': 'td' }, n.tested === false ? '—' : Math.round(n.rate * 100) + '%'),
				E('td', { 'class': 'td' }, tags),
				E('td', { 'class': 'td cbi-section-actions' }, inUse || !s.running ? '' :
					E('button', { 'class': 'btn cbi-button', 'click': ui.createHandlerFn(this, 'action', [ 'select', n.tag ], '已切換到 ' + n.tag + '（手動模式）') }, '使用'))
			]));
		}, this);
		if (!nodes.length) rows.push(E('tr', { 'class': 'tr placeholder' }, E('td', { 'class': 'td', 'colspan': 6 }, E('em', {}, '尚未偵測，按「立即偵測」。'))));

		var events = (s.events || []).slice(0, 12).map(function(e) {
			var d = new Date(e.time * 1000);
			return E('li', { 'class': e.level == 'warn' ? 'warn' : '' }, [ E('time', {}, d.toLocaleString([], { month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit' })), e.text ]);
		});

		return E('div', { 'id': 'vh-root' }, [
			E('div', { 'class': 'cbi-section' }, [ info,
				E('div', { 'class': 'right', 'style': 'margin-top:8px' }, [
					s.selection != 'smart' ? E('button', { 'class': 'btn cbi-button', 'click': ui.createHandlerFn(this, 'action', [ 'select', 'smart' ], '已改為智能選擇') }, '改回智能選擇') : '', ' ',
					E('button', { 'class': 'btn cbi-button', 'click': ui.createHandlerFn(this, 'action', [ 'update', 'force' ], '已更新訂閱') }, '更新訂閱'), ' ',
					E('button', { 'class': 'btn cbi-button cbi-button-action', 'click': ui.createHandlerFn(this, 'action', [ 'check' ], '偵測完成') }, '立即偵測')
				])
			]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, '線路'),
				E('p', { 'class': 'cbi-section-descr' }, '平時只看使用中的線路有沒有回應，連不上才逐條試其他線路；按「立即偵測」會測試全部。WireGuard 和 OpenVPN 只在選用時啟動。端口或協議連續兩次失敗時會通知伺服器更換端口。'),
				E('table', { 'class': 'table' }, rows)
			]),
			events.length ? E('div', { 'class': 'cbi-section' }, [ E('h3', {}, '最近動態'), E('ul', { 'class': 'vh-ev' }, events) ]) : '',
			this.appBox(s),
			this.upgradeBox(),
			this.importBox(false),
			this.ownBox(s)
		]);
	},

	render: function(s) {
		poll.add(function() {
			// While an update runs, follow it (no GitHub lookups).
			if (this.up && this.up.state == 'installing') return this.checkUpgrade('state');
			// Not while something is being typed or tried.
			var typed = [ 'vh-link', 'vh-text' ].some(function(id) { var n = document.getElementById(id); return n && (n.value || n == document.activeElement); });
			if (typed || document.activeElement && document.activeElement.id == 'vh-kind') return;
			return this.refresh();
		}.bind(this), 10);
		this.checkUpgrade(true);
		return E([], [
			E('style', {}, CSS),
			E('h2', {}, 'VPN-HUB 客戶端'),
			E('div', { 'class': 'cbi-map-descr' }, '整個區域網絡經 VPN-HUB 伺服器上網，自動避開被封的端口和協議。'),
			this.body(s)
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
