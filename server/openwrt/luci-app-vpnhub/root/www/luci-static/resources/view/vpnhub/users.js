'use strict';
'require view';
'require fs';
'require ui';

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

// VPN-HUB server: users, their subscription links and QR codes.

function api(method, path, body) {
	var args = [ 'api', method, path ];
	if (body !== undefined) args.push(JSON.stringify(body));
	// JSON, or a data: URL for images (QR codes).
	return fs.exec_direct('/usr/bin/vpnhub', args, 'text').then(function(t) {
		t = String(t || '').trim();
		if (t.indexOf('data:') == 0) return t;
		var r = JSON.parse(t || 'null');
		if (r && r.error) throw new Error(r.error);
		return r;
	});
}

function zero(t) { return !t || String(t).indexOf('0001') == 0; }
function fmtDate(t) { return zero(t) ? '永久' : new Date(t).toLocaleDateString(); }
function ago(t) {
	if (zero(t)) return '從未';
	var m = Math.round((Date.now() - new Date(t)) / 60000);
	if (m < 1) return '剛剛';
	if (m < 60) return m + ' 分鐘前';
	if (m < 2880) return Math.floor(m / 60) + ' 小時前';
	return Math.floor(m / 1440) + ' 天前';
}
function fail(e) { ui.addNotification(null, E('p', e.message), 'danger'); }

var CSS = '' +
	'.vh-badge{display:inline-block;padding:1px 8px;border-radius:999px;font-size:12px;line-height:1.6}' +
	'.vh-ok{background:rgba(95,208,176,.2);color:#1e7c63}.vh-bad{background:rgba(255,107,94,.15);color:#c0392b}.vh-off{background:rgba(140,156,181,.2);color:#55657d}' +
	'.vh-qr{display:flex;gap:18px;align-items:center;flex-wrap:wrap}.vh-qr img{width:220px;height:220px;background:#fff;padding:8px;border-radius:8px}' +
	'.vh-link{display:flex;gap:6px;margin:6px 0}.vh-link input{flex:1;min-width:0}.vh-muted{opacity:.7;font-size:90%}';

var KINDS = [
	[ 'app', 'VPN-HUB App', '用 VPN-HUB App 或 VPN-HUB 路由器客戶端掃描/貼上即可匯入。' ],
	[ 'sub', '通用訂閱', '適用 Clash、sing-box、v2rayN、Shadowrocket，端口輪換後自動更新。' ],
	[ 'wireguard', 'WireGuard', '用 WireGuard 官方 App 掃描。容易被識別，只作備用。' ]
];

return view.extend({
	load: function() { return api('GET', '/api/users'); },

	reload: function() {
		return this.load().then(function(users) {
			document.getElementById('vh-users').replaceWith(this.table(users));
		}.bind(this)).catch(fail);
	},

	add: function() {
		var name = document.getElementById('vh-name').value.trim();
		var days = parseInt(document.getElementById('vh-days').value, 10);
		var note = document.getElementById('vh-note').value.trim();
		if (!name) return fail(new Error('請輸入用戶名稱'));
		var body = { name: name, note: note };
		if (days > 0) body.days = days;
		return api('POST', '/api/users', body).then(function(u) {
			document.getElementById('vh-name').value = '';
			document.getElementById('vh-note').value = '';
			return this.reload().then(function() { return this.show(u); }.bind(this));
		}.bind(this)).catch(fail);
	},

	toggle: function(u) {
		return api('PATCH', '/api/users/' + u.id, { enabled: !u.enabled }).then(this.reload.bind(this)).catch(fail);
	},

	remove: function(u) {
		return ask('刪除 ' + u.name + '？', '這位用戶的鏈接會立即失效，此操作無法復原。', '刪除用戶', true).then(function(ok) {
			if (ok) return api('DELETE', '/api/users/' + u.id).then(this.reload.bind(this)).catch(fail);
		}.bind(this));
	},

	reset: function(u) {
		return ask('重置 ' + u.name + '？', '舊的訂閱鏈接和所有密鑰會立即失效，用戶需要重新匯入新鏈接。', '重置', true).then(function(ok) {
			if (!ok) return;
			return api('POST', '/api/users/' + u.id + '/reset', {}).then(function() {
				ui.hideModal();
				return this.reload();
			}.bind(this)).catch(fail);
		}.bind(this));
	},

	show: function(u) {
		var img = E('img', { 'alt': '二維碼' });
		var text = E('div', {});
		var pick = E('div', { 'class': 'cbi-section-actions' });
		var setKind = function(k) {
			var d = KINDS.filter(function(x) { return x[0] == k; })[0];
			pick.querySelectorAll('button').forEach(function(b) {
				b.className = 'btn cbi-button' + (b.dataset.kind == k ? ' cbi-button-positive' : '');
			});
			text.replaceChildren(E('strong', {}, d[1]), E('p', { 'class': 'vh-muted' }, d[2]));
			api('GET', '/api/users/' + u.id + '/qr?kind=' + k).then(function(url) { img.src = url; }).catch(fail);
		};
		KINDS.forEach(function(k) {
			pick.appendChild(E('button', { 'class': 'btn cbi-button', 'data-kind': k[0], 'click': function() { setKind(k[0]); } }, k[1]));
			pick.appendChild(document.createTextNode(' '));
		});
		var line = function(label, value) {
			var input = E('input', { 'class': 'cbi-input-text', 'readonly': true, 'value': value });
			return E('div', {}, [
				E('label', { 'class': 'vh-muted' }, label),
				E('div', { 'class': 'vh-link' }, [ input, E('button', { 'class': 'btn cbi-button', 'click': function() {
					input.select();
					(navigator.clipboard ? navigator.clipboard.writeText(value) : Promise.reject()).catch(function() { document.execCommand('copy'); });
					ui.addTimeLimitedNotification(null, E('p', '已複製'), 2000, 'info');
				} }, '複製') ])
			]);
		};
		var body = E('div', {}, [ E('p', {}, '載入中…') ]);
		ui.showModal(u.name, [
			body,
			E('div', { 'class': 'right' }, [
				E('button', { 'class': 'btn cbi-button cbi-button-negative', 'click': ui.createHandlerFn(this, 'reset', u) }, '重置密鑰'), ' ',
				E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, '關閉')
			])
		]);
		api('GET', '/api/users/' + u.id + '/links').then(function(l) {
			body.replaceChildren(
				pick,
				E('div', { 'class': 'vh-qr', 'style': 'margin:12px 0' }, [ img, text ]),
				line('VPN-HUB 匯入鏈接（App / 路由器客戶端）', l.app_link),
				line('通用訂閱鏈接', l.sub_url)
			);
			setKind('app');
		}).catch(fail);
	},

	table: function(users) {
		var rows = [ E('tr', { 'class': 'tr table-titles' }, [
			E('th', { 'class': 'th' }, '名稱'), E('th', { 'class': 'th' }, '狀態'), E('th', { 'class': 'th' }, '到期'),
			E('th', { 'class': 'th' }, '最後更新訂閱'), E('th', { 'class': 'th cbi-section-actions' }, '')
		]) ];
		users.forEach(function(u) {
			var st = u.active ? [ 'vh-ok', '有效' ] : u.enabled ? [ 'vh-bad', '已過期' ] : [ 'vh-off', '已停用' ];
			rows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, [ E('strong', {}, u.name), u.note ? E('div', { 'class': 'vh-muted' }, u.note) : '' ]),
				E('td', { 'class': 'td' }, E('span', { 'class': 'vh-badge ' + st[0] }, st[1])),
				E('td', { 'class': 'td' }, fmtDate(u.expires_at)),
				E('td', { 'class': 'td' }, ago(u.last_seen)),
				E('td', { 'class': 'td cbi-section-actions' }, [
					E('button', { 'class': 'btn cbi-button cbi-button-action', 'click': ui.createHandlerFn(this, 'show', u) }, '鏈接與二維碼'), ' ',
					E('button', { 'class': 'btn cbi-button', 'click': ui.createHandlerFn(this, 'toggle', u) }, u.enabled ? '停用' : '啟用'), ' ',
					E('button', { 'class': 'btn cbi-button cbi-button-remove', 'click': ui.createHandlerFn(this, 'remove', u) }, '刪除')
				])
			]));
		}, this);
		if (!users.length) rows.push(E('tr', { 'class': 'tr placeholder' }, E('td', { 'class': 'td', 'colspan': 5 }, E('em', {}, '還沒有用戶，在下方新增。'))));
		return E('table', { 'class': 'table', 'id': 'vh-users' }, rows);
	},

	render: function(users) {
		return E([], [
			E('style', {}, CSS),
			E('h2', {}, 'VPN-HUB 用戶'),
			E('div', { 'class': 'cbi-map-descr' }, '每位用戶有獨立的訂閱鏈接和密鑰，可隨時停用或重置。'),
			E('div', { 'class': 'cbi-section' }, [ this.table(users) ]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, '新增用戶'),
				E('div', { 'class': 'cbi-value' }, [ E('label', { 'class': 'cbi-value-title' }, '名稱'),
					E('div', { 'class': 'cbi-value-field' }, E('input', { 'id': 'vh-name', 'class': 'cbi-input-text', 'placeholder': '例如 alice', 'maxlength': 32 })) ]),
				E('div', { 'class': 'cbi-value' }, [ E('label', { 'class': 'cbi-value-title' }, '有效天數'),
					E('div', { 'class': 'cbi-value-field' }, [ E('input', { 'id': 'vh-days', 'class': 'cbi-input-text', 'type': 'number', 'min': 0, 'placeholder': '留空 = 永久' }) ]) ]),
				E('div', { 'class': 'cbi-value' }, [ E('label', { 'class': 'cbi-value-title' }, '備註'),
					E('div', { 'class': 'cbi-value-field' }, E('input', { 'id': 'vh-note', 'class': 'cbi-input-text', 'placeholder': '例如：媽媽的手機' })) ]),
				E('div', { 'class': 'cbi-page-actions' }, E('button', { 'class': 'btn cbi-button cbi-button-add', 'click': ui.createHandlerFn(this, 'add') }, '建立用戶'))
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
