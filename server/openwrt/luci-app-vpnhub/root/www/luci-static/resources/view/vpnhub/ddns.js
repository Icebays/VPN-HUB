'use strict';
'require view';
'require fs';
'require ui';

// VPN-HUB server DDNS: keeps a domain pointed at this router's public IP,
// through the local control socket (`vpnhub api`).

var PROVIDERS = [
	[ 'cloudflare', 'Cloudflare' ], [ 'duckdns', 'DuckDNS（免費）' ], [ 'dynv6', 'dynv6（免費）' ], [ 'noip', 'No-IP' ],
	[ 'dynu', 'Dynu（免費）' ], [ 'dnspod', 'DNSPod（騰訊雲）' ], [ 'aliyun', '阿里雲（AccessKey）' ], [ 'dyndns2', '其他 DynDNS2 服務' ], [ 'custom', '自訂網址' ]
];

// Which fields each provider needs.
var FIELDS = {
	zone: [ 'cloudflare', 'dnspod', 'aliyun' ],
	token: [ 'cloudflare', 'duckdns', 'dynv6', 'dnspod' ],
	server: [ 'dyndns2' ],
	username: [ 'noip', 'dynu', 'dyndns2', 'aliyun' ],
	password: [ 'noip', 'dynu', 'dyndns2', 'aliyun' ],
	url: [ 'custom' ]
};

// Cloudflare's page for a new token, the two permissions filled in.
var CF_TOKEN = 'https://dash.cloudflare.com/profile/api-tokens?permissionGroupKeys=%5B%7B%22key%22%3A%22dns%22%2C%22type%22%3A%22edit%22%7D%2C%7B%22key%22%3A%22zone%22%2C%22type%22%3A%22read%22%7D%5D&accountId=*&zoneId=all&name=VPN-HUB';

function api(method, path, body) {
	var args = [ 'api', method, path ];
	if (body !== undefined) args.push(JSON.stringify(body));
	return fs.exec_direct('/usr/bin/vpnhub', args, 'json').then(function(r) {
		if (r && r.error) throw new Error(r.error);
		return r;
	});
}

function zero(t) { return !t || String(t).indexOf('0001') == 0; }
function ago(t) {
	var m = Math.round((Date.now() - new Date(t)) / 60000);
	if (m < 1) return '剛剛';
	if (m < 60) return m + ' 分鐘前';
	if (m < 2880) return Math.floor(m / 60) + ' 小時前';
	return Math.floor(m / 1440) + ' 天前';
}
function dur(d) { return String(d || '').replace(/([hm])0s$/, '$1').replace(/h0m$/, 'h'); }

function row(label, widget, help) {
	return E('div', { 'class': 'cbi-value' }, [
		E('label', { 'class': 'cbi-value-title' }, label),
		E('div', { 'class': 'cbi-value-field' }, [ widget, help ? E('div', { 'class': 'cbi-value-description' }, help) : '' ])
	]);
}
function text(id, v, type, ph) {
	return E('input', { 'id': 'dd-' + id, 'class': 'cbi-input-text', 'type': type || 'text', 'value': v || '', 'placeholder': ph || '' });
}
function check(id, v) {
	return E('input', { 'id': 'dd-' + id, 'type': 'checkbox', 'checked': v ? '' : null });
}

return view.extend({
	load: function() {
		return Promise.all([ api('GET', '/api/settings'), api('GET', '/api/ddns').catch(function() { return null; }) ]);
	},

	statusBox: function(st) {
		var box = document.getElementById('dd-status') || E('div', { 'id': 'dd-status', 'class': 'cbi-section' });
		if (st && !st.enabled) st = { enabled: false };
		var head, lines = [];
		if (!st) head = '無法讀取 DDNS 狀態';
		else if (!st.enabled) head = 'DDNS 未啟用。填好下面的資料並儲存即可開始。';
		else if (st.error) head = st.domain + ' 更新失敗';
		else if (!zero(st.checked_at)) head = st.domain + ' → ' + ([ st.ipv4, st.ipv6 ].filter(Boolean).join('、') || '—');
		else head = st.domain + ' 等待第一次更新';
		if (st && !zero(st.checked_at)) lines.push('上次檢查：' + ago(st.checked_at));
		if (st && !zero(st.updated_at)) lines.push('上次更改記錄：' + ago(st.updated_at));
		if (st && st.message && !st.error) lines.push(st.message);
		var kids = [ E('strong', {}, head), E('div', { 'style': 'opacity:.75' }, lines.join('，')) ];
		if (st && st.error) kids.push(E('div', { 'style': 'color:#c0392b' }, st.error));
		if (st && st.enabled) kids.push(E('div', { 'style': 'margin-top:8px' }, E('button', {
			'class': 'btn cbi-button cbi-button-action',
			'click': ui.createHandlerFn(this, function() {
				return api('POST', '/api/ddns/update').then(function(s) {
					this.statusBox(s);
					ui.addNotification(null, E('p', 'DDNS 已更新'), 'info');
				}.bind(this)).catch(function(e) {
					ui.addNotification(null, E('p', e.message), 'danger');
					return api('GET', '/api/ddns').then(this.statusBox.bind(this));
				}.bind(this));
			})
		}, '立即更新')));
		box.replaceChildren(E('div', { 'class': 'cbi-section-node', 'style': 'padding:12px 16px' }, kids));
		return box;
	},

	render: function(data) {
		this.settings = data[0];
		var d = this.settings.ddns || {};
		var prov = E('select', { 'id': 'dd-provider', 'class': 'cbi-input-select' }, PROVIDERS.map(function(p) {
			return E('option', { 'value': p[0], 'selected': p[0] == (d.provider || 'cloudflare') ? '' : null }, p[1]);
		}));
		var rows = {
			zone: row('主域名', text('zone', d.zone, 'text', 'example.com'), '可留空，會自動判斷'),
			token: row('API Token', text('token', d.token, 'password'), 'Cloudflare：有 DNS 編輯權限的 API Token；DNSPod：ID,Token'),
			server: row('更新伺服器', text('server', d.server, 'text', 'members.dyndns.org')),
			username: row('用戶名', text('username', d.username)),
			password: row('密碼', text('password', d.password, 'password')),
			url: row('更新網址', text('url', d.url, 'text', 'https://example.com/update?ip={ip}'), '{ip}、{type}、{domain} 會被替換')
		};
		var cf = row('', E('a', { 'class': 'btn cbi-button', 'href': CF_TOKEN, 'target': '_blank', 'rel': 'noopener' }, '到 Cloudflare 建立 Token'), '權限已填好，登入後確認建立，再把 Token 複製貼上。');
		var show = function() {
			cf.style.display = prov.value == 'cloudflare' ? '' : 'none';
			Object.keys(rows).forEach(function(k) { rows[k].style.display = FIELDS[k].indexOf(prov.value) >= 0 ? '' : 'none'; });
			var ali = prov.value == 'aliyun';
			rows.username.firstChild.textContent = ali ? 'AccessKey ID' : '用戶名';
			rows.password.firstChild.textContent = ali ? 'AccessKey Secret' : '密碼';
		};
		prov.addEventListener('change', show);
		show();

		return E([], [
			E('h2', {}, 'DDNS 動態域名'),
			E('div', { 'class': 'cbi-map-descr' }, '寬頻換 IP 後自動更新域名，客戶端用域名連接就不怕 IP 變。'),
			this.statusBox(data[1]),
			E('div', { 'class': 'cbi-section' }, E('div', { 'class': 'cbi-section-node' }, [
				row('啟用', check('enabled', d.enabled)),
				row('服務商', prov),
				row('域名', text('domain', d.domain, 'text', 'vpn.example.com'), '例如 vpn.example.com 或 myname.duckdns.org'),
				rows.zone, cf, rows.token, rows.server, rows.username, rows.password, rows.url,
				row('同時更新 IPv6', check('ipv6', d.ipv6)),
				row('檢查間隔', text('interval', d.interval ? dur(d.interval) : '5m'), '最短 1m'),
				row('作為公開地址', check('public', d.use_as_public_host), '客戶端訂閱改用這個域名連接；關閉後會改回公網 IP')
			]))
		]);
	},

	handleSave: function() {
		var v = function(id) { return document.getElementById('dd-' + id).value.trim(); };
		var on = function(id) { return document.getElementById('dd-' + id).checked; };
		var s = this.settings;
		s.ddns = Object.assign(s.ddns || {}, {
			enabled: on('enabled'), provider: v('provider'), domain: v('domain'), zone: v('zone'), token: v('token'),
			username: v('username'), password: document.getElementById('dd-password').value, server: v('server'),
			url: v('url'), ipv6: on('ipv6'), interval: v('interval') || '5m', use_as_public_host: on('public')
		});
		return api('PUT', '/api/settings', s).then(function(r) {
			var host = r && r.public_host;
			ui.addNotification(null, E('p', host && host !== s.public_host ? '已儲存，公開地址已改為 ' + host : '已儲存'), 'info');
			if (host) s.public_host = host;
			window.setTimeout(function() { api('GET', '/api/ddns').then(this.statusBox.bind(this)); }.bind(this), 3000);
		}.bind(this)).catch(function(e) { ui.addNotification(null, E('p', e.message), 'danger'); });
	},

	handleSaveApply: function() { return this.handleSave(); },
	handleReset: null
});
