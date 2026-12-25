'use strict';
'require view';
'require vhos.kit as kit';

/* vhOS: the VPN of the whole house: on or off, which line, which subscription. */

const { h } = kit;

return view.extend({
	load() {
		return Promise.all([ kit.api('status'), kit.api('lan') ]).then(([ s, lan ]) => { this.d = [ s, this.hop || {}, lan ]; });
	},

	render() {
		this.box = h('div.vh-page');
		this.draw();
		/* asks the server, which may be slow: the page does not wait for it */
		if (this.d[0].configured) kit.api('hop').then(j => { this.hop = this.d[1] = j; this.draw(); }).catch(() => {});
		kit.every(8, () => kit.api('status').then(s => {
			this.d[0] = s;
			if (!this.box.contains(document.activeElement) || document.activeElement.tagName == 'BUTTON') this.draw();
		}));
		return this.box;
	},

	refresh(ms) {
		return new Promise(r => window.setTimeout(r, ms || 0)).then(() => this.load()).then(() => this.draw());
	},

	draw() {
		const [ s, hop, lan ] = this.d, focus = document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.line : null;
		this.box.replaceChildren(h('div.vh-cols', {}, s.configured ? [ this.power(s, hop, lan), this.lines(s), this.sub(s) ] : [ this.sub(s) ]));
		if (focus) { const n = this.box.querySelector('[data-line="' + CSS.escape(focus) + '"]'); if (n) n.focus({ preventScroll: true }); }
	},

	power(s, hop, lan) {
		const v = kit.vpnState(s, hop.enabled ? hop.exit : null);
		const set = (k) => (x) => kit.api('settings', { [k]: x }).then(() => this.refresh(1500));
		return kit.card('VPN', [
			h('div.vh-state.' + v[0], {}, v[1]),
			h('p.vh-sub', {}, v[2]),
			kit.toggle('VPN 開關', s.enabled, (on) => kit.api('settings', { enabled: on }).then(() => this.refresh(2500))),
			h('div.vh-row.col', {}, [ h('span', {}, '新裝置怎樣上網'), kit.segment(kit.MODES, lan.default_mode, (m) => kit.api('default_mode', { mode: m }).then(() => { lan.default_mode = m; }), '新裝置怎樣上網') ]),
			kit.toggle('國內網站直接上網', s.bypass_cn, set('bypass_cn')),
			kit.toggle('線路被封時通知主機', s.auto_report, set('auto_report'), '主機會換過端口'),
			hop.enabled ? h('a.vh-row', { href: kit.link('hop') }, [ h('span', {}, '出口國家'), h('span.vh-val', {}, hop.exit ? kit.regionName(hop.exit.country) || hop.exit.country_name || hop.exit.id : '未選擇') ]) : null
		]);
	},

	lines(s) {
		const st = s.state || {}, nodes = st.nodes || [];
		const pick = (tag) => kit.api('select', { node: tag }).then(() => this.refresh(1200));
		const item = (tag, title, detail, value, on, cls) => {
			const b = h('button' + (cls || ''), { type: 'button', role: 'radio', 'aria-checked': on, 'data-line': tag }, [
				h('span', {}, [ h('b', {}, title), h('small', {}, detail) ]), h('em', {}, value) ]);
			b.addEventListener('click', () => { b.classList.add('wait'); pick(tag).catch(e => { b.classList.remove('wait'); kit.fail(e); }); });
			return h('li', {}, b);
		};
		const line = kit.line(s);
		return kit.card('線路', [
			h('ul.vh-list.pick', { role: 'radiogroup', 'aria-label': '線路' }, [
				item('smart', '智能選擇', s.selection == 'smart' && line ? '現在用 ' + line.name : '自動用最合適的，被封就轉', '', s.selection == 'smart')
			].concat(nodes.map(n => item(n.tag, kit.PROTO[n.proto] || n.proto,
				(n.network || '').toUpperCase() + ' ' + n.port + (n.suspect ? '，疑似被封' : ''),
				n.tested === false ? '未測試' : n.delay < 0 ? '逾時' : n.delay + ' 毫秒',
				s.selection != 'smart' && n.tag == s.current, n.suspect || n.delay < 0 && n.tested !== false ? '.bad' : '')))),
			nodes.length ? null : h('p.vh-sub', {}, '未測試過線路。'),
			kit.button('測試全部線路', () => kit.api('check', {}).then(() => { kit.say('正在測試，約半分鐘'); return this.refresh(12000); }), 'wide')
		]);
	},

	sub(s) {
		const link = kit.input('', { placeholder: 'vpnhub://import?…' });
		const go = () => {
			const v = link.value.trim();
			if (!v) throw new Error('請貼上管理員給你的連結');
			const follow = () => new Promise(r => window.setTimeout(r, 2000)).then(() => kit.api('import')).then(j => {
				if (j.state == 'running') return follow();
				if (j.state == 'failed' || j.error) throw new Error(j.error || '匯入失敗，已還原舊的訂閱');
			});
			return kit.api('import', { link: v }).then(() => { kit.say('正在下載並測試，約半分鐘'); return follow(); }).then(() => { kit.say('已匯入'); if (!s.configured) return window.location.reload(); return this.refresh(500); });
		};
		return kit.card(s.configured ? '訂閱' : '加入 VPN', [
			s.configured ? kit.row('主機', s.hub) : h('p.vh-sub', {}, '貼上管理員給你的 vpnhub:// 連結，或者用 VPN-HUB App 掃描二維碼。'),
			h('div.vh-form', {}, kit.field(s.configured ? '換過另一個訂閱' : '連結', link, s.configured ? '新的用不到的話，路由器會還原現在這個' : null)),
			kit.button('匯入', go, s.configured ? 'wide' : 'primary.wide'),
			s.configured ? kit.button('更新訂閱', () => kit.api('update', {}).then(() => { kit.say('正在更新'); return this.refresh(6000); }), 'wide') : null,
			h('a.vh-row', { href: L.url('admin/services/vpnhub-client/overview') }, [ h('span', {}, '配對手機 App'), h('span.vh-val', {}, s.paired_devices ? s.paired_devices + ' 部' : '未配對') ])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
