'use strict';
'require view';
'require form';

// VPN-HUB router client settings (UCI vpnhub_client.main). Applying them
// reloads the service, which refreshes the profile and re-probes nodes.

return view.extend({
	render: function() {
		var m = new form.Map('vpnhub_client', 'VPN-HUB 客戶端設定',
			'訂閱在「狀態」頁匯入。修改「國內網站直連」會重新下載設定並重啟連接。');
		var s = m.section(form.NamedSection, 'main', 'vpnhub');
		s.addremove = false;

		var o = s.option(form.Flag, 'enabled', '啟用');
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

		o = s.option(form.Flag, 'bypass_cn', '國內網站直連', '中國大陸網站和 IP 不經過代理。');
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.DummyValue, 'sub_url', '訂閱網址');
		o.cfgvalue = function(sid) {
			var v = this.map.data.get('vpnhub_client', sid, 'sub_url') || '';
			return v ? v.replace(/\/s\/.*/, '/s/••••••') : '尚未匯入';
		};

		return m.render();
	}
});
