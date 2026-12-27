'use strict';
'require view';
'require vhos.kit as kit';

/* vhOS: the VPN of the whole house: on or off, which line, and which VPN it is: a VPN-HUB
   subscription, or one of the person's own on this router (Surfshark, a WireGuard file...). */

const { h } = kit;

const KIND = { surfshark: 'Surfshark', nordvpn: 'NordVPN', wireguard: 'WireGuard', openvpn: 'OpenVPN', links: '分享連結' };
const ADD = [
	[ 'hub', 'VPN-HUB', '管理員給你的 vpnhub:// 連結' ],
	[ 'surfshark', 'Surfshark', '全部地點都可以選' ],
	[ 'nordvpn', 'NordVPN', '全部城市都可以選' ],
	[ 'file', 'WireGuard 或 OpenVPN 檔案', '任何服務商的 .conf 或 .ovpn' ],
	[ 'links', '分享連結或訂閱網址', 'Shadowsocks、VLESS、VMess、Trojan、Hysteria2、TUIC、AnyTLS' ]
];

return view.extend({
	load() {
		return Promise.all([ kit.api('status'), kit.api('lan'), kit.api('vpn') ]).then(([ s, lan, own ]) => { this.d = [ s, this.hop || {}, lan ]; this.own = own; });
	},

	render() {
		this.box = h('div.vh-page');
		this.draw();
		/* asks the server, which may be slow: the page does not wait for it */
		if (this.d[0].configured) kit.api('hop').then(j => { this.hop = this.d[1] = j; this.draw(); }).catch(() => {});
		kit.every(8, () => kit.api('status').then(s => {
			const tried = this.d[0].trying && !s.trying;
			this.d[0] = s;
			if (tried) return this.refresh();
			if (!this.box.contains(document.activeElement) || document.activeElement.tagName == 'BUTTON') this.draw();
		}));
		return this.box;
	},

	refresh(ms) {
		return new Promise(r => window.setTimeout(r, ms || 0)).then(() => this.load()).then(() => this.draw());
	},

	draw() {
		if (this.adding && this.box.firstChild) return;
		const [ s, hop, lan ] = this.d, focus = document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.line : null;
		this.box.replaceChildren(h('div.vh-cols', {}, s.configured ? [ this.power(s, hop, lan), this.where(s), this.vpns(s) ] : [ this.vpns(s) ]));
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
			kit.bypass(s, set('bypass_cn')),
			s.source == 'own' ? null : kit.toggle('線路被封時通知主機', s.auto_report, set('auto_report'), '主機會換過端口'),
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
			].concat(nodes.map(n => item(n.tag, s.source == 'own' ? n.tag : kit.PROTO[n.proto] || n.proto,
				(s.source == 'own' ? (kit.PROTO[n.proto] || n.proto) + ' ' : '') + (n.network || '').toUpperCase() + ' ' + n.port + (n.suspect ? '，疑似被封' : ''),
				n.tested === false ? '未測試' : n.delay < 0 ? '逾時' : n.delay + ' 毫秒',
				s.selection != 'smart' && n.tag == s.current, n.suspect || n.delay < 0 && n.tested !== false ? '.bad' : '')))),
			nodes.length ? null : h('p.vh-sub', {}, '未測試過線路。'),
			kit.button('測試全部線路', () => kit.api('check', {}).then(() => { kit.say('正在測試，約半分鐘'); return this.refresh(12000); }), 'wide')
		]);
	},

	/* The places of a VPN, to move it to one of them. */
	places(v, box) {
		return kit.api('vpn', { places: v.id }).then(j => {
			const find = kit.input('', { type: 'search', placeholder: '搜尋國家或城市', 'aria-label': '搜尋國家或城市' });
			const ul = h('ul.vh-list.pick.vh-scroll', { role: 'radiogroup', 'aria-label': '地點' });
			const all = j.places.map(p => ({ p, name: kit.place(p), key: (kit.place(p) + ' ' + p.country_name + ' ' + p.country).toLowerCase() }))
				.sort((x, y) => x.name.localeCompare(y.name, 'zh-Hant'));
			const draw = () => {
				const q = find.value.trim().toLowerCase();
				ul.replaceChildren(...all.filter(x => x.key.indexOf(q) >= 0).map(x => {
					const b = h('button', { type: 'button', role: 'radio', 'aria-checked': (j.place || {}).id == x.p.id }, [
						h('span', {}, h('b', {}, x.name)), h('em', {}, x.p.load ? '負載 ' + x.p.load + '%' : '') ]);
					b.addEventListener('click', () => { b.classList.add('wait'); this.change({ id: v.id, place: x.p.id }).catch(e => { b.classList.remove('wait'); kit.fail(e); }); });
					return h('li', {}, b);
				}));
			};
			find.addEventListener('input', draw);
			draw();
			this.adding = true;
			box.replaceChildren(h('div.vh-form', {}, find), ul, kit.button('取消', () => { this.adding = false; this.draw(); }, 'wide'));
		});
	},

	/* One server at a place of the person's choice, or a list of lines. */
	where(s) {
		const v = s.source == 'own' ? s.vpn : null;
		if (!v || !v.places) return ((s.state || {}).nodes || []).length > 1 || !v ? this.lines(s) : null;
		const box = h('div'), l = kit.line(s);
		box.append(kit.button('更換地點', () => this.places(v, box), 'wide'));
		return kit.card('地點', [ h('div.vh-state', {}, kit.place(v.place) || v.name), h('p.vh-sub', {}, KIND[v.kind] + (l && l.delay != null ? '，' + l.delay + ' 毫秒' : '')), box ]);
	},

	/* Every VPN of this router; one is in use. */
	vpns(s) {
		const o = this.own, all = (o.hub ? [ { id: 'hub', name: 'VPN-HUB', detail: o.hub, active: o.source == 'hub' } ] : [])
			.concat(o.list.map(v => ({ id: v.id, name: v.name, active: v.active, failed: v.failed, places: v.places, detail: [ KIND[v.kind] == v.name ? '' : KIND[v.kind], kit.place(v.place), v.lines > 1 ? v.lines + ' 條線路' : '' ].filter(x => x).join('，') })));
		const box = h('div');
		const open = () => { this.adding = true; box.replaceChildren(...this.form(s)); };
		if (!s.configured && !all.length) {
			box.append(...this.form(s));
			return kit.card('加入 VPN', box, '加入之後，全屋裝置就可以經 VPN 上網。可以加多過一個，每次用其中一個。');
		}
		box.append(kit.button('加入另一個 VPN', open, 'wide'));
		return kit.card('這部路由器的 VPN', [
			h('ul.vh-list.pick', { role: 'radiogroup', 'aria-label': '用哪個 VPN' }, all.map(v => {
				const b = h('button', { type: 'button', role: 'radio', 'aria-checked': v.active }, h('span', {}, [ h('b', {}, v.name), h('small', {}, v.detail), v.failed ? h('small.vh-failed', {}, '上次連不到：' + v.failed.split('。')[0]) : null ].filter(x => x)));
				b.addEventListener('click', () => {
					if (v.active) return;
					b.classList.add('wait');
					this.change({ use: v.id }).catch(e => { kit.fail(e); return this.refresh(); });
				});
				return h('li.vh-with', {}, [ b, v.failed && v.places ? h('button.vh-del', { type: 'button', on: { click: () => this.places(v, box).catch(e => kit.fail(e)) } }, '換地點') : null, h('button.vh-del', { type: 'button', 'aria-label': '移除 ' + v.name, on: { click: () => this.remove(v) } }, '移除') ].filter(x => x));
			})),
			h('a.vh-row', { href: L.url('admin/services/vpnhub-client/overview') }, [ h('span', {}, '配對手機 App'), h('span.vh-val', {}, s.paired_devices ? s.paired_devices + ' 部' : '未配對') ]),
			o.source == 'hub' ? kit.button('更新訂閱', () => kit.api('update', {}).then(() => { kit.say('正在更新'); return this.refresh(6000); }), 'wide') : null,
			box
		]);
	},

	remove(v) {
		return kit.ask('移除「' + v.name + '」？', v.active ? '它正在使用。移除之後，全屋裝置會直接上網。' : '之後要用就要重新加入。', '移除', true)
			.then(yes => yes && kit.api('vpn', { remove: v.id }).then(() => v.active ? new Promise(r => window.setTimeout(r, 2500)).then(() => window.location.reload()) : this.refresh()))
			.catch(e => kit.fail(e));
	},

	/* Sends the change and waits until the router has tried it. */
	change(body, op) {
		return kit.api(op || 'vpn', body).then(() => { kit.say('正在連接並測試，最多約一分鐘'); return kit.tried(); }).then(() => {
			this.adding = false;
			kit.say('已連接');
			if (!kit.hasVpn()) return window.location.reload();
			return this.refresh(500);
		});
	},

	form(s) {
		const out = h('div'), list = h('ul.vh-list.pick', { role: 'radiogroup', 'aria-label': '哪一種 VPN' });
		const pick = (k) => {
			Array.from(list.querySelectorAll('button')).forEach((b, i) => b.setAttribute('aria-checked', ADD[i][0] == k));
			out.replaceChildren(...this.fields(k));
		};
		list.append(...ADD.map(([ k, name, detail ]) => h('li', {}, h('button', { type: 'button', role: 'radio', 'aria-checked': false, on: { click: () => pick(k) } }, h('span', {}, [ h('b', {}, name), h('small', {}, detail) ])))));
		return [ list, out, s.configured || this.own.list.length ? kit.button('取消', () => { this.adding = false; this.refresh(); }, 'wide') : null ].filter(x => x);
	},

	fields(k) {
		const ext = (url, text) => h('a', { href: url, target: '_blank', rel: 'noreferrer' }, text);
		const send = (get, op) => kit.button('加入並測試', () => this.change(get(), op), 'primary.wide');
		const need = (v, why) => { if (!v.trim()) throw new Error(why); return v.trim(); };
		if (k == 'hub') {
			const link = kit.input('', { placeholder: 'vpnhub://import?…' });
			return [ h('div.vh-form', {}, kit.field('連結', link, '也可以用 VPN-HUB App 掃描二維碼')), send(() => ({ link: need(link.value, '請貼上管理員給你的連結') }), 'import') ];
		}
		if (k == 'surfshark' || k == 'nordvpn') {
			const shark = k == 'surfshark', key = kit.secret('', { autocomplete: 'off' }), place = kit.placeSelect(k);
			return [
				h('p.vh-sub', {}, shark ? [ '在 ', ext('https://my.surfshark.com/', 'Surfshark 網站'), '的「手動設定」選 WireGuard，產生一組金鑰，把私鑰貼到這裡。' ]
					: [ '在 ', ext('https://my.nordaccount.com/', 'Nord Account'), ' 的 NordVPN 選「手動設定」，產生一個 access token，貼到這裡。' ]),
				h('div.vh-form', {}, [ kit.field(shark ? '私鑰（Private key）' : 'Access token', key, '只會存放在這部路由器'), kit.field('地點', place, '之後隨時可以更換') ]),
				send(() => ({ add: { kind: k, place: place.value, text: need(key.input.value, shark ? '請貼上私鑰' : '請貼上 access token') } }))
			];
		}
		const name = kit.input('', { placeholder: '例如 公司', maxlength: 40 });
		const text = h('textarea', { rows: 6, spellcheck: 'false', autocapitalize: 'off', placeholder: k == 'file' ? '[Interface]…' : 'vless://… 或 https://…' });
		if (k == 'links') return [
			h('div.vh-form', {}, [ kit.field('連結', text, '每行一條，也可以是一個訂閱網址'), kit.field('名稱（可以不填）', name) ]),
			send(() => ({ add: { kind: 'links', name: name.value, text: need(text.value, '請貼上連結') } }))
		];
		const user = kit.input('', { autocomplete: 'off' }), pass = kit.secret('', { autocomplete: 'off' });
		const login = h('div.vh-form', { hidden: true }, [ kit.field('用戶名', user), kit.field('密碼', pass) ]);
		const see = () => { login.hidden = !/^\s*auth-user-pass/m.test(text.value); };
		const file = h('input', { type: 'file', accept: '.conf,.ovpn,text/plain', 'aria-label': '選擇檔案', on: { change: () => {
			const f = file.files[0];
			if (!f) return;
			if (f.size > 100000) return kit.fail(new Error('檔案太大'));
			f.text().then(t => { text.value = t; if (!name.value) name.value = f.name.replace(/\.[a-z]+$/i, ''); see(); });
		} } });
		text.addEventListener('input', see);
		return [
			h('div.vh-form', {}, [ kit.field('選擇檔案', file), kit.field('或者貼上內容', text), kit.field('名稱（可以不填）', name) ]), login,
			send(() => ({ add: { kind: 'file', name: name.value, text: need(text.value, '請選擇檔案或者貼上內容'), username: user.value, password: pass.input.value } }))
		];
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
