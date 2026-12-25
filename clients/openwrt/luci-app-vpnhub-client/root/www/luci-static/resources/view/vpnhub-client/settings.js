'use strict';
'require view';
'require form';
'require fs';
'require ui';

// VPN-HUB router client settings (UCI vpnhub_client.main). Applying them
// reloads the service, which refreshes the profile and re-probes nodes.

function ddnsStatus() {
	return fs.exec_direct('/usr/bin/vpnhub-client', [ 'ddns', 'status', '--json' ], 'json').catch(function() { return null; });
}
// The country of this router's broadband, '' when not known.
function region() {
	return fs.exec_direct('/usr/bin/vpnhub-client', [ 'status', '--json' ], 'json').then(function(s) { return s.region || ''; }).catch(function() { return ''; });
}
function ago(ts) {
	var m = Math.round((Date.now() / 1000 - ts) / 60);
	if (m < 1) return '剛剛';
	if (m < 60) return m + ' 分鐘前';
	if (m < 2880) return Math.floor(m / 60) + ' 小時前';
	return Math.floor(m / 1440) + ' 天前';
}
function ddnsText(st) {
	if (!st) return '無法讀取 DDNS 狀態';
	if (!st.enabled) return '未啟用';
	var head = st.error ? st.domain + ' 更新失敗：' + st.error
		: st.checked_at ? st.domain + ' → ' + ([ st.ipv4, st.ipv6 ].filter(Boolean).join('、') || '—')
		: st.domain + ' 等待第一次更新';
	var bits = [];
	if (st.checked_at) bits.push('上次檢查：' + ago(st.checked_at));
	if (st.updated_at) bits.push('上次更改記錄：' + ago(st.updated_at));
	if (st.message && !st.error) bits.push(st.message);
	return head + (bits.length ? '（' + bits.join('，') + '）' : '');
}


// Client or server: one at a time (vpnhub-client mode).
function router(op, body) {
	var args = [ 'api', op ];
	if (body) args.push(JSON.stringify(body));
	return fs.exec('/usr/bin/vpnhub-client', args).then(function(r) {
		var out = r.stdout || '', j = JSON.parse(out.substring(out.indexOf('\n') + 1));
		if (parseInt(out) >= 300) throw new Error(j.error);
		return j;
	});
}
function modeSection(m) {
	var v = m.server;
	var sel = E('select', { 'class': 'cbi-input-select' }, [
		m.mode == 'both' ? E('option', { 'value': '' }, '兩個都在運行') : '',
		E('option', { 'value': 'client', 'selected': m.mode == 'client' ? '' : null }, '客戶端：家裏的裝置經 VPN 上網'),
		E('option', { 'value': 'server', 'selected': m.mode == 'server' ? '' : null, 'disabled': v.ready ? null : '' }, v.ready ? '伺服器：外面的裝置連回這部路由器' : '伺服器（路由器空間不足，沒有安裝）')
	]);
	var host = E('input', { 'class': 'cbi-input-text', 'value': v.host || '', 'placeholder': '公開 IP 或域名' });
	var pw = E('input', { 'class': 'cbi-input-text', 'type': 'password', 'autocomplete': 'new-password', 'placeholder': '最少 8 個字' });
	var row = function(label, el) { return E('div', { 'class': 'cbi-value' }, [ E('label', { 'class': 'cbi-value-title' }, label), E('div', { 'class': 'cbi-value-field' }, el) ]); };
	var fresh = E('div', { 'style': 'display:none' }, [ row('公開 IP 或域名', host), row('管理密碼', pw) ]);
	sel.addEventListener('change', function() { fresh.style.display = sel.value == 'server' && !v.set ? '' : 'none'; });
	var go = E('button', { 'class': 'btn cbi-button cbi-button-action', 'click': ui.createHandlerFn(this, function() {
		if (!sel.value || sel.value == m.mode) return;
		var body = { mode: sel.value };
		if (sel.value == 'server' && !v.set) { body.host = host.value.trim(); body.password = pw.value; }
		var wait = function() {
			return new Promise(function(r) { window.setTimeout(r, 2000); }).then(function() { return router('mode'); }).then(function(n) {
				if (n.state == 'running') return wait();
				if (n.state == 'failed') throw new Error(n.error);
				ui.menu.flushCache(); // other pages
				window.location.reload();
			});
		};
		return router('mode', body).then(wait).catch(function(e) { ui.addNotification(null, E('p', e.message), 'danger'); });
	}) }, '更改');
	return E('div', { 'class': 'cbi-section' }, [
		E('h3', {}, '這部路由器用作'),
		E('div', { 'class': 'cbi-section-descr' }, '客戶端和伺服器只可以用一個。更改之後另一個會停止，它的設定會保留。'),
		row('模式', sel), fresh, row('', go)
	]);
}

return view.extend({
	load: function() { return Promise.all([ ddnsStatus(), region(), router('mode').catch(function() { return null; }) ]); },

	render: function(data) {
		var ddns = data[0], mode = data[2], away = data[1] && data[1] != 'CN';
		var m = new form.Map('vpnhub_client', 'VPN-HUB 設定',
			mode && mode.mode == 'server' ? '用戶、端口和協議在「伺服器」頁設定。' : '訂閱在「狀態」頁匯入。修改「國內網站直連」會重新下載設定並重啟連接。');
		var s = m.section(form.NamedSection, 'main', 'vpnhub'), o;
		s.addremove = false;
		// A server has no VPN of its own to set up.
		if (!mode || mode.mode != 'server') {

		o = s.option(form.Flag, 'enabled', '啟用');
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.ListValue, 'selection', '線路選擇');
		o.value('smart', '智能選擇（按網絡狀況挑選協議）');
		o.value('auto', '最低延遲');
		o.value('manual', '手動（在狀態頁選擇）');
		o.default = 'smart';

		o = s.option(form.ListValue, 'preference', '智能選擇偏好');
		o.value('balanced', '平衡：優先 VLESS-Reality、Hysteria2');
		o.value('speed', '速度優先');
		o.value('stealth', '隱蔽優先：避開 WireGuard、OpenVPN');
		o.default = 'balanced';
		o.depends('selection', 'smart');

		o = s.option(form.Flag, 'auto_report', '自動回報封鎖',
			'端口或協議連續兩次偵測失敗時，通知伺服器立即更換端口。');
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Flag, 'bypass_cn', '國內網站直連', away ? '你不處於中國境內' : '中國大陸網站和 IP 不經過代理。');
		o.default = '1';
		o.readonly = away;
		o.rmempty = false;

		o = s.option(form.DummyValue, 'sub_url', '訂閱網址');
		o.cfgvalue = function(sid) {
			var v = this.map.data.get('vpnhub_client', sid, 'sub_url') || '';
			return v ? v.replace(/\/s\/.*/, '/s/••••••') : '尚未匯入';
		};

		}

		// DDNS: keep a domain on this router's WAN address (vpnhub-client ddns).
		s = m.section(form.NamedSection, 'ddns', 'ddns', 'DDNS 動態域名',
			'寬頻換 IP 後自動更新域名（每 5 分鐘和 WAN 重新連線時檢查）。地址取自 WAN 介面，不會用到 VPN 伺服器的 IP。');
		s.addremove = false;

		o = s.option(form.DummyValue, '_status', '狀態');
		o.cfgvalue = function() { return ddnsText(ddns); };
		o = s.option(form.Button, '_update', '立即更新');
		o.inputtitle = '立即更新';
		o.inputstyle = 'action';
		o.onclick = function() {
			return fs.exec('/usr/bin/vpnhub-client', [ 'ddns', 'update', 'force' ]).then(function(r) {
				ui.addNotification(null, E('p', (r.stdout || r.stderr || '').trim() || '已更新'), r.code ? 'danger' : 'info');
				return ddnsStatus();
			}).then(function(st) {
				var el = document.querySelector('[data-name="_status"] .cbi-value-field');
				if (el) el.textContent = ddnsText(st);
			});
		};

		o = s.option(form.Flag, 'enabled', '啟用');
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.ListValue, 'provider', '服務商');
		[ [ 'cloudflare', 'Cloudflare' ], [ 'duckdns', 'DuckDNS（免費）' ], [ 'dynv6', 'dynv6（免費）' ], [ 'noip', 'No-IP' ],
		  [ 'dynu', 'Dynu（免費）' ], [ 'dnspod', 'DNSPod（騰訊雲）' ], [ 'aliyun', '阿里雲（AccessKey）' ], [ 'dyndns2', '其他 DynDNS2 服務' ], [ 'custom', '自訂網址' ]
		].forEach(function(p) { o.value(p[0], p[1]); });
		o.default = 'cloudflare';

		o = s.option(form.Value, 'domain', '域名', '例如 home.example.com 或 myname.duckdns.org');
		o.datatype = 'hostname';

		var dep = function(opt, provs) { provs.forEach(function(p) { opt.depends('provider', p); }); };
		o = s.option(form.Value, 'zone', '主域名', '可留空，會自動判斷');
		dep(o, [ 'cloudflare', 'dnspod', 'aliyun' ]);
		// Cloudflare's page for a new token, the two permissions filled in.
		o = s.option(form.DummyValue, '_cf', ' ', '權限已填好，登入後確認建立，再把 Token 複製貼上。');
		o.renderWidget = function() {
			return E('a', { 'class': 'btn cbi-button', 'target': '_blank', 'rel': 'noopener',
				'href': 'https://dash.cloudflare.com/profile/api-tokens?permissionGroupKeys=%5B%7B%22key%22%3A%22dns%22%2C%22type%22%3A%22edit%22%7D%2C%7B%22key%22%3A%22zone%22%2C%22type%22%3A%22read%22%7D%5D&accountId=*&zoneId=all&name=VPN-HUB' }, '到 Cloudflare 建立 Token');
		};
		dep(o, [ 'cloudflare' ]);
		o = s.option(form.Value, 'token', 'API Token', 'Cloudflare：有 DNS 編輯權限的 API Token；DNSPod：ID,Token');
		o.password = true;
		dep(o, [ 'cloudflare', 'duckdns', 'dynv6', 'dnspod' ]);
		o = s.option(form.Value, 'server', '更新伺服器', '例如 members.dyndns.org');
		dep(o, [ 'dyndns2' ]);
		o = s.option(form.Value, 'username', '用戶名', '阿里雲：AccessKey ID');
		dep(o, [ 'noip', 'dynu', 'dyndns2', 'aliyun', 'custom' ]);
		o = s.option(form.Value, 'password', '密碼', '阿里雲：AccessKey Secret');
		o.password = true;
		dep(o, [ 'noip', 'dynu', 'dyndns2', 'aliyun', 'custom' ]);
		o = s.option(form.Value, 'url', '更新網址', '{ip}、{type}、{domain} 會被替換，例如 https://example.com/update?ip={ip}');
		dep(o, [ 'custom' ]);

		o = s.option(form.Flag, 'ipv6', '同時更新 IPv6（AAAA）');
		o.default = '0';
		o = s.option(form.Value, 'wan', 'WAN 介面', '預設 wan');
		o.placeholder = 'wan';
		o.optional = true;

		return m.render().then(function(el) { return mode ? E([], [ modeSection(mode), el ]) : el; });
	}
});
