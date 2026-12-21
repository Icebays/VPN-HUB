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

// VPN-HUB server: status, ports and block reports, through the local
// control socket (`vpnhub api`), so nothing is exposed beyond LuCI.

var PROTO = {
	'vless-reality': 'VLESS-Reality', 'hysteria2': 'Hysteria2', 'shadowsocks': 'Shadowsocks',
	'vmess-ws': 'VMess-WS', 'wireguard': 'WireGuard', 'openvpn': 'OpenVPN'
};

function api(method, path, body) {
	var args = [ 'api', method, path ];
	if (body !== undefined) args.push(JSON.stringify(body));
	return fs.exec_direct('/usr/bin/vpnhub', args, 'json').then(function(r) {
		if (r && r.error) throw new Error(r.error);
		return r;
	});
}

function range(r) { return r.start == r.end ? String(r.start) : r.start + '–' + r.end; }
function zero(t) { return !t || String(t).indexOf('0001') == 0; }
function fmtTime(t) { return zero(t) ? '—' : new Date(t).toLocaleString(); }
function ago(t) {
	if (zero(t)) return '從未';
	var m = Math.round((Date.now() - new Date(t)) / 60000);
	if (m < 1) return '剛剛';
	if (m < 60) return m + ' 分鐘前';
	if (m < 2880) return Math.floor(m / 60) + ' 小時前';
	return Math.floor(m / 1440) + ' 天前';
}
function left(ms) {
	if (ms <= 0) return '即將';
	var m = Math.round(ms / 60000);
	return m < 60 ? m + ' 分鐘' : Math.floor(m / 60) + ' 小時 ' + (m % 60) + ' 分';
}

var CSS = '' +
	'.vh-badge{display:inline-block;padding:1px 8px;border-radius:999px;font-size:12px;line-height:1.6;margin:1px 4px 1px 0;white-space:nowrap}' +
	'.vh-cur{background:rgba(242,181,68,.18);color:#9a6a00}.vh-ret{background:rgba(140,156,181,.2);color:#55657d}' +
	'.vh-bad{background:rgba(255,107,94,.15);color:#c0392b}.vh-ok{background:rgba(95,208,176,.2);color:#1e7c63}' +
	'.vh-alert{padding:10px 14px;border-radius:6px;margin:0 0 8px;border-left:4px solid #8c9cb5;background:rgba(140,156,181,.1)}' +
	'.vh-alert.danger{border-color:#ff6b5e;background:rgba(255,107,94,.08)}.vh-alert.warn{border-color:#f2b544;background:rgba(242,181,68,.1)}' +
	'.vh-alert.ok{border-color:#5fd0b0;background:rgba(95,208,176,.1)}.vh-alert b{display:block}' +
	'.vh-muted{opacity:.7;font-size:90%}';

return view.extend({
	load: function() {
		return Promise.all([
			api('GET', '/api/status'), api('GET', '/api/reports').catch(function() { return []; }),
			api('GET', '/api/update').then(function(u) { this.up = u; }.bind(this)).catch(function() {})
		]);
	},

	rotate: function(proto) {
		var what = proto ? (PROTO[proto] || proto) : '全部協議';
		return ask(proto ? '輪換 ' + what + ' 的端口？' : '輪換全部端口？', '立即換上新端口。舊端口會保留寬限期，已連接的用戶不受影響。', '立即輪換').then(function(ok) {
			if (!ok) return;
			return api('POST', '/api/rotate', { proto: proto || '' }).then(function() {
				ui.addNotification(null, E('p', what + ' 已換上新端口'), 'info');
				return this.refresh();
			}.bind(this)).catch(function(e) { ui.addNotification(null, E('p', e.message), 'danger'); });
		}.bind(this));
	},

	// One-tap update of the vpnhub server (the same updater as the panel).
	updateCheck: function() {
		return api('POST', '/api/update/check', {}).then(function(u) {
			this.up = u;
			if (u.kind == 'none') ui.addTimeLimitedNotification(null, E('p', '已是最新版本 ' + u.current), 3000, 'info');
			return this.refresh();
		}.bind(this)).catch(function(e) { ui.addNotification(null, E('p', e.message), 'danger'); });
	},

	updateNow: function() {
		var u = this.up || {};
		return ask('更新到 ' + u.latest + '？', '伺服器會下載新版本並重新啟動，用戶會斷線幾秒後自動重連。', '立即更新').then(function(ok) {
			if (!ok) return;
			return api('POST', '/api/update/apply', { when: 'now' }).then(function(st) {
				this.up = st;
				ui.addTimeLimitedNotification(null, E('p', '正在更新，伺服器稍後重新啟動'), 6000, 'info');
				return this.refresh();
			}.bind(this)).catch(function(e) { ui.addNotification(null, E('p', e.message), 'danger'); });
		}.bind(this));
	},

	updateBox: function() {
		var u = this.up;
		if (!u) return '';
		var text = '目前版本：' + (u.current || '—'), btn = '';
		if (u.state == 'installing') text = '正在安裝 ' + (u.latest || '') + '…';
		else if (u.state == 'restarting') text = '已安裝 ' + (u.latest || '') + '，正在重新啟動…';
		else if (u.latest && u.kind != 'none') {
			text += '，有新版本 ' + u.latest + (u.kind == 'hotfix' ? '（修正）' : '');
			if (u.can_apply) btn = E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': ui.createHandlerFn(this, 'updateNow') }, '更新到 ' + u.latest);
		} else if (u.latest) text += '（已是最新）';
		if (u.error) text += '。上次更新失敗：' + u.error;
		if (!u.can_apply && u.reason) text += '。' + u.reason;
		return E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, '更新'),
			E('div', { 'style': 'display:flex;gap:8px;align-items:center;flex-wrap:wrap' }, [
				E('span', { 'style': 'flex:1' }, text), btn,
				u.state == 'idle' || !u.state ? E('button', { 'class': 'btn cbi-button', 'click': ui.createHandlerFn(this, 'updateCheck') }, '檢查更新') : ''
			])
		]);
	},

	refresh: function() {
		return this.load().then(function(data) {
			var node = document.getElementById('vh-root');
			if (node) node.replaceWith(this.renderBody(data[0], data[1]));
		}.bind(this));
	},

	alerts: function(s) {
		var out = [], sb = s.sing_box || {};
		if (!sb.running) out.push([ 'danger', 'sing-box 沒有運行', sb.last_error || '代理服務已停止。查看系統日誌：logread -e vpnhub' ]);
		if (s.firewall_error) out.push([ 'danger', '防火牆規則套用失敗', s.firewall_error ]);
		((s.health || {}).alerts || []).forEach(function(a) {
			var who = a.users + ' 位用戶';
			if (a.kind == 'server') out.push([ 'danger', '伺服器 IP 可能被封鎖', who + '回報完全無法連接（' + ago(a.last) + '）。如持續發生，請更換 IP。' ]);
			else if (a.kind == 'protocol') out.push([ 'warn', (PROTO[a.proto] || a.proto) + ' 可能被識別', who + '回報所有端口都無法連接（' + ago(a.last) + '），已自動輪換。' ]);
			else out.push([ 'info', (PROTO[a.proto] || a.proto) + ' 有端口被封', who + '回報（' + ago(a.last) + '），已換上新端口。' ]);
		});
		if (!out.length) out.push([ 'ok', '一切正常', '過去 24 小時沒有封鎖回報。' ]);
		return out;
	},

	renderBody: function(s, reports) {
		var sb = s.sing_box || {}, r = s.rotation || {};
		var health = (s.health || {}).protocols || {};
		var next = s.direct_mode || !r.enabled ? '不輪換' : left(new Date(s.next_rotation) - new Date(s.server_time));

		var info = E('table', { 'class': 'table' }, [
			[ '名稱', s.name ],
			[ '公開地址', s.public_host ],
			[ 'sing-box', E('span', { 'class': 'vh-badge ' + (sb.running ? 'vh-ok' : 'vh-bad') }, sb.running ? '運行中' : '已停止') ],
			[ '防火牆', s.firewall + (s.direct_mode ? '（直連模式，不輪換端口）' : '') ],
			[ '有效用戶', s.active_users + ' / ' + s.users ],
			[ '下次輪換', next ],
			[ '版本', s.version ]
		].map(function(row) {
			return E('tr', { 'class': 'tr' }, [ E('td', { 'class': 'td left', 'width': '33%' }, row[0]), E('td', { 'class': 'td left' }, row[1]) ]);
		}));

		var protoRows = [ E('tr', { 'class': 'tr table-titles' }, [
			E('th', { 'class': 'th' }, '協議'), E('th', { 'class': 'th' }, '目前端口'), E('th', { 'class': 'th' }, '狀態'),
			E('th', { 'class': 'th' }, '上次輪換'), E('th', { 'class': 'th cbi-section-actions' }, '')
		]) ];
		(s.protocols || []).forEach(function(p) {
			var cur = s.direct_mode ? [ { start: p.internal_port, end: p.internal_port } ] : (p.current || []);
			var ports = cur.map(function(x) { return E('span', { 'class': 'vh-badge vh-cur' }, range(x)); })
				.concat((s.direct_mode ? [] : p.retired || []).map(function(x) {
					return E('span', { 'class': 'vh-badge vh-ret', 'title': '寬限至 ' + fmtTime(x.expires_at) }, range(x));
				}));
			var h = health[p.proto];
			var state = !p.enabled ? E('span', { 'class': 'vh-badge vh-ret' }, '已停用')
				: h ? E('span', { 'class': 'vh-badge vh-bad' }, h.protocol_reports ? '協議疑被識別' : h.port_reports + ' 人回報被封')
				: E('span', { 'class': 'vh-badge vh-ok' }, '正常');
			protoRows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, [ E('strong', {}, p.name), E('div', { 'class': 'vh-muted' }, p.l4.join('+') + ' · 內部 ' + p.internal_port + (p.hop ? ' · 端口跳躍' : '')) ]),
				E('td', { 'class': 'td' }, p.enabled ? ports : '—'),
				E('td', { 'class': 'td' }, state),
				E('td', { 'class': 'td' }, p.enabled && !s.direct_mode ? ago(p.last_rotated) : '—'),
				E('td', { 'class': 'td cbi-section-actions' }, p.enabled && !s.direct_mode
					? E('button', { 'class': 'btn cbi-button cbi-button-action', 'click': ui.createHandlerFn(this, 'rotate', p.proto) }, '輪換') : '')
			]));
		}, this);

		var NET = { wifi: 'Wi-Fi', cellular: '流動數據', ethernet: '有線網絡', router: 'OpenWrt 路由器' };
		var repRows = [ E('tr', { 'class': 'tr table-titles' }, [
			E('th', { 'class': 'th' }, '時間'), E('th', { 'class': 'th' }, '事件'), E('th', { 'class': 'th' }, '用戶'), E('th', { 'class': 'th' }, '詳情')
		]) ];
		(reports || []).slice(0, 15).forEach(function(x) {
			var kind = x.kind || 'port';
			var title = kind == 'server' ? '完全無法連接伺服器'
				: kind == 'protocol' ? (PROTO[x.proto] || x.proto) + ' 所有端口無法連接'
				: (PROTO[x.proto] || x.proto) + ' 端口 ' + x.port + ' 被封';
			repRows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, fmtTime(x.time)),
				E('td', { 'class': 'td' }, E('span', { 'class': 'vh-badge ' + (kind == 'port' ? 'vh-ret' : 'vh-bad') }, title)),
				E('td', { 'class': 'td' }, x.user || '—'),
				E('td', { 'class': 'td vh-muted' }, [ NET[x.network] || x.network || '', x.detail ? ' ' + x.detail : '' ].join(''))
			]));
		});
		if (repRows.length == 1) repRows.push(E('tr', { 'class': 'tr placeholder' }, E('td', { 'class': 'td', 'colspan': 4 }, E('em', {}, '暫時沒有封鎖紀錄'))));

		return E('div', { 'id': 'vh-root' }, [
			E('div', { 'class': 'cbi-section' }, this.alerts(s).map(function(a) {
				return E('div', { 'class': 'vh-alert ' + a[0] }, [ E('b', {}, a[1]), E('span', {}, a[2]) ]);
			})),
			E('div', { 'class': 'cbi-section' }, [ E('h3', {}, '服務'), info ]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, '協議與端口'),
				E('p', { 'class': 'cbi-section-descr' }, '公開端口會定時更換；客戶端回報被封時會即時更換。灰色端口仍在寬限期內可用。'),
				E('table', { 'class': 'table' }, protoRows),
				s.direct_mode ? '' : E('div', { 'class': 'right', 'style': 'margin-top:8px' },
					E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': ui.createHandlerFn(this, 'rotate', '') }, '立即輪換全部端口'))
			]),
			E('div', { 'class': 'cbi-section' }, [ E('h3', {}, '封鎖紀錄'), E('table', { 'class': 'table' }, repRows) ]),
			this.updateBox()
		]);
	},

	render: function(data) {
		poll.add(this.refresh.bind(this), 15);
		var s = data[0];
		return E([], [
			E('style', {}, CSS),
			E('h2', {}, 'VPN-HUB 伺服器'),
			E('div', { 'class': 'cbi-map-descr' }, [
				'多協議代理伺服器，定時輪換端口防封。用戶、二維碼和封鎖紀錄也可以在',
				s.panel_url ? E('a', { 'href': s.panel_url, 'target': '_blank', 'rel': 'noopener' }, ' 完整管理面板 ') : ' 完整管理面板 ',
				'中管理。'
			]),
			this.renderBody(s, data[1])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
