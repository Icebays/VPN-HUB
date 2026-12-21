'use strict';
'require view';
'require fs';
'require ui';

// Multi Hop on the router: traffic goes to the VPN-HUB server, then on
// through an exit in another country. The admin allows it per user in the
// panel; here the router picks its exit and what goes through it.

var BIN = '/usr/bin/vpnhub-client';
var MODES = [ [ 'split', '分流' ], [ 'global', '全局' ], [ 'hop', '多跳' ], [ 'direct', '直連' ] ];
var PROVIDER = { nordvpn: 'NordVPN', surfshark: 'Surfshark', wireguard: 'WireGuard' };

var CSS = '' +
	'.vh-badge{display:inline-block;padding:1px 8px;border-radius:999px;font-size:12px;line-height:1.6;white-space:nowrap}' +
	'.vh-ok{background:rgba(95,208,176,.2);color:#1e7c63}.vh-warn{background:rgba(242,181,68,.2);color:#8a5d00}' +
	'.vh-off{background:rgba(140,156,181,.2);color:#55657d}.vh-muted{opacity:.7;font-size:90%}' +
	'.vh-row{display:flex;gap:6px;flex-wrap:wrap;align-items:center}.vh-row select,.vh-row input{flex:1;min-width:200px}' +
	'.vh-chips{display:flex;gap:6px;flex-wrap:wrap;margin-top:8px}.vh-chip{display:inline-flex;align-items:center;gap:6px;padding:2px 4px 2px 10px;border-radius:999px;background:rgba(140,156,181,.18)}' +
	'.vh-chip button{border:0;background:none;cursor:pointer;font-size:15px;line-height:1;padding:2px 6px;color:inherit}';

var regionName = (function() {
	try {
		var dn = new Intl.DisplayNames([ 'zh-Hant' ], { type: 'region' });
		return function(cc) { try { return cc ? dn.of(cc) : ''; } catch (e) { return cc; } };
	} catch (e) {
		return function(cc) { return cc || ''; };
	}
})();

function run(args) {
	return fs.exec(BIN, args).then(function(r) {
		if (r.code !== 0) throw new Error((r.stderr || r.stdout || '').trim() || ('exit ' + r.code));
		return r.stdout;
	});
}
function json(args) { return run(args).then(function(out) { return JSON.parse(out); }); }
function fail(e) { ui.addNotification(null, E('p', e.message), 'danger'); }
function note(msg) { ui.addTimeLimitedNotification(null, E('p', msg), 3000, 'info'); }

function country(e) { return e.country ? regionName(e.country.toUpperCase()) || e.country_name || e.country : (e.country_name || ''); }
function label(e) {
	if (!e) return '未選擇';
	if (e.provider == 'wireguard') return (e.country_name || e.id) + (e.country ? '（' + country(e) + '）' : '');
	var c = country(e), city = e.city || '';
	return (city && city != c ? c + ' ' + city : c) || e.id;
}

return view.extend({
	load: function() {
		return Promise.all([
			json([ 'status', '--json' ]),
			json([ 'hop', '--json' ]).catch(function(e) { return { error: e.message }; }),
			json([ 'lan', '--json' ]).catch(function() { return []; }),
			json([ 'rules' ]).catch(function() { return {}; })
		]);
	},

	reload: function() {
		return this.load().then(function(d) {
			var n = document.getElementById('vh-root');
			if (n) n.replaceWith(this.body(d));
		}.bind(this));
	},

	setExit: function(id) {
		return run([ 'hop', 'set', id ]).then(function() {
			note(id ? '已更改出口，正在重新載入設定' : '已取消多跳');
			return this.reload();
		}.bind(this)).catch(fail);
	},

	setMode: function(d, mode) {
		return run([ 'device', d.mac, mode, d.name || '' ]).then(function() {
			note((d.name || d.mac) + ' 改為' + MODES.filter(function(m) { return m[0] == mode; })[0][1]);
		}).catch(function(e) { fail(e); return this.reload(); }.bind(this));
	},

	domain: function(op, d) {
		return run([ 'domain', op, 'hop', d ]).then(function() {
			note(op == 'add' ? '已加入 ' + d : '已移除 ' + d);
			return this.reload();
		}.bind(this)).catch(fail);
	},

	exitBox: function(h, rules) {
		if (h.error) return E('p', { 'class': 'vh-muted' }, '未能取得多跳資料：' + h.error);
		if (!h.enabled) return E('p', {}, '這個訂閱的用戶未開啟多跳。請管理員在管理面板（或 VPN-HUB App 的「管理」）打開這位用戶的「多跳」，並連接 NordVPN、Surfshark 或上載 WireGuard 出口。');
		var exits = (h.exits || []).slice().sort(function(a, b) {
			return (country(a) + ' ' + (a.city || '')).localeCompare(country(b) + ' ' + (b.city || ''), 'zh-Hant');
		});
		var cur = h.exit ? h.exit.id : '';
		var groups = {}, order = [];
		exits.forEach(function(e) {
			var k = e.provider == 'wireguard' ? '自訂出口' : country(e) || '其他';
			if (!groups[k]) { groups[k] = []; order.push(k); }
			groups[k].push(e);
		});
		var sel = E('select', { 'class': 'cbi-input-select', 'id': 'vh-exit' }, [ E('option', { 'value': '' }, exits.length ? '選擇出口…' : '管理員未有加入出口') ].concat(order.map(function(k) {
			return E('optgroup', { 'label': k }, groups[k].map(function(e) {
				var bits = [ PROVIDER[e.provider] || e.provider ];
				if (e.load) bits.push('負載 ' + e.load + '%');
				return E('option', { 'value': e.id, 'selected': e.id == cur ? '' : null }, label(e) + '（' + bits.join('，') + '）');
			}));
		})));
		var x = h.exit;
		var state = !x ? E('span', { 'class': 'vh-badge vh-off' }, '未選擇')
			: x.error ? E('span', { 'class': 'vh-badge vh-warn' }, x.error)
			: E('span', { 'class': 'vh-badge ' + (x.ready ? 'vh-ok' : 'vh-warn') }, x.ready ? '已連接' : '準備中');
		return E('div', {}, [
			E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr' }, [ E('td', { 'class': 'td left', 'width': '33%' }, '目前出口'), E('td', { 'class': 'td left' }, [ label(x), ' ', state ]) ]),
				E('tr', { 'class': 'tr' }, [ E('td', { 'class': 'td left' }, '設定'), E('td', { 'class': 'td left' }, rules.multi_hop
					? '已載入多跳節點'
					: E('span', { 'class': 'vh-muted' }, x ? '正在載入；按「更新訂閱」可立即重新下載' : '選擇出口後自動載入')) ])
			]),
			E('div', { 'class': 'vh-row', 'style': 'margin-top:8px' }, [
				sel,
				E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': ui.createHandlerFn(this, function() {
					var v = document.getElementById('vh-exit').value;
					if (!v) return fail(new Error('請先選擇出口'));
					return this.setExit(v);
				}) }, '使用這個出口'),
				x ? E('button', { 'class': 'btn cbi-button cbi-button-negative', 'click': ui.createHandlerFn(this, 'setExit', '') }, '取消多跳') : ''
			])
		]);
	},

	devicesBox: function(devs) {
		var rows = [ E('tr', { 'class': 'tr table-titles' }, [
			E('th', { 'class': 'th' }, '裝置'), E('th', { 'class': 'th' }, 'IP'), E('th', { 'class': 'th' }, '經 VPN')
		]) ];
		devs.slice().sort(function(a, b) { return (b.online - a.online) || (a.name || a.mac).localeCompare(b.name || b.mac); }).forEach(function(d) {
			var sel = E('select', { 'class': 'cbi-input-select', 'change': ui.createHandlerFn(this, function(ev) { return this.setMode(d, ev.target.value); }) },
				MODES.map(function(m) { return E('option', { 'value': m[0], 'selected': m[0] == d.mode ? '' : null }, m[1]); }));
			rows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, [ d.name || d.hostname || d.mac, E('div', { 'class': 'vh-muted' }, d.mac + (d.online ? '' : '（離線）')) ]),
				E('td', { 'class': 'td' }, d.ip || '—'),
				E('td', { 'class': 'td' }, sel)
			]));
		}, this);
		if (!devs.length) rows.push(E('tr', { 'class': 'tr placeholder' }, E('td', { 'class': 'td', 'colspan': 3 }, E('em', {}, '未找到裝置'))));
		return E('table', { 'class': 'table' }, rows);
	},

	domainsBox: function(rules) {
		var list = rules.hop || [];
		return E('div', {}, [
			E('div', { 'class': 'vh-row' }, [
				E('input', { 'id': 'vh-dom', 'class': 'cbi-input-text', 'placeholder': '例如 netflix.com', 'keydown': function(ev) {
					if (ev.key == 'Enter') document.getElementById('vh-dom-add').click();
				} }),
				E('button', { 'id': 'vh-dom-add', 'class': 'btn cbi-button cbi-button-add', 'click': ui.createHandlerFn(this, function() {
					var v = document.getElementById('vh-dom').value.trim();
					if (!v) return;
					return this.domain('add', v);
				}) }, '加入')
			]),
			list.length ? E('div', { 'class': 'vh-chips' }, list.map(function(d) {
				return E('span', { 'class': 'vh-chip' }, [ d, E('button', { 'title': '移除', 'click': ui.createHandlerFn(this, 'domain', 'del', d) }, '×') ]);
			}, this)) : E('p', { 'class': 'vh-muted', 'style': 'margin-top:8px' }, '未有網域。')
		]);
	},

	body: function(d) {
		var s = d[0], h = d[1], devs = d[2], rules = d[3];
		if (!s.configured) return E('div', { 'id': 'vh-root' }, E('p', {}, '請先在「狀態」頁匯入訂閱。'));
		var on = h.enabled && h.exit;
		return E('div', { 'id': 'vh-root' }, [
			E('div', { 'class': 'cbi-section' }, [ E('h3', {}, '出口'), this.exitBox(h, rules) ]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, '裝置'),
				E('p', { 'class': 'cbi-section-descr' }, '「多跳」：這部裝置經 VPN 的流量再經出口上網。「分流」：國內直連、其他經 VPN（預設）。「全局」：全部經 VPN。「直連」：不經 VPN。' +
					(on ? '' : '未開啟多跳時，「多跳」等於「全局」。')),
				this.devicesBox(devs)
			]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, '經多跳的網域'),
				E('p', { 'class': 'cbi-section-descr' }, '所有裝置訪問這些網域（包括子域名）時都經出口，例如只想某個串流網站用另一個國家。'),
				this.domainsBox(rules)
			])
		]);
	},

	render: function(d) {
		return E([], [
			E('style', {}, CSS),
			E('h2', {}, '多跳 Multi Hop'),
			E('div', { 'class': 'cbi-map-descr' }, '流量先到 VPN-HUB 伺服器，再經另一個國家的出口上網。'),
			this.body(d)
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
