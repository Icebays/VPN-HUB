'use strict';
'require view';
'require vhos.kit as kit';

/* vhOS: what goes through the VPN and what does not, for devices on 分流. */

const { h } = kit;

return view.extend({
	load() { return Promise.all([ kit.api('services'), kit.api('lan'), kit.api('status') ]); },

	render([ sv, lan, st ]) {
		const r = lan.rules, hop = sv.multi_hop;
		const to = [ [ 'none', '自動' ], [ 'proxy', '經 VPN' ], [ 'direct', '直接' ] ].concat(hop ? [ [ 'hop', '多跳' ] ] : []);
		const lists = { proxy: (r.proxy || []).slice(), direct: (r.direct || []).slice(), hop: (r.hop || []).slice() };
		const save = () => kit.api('domains', hop || lists.hop.length ? lists : { proxy: lists.proxy, direct: lists.direct });

		const domains = (key, title) => {
			const chips = h('div.vh-chips'), input = kit.input('', { placeholder: 'example.com' });
			const draw = () => chips.replaceChildren(...lists[key].map(d => h('span', {}, [ d, h('button', { type: 'button', 'aria-label': '移除 ' + d, on: { click: () => {
				const was = lists[key];
				lists[key] = was.filter(x => x != d);
				draw();
				save().catch(e => { lists[key] = was; draw(); kit.fail(e); });
			} } }, '×') ])));
			const add = () => {
				const v = input.value.trim().toLowerCase().replace(/^https?:\/\//, '').replace(/\/.*[a-z].*$/, '').replace(/\/$/, '');
				if (!v || lists[key].indexOf(v) >= 0) return;
				const was = lists[key];
				lists[key] = was.concat([ v ]);
				return save().then(() => { input.value = ''; draw(); }, e => { lists[key] = was; throw e; });
			};
			const b = kit.button('加入', add);
			input.addEventListener('keydown', ev => { if (ev.key == 'Enter') b.click(); });
			draw();
			return h('div.vh-f', {}, [ h('label', {}, title), h('div.vh-add', {}, [ input, b ]), chips ]);
		};

		return h('div.vh-page', {}, h('div.vh-cols', {}, [
			kit.card('常用服務', h('div.vh-services', {}, sv.services.map(s => h('div.vh-row', {}, [ h('span', {}, s.name),
				kit.select(to, s.target, (v, el) => kit.api('services', { id: s.id, target: v }).then(() => { s.target = v; }, e => { el.value = s.target; kit.fail(e); })) ]))), '指定某個服務永遠經 VPN，或者永遠直接上網。'),
			h('div', {}, [
				kit.card('網域', [ domains('proxy', '永遠經 VPN'), domains('direct', '永遠直接'), hop ? domains('hop', '永遠經多跳') : null ], '子域名也包括在內，也可以填 IP 或網段。'),
				kit.card('國內網站', kit.toggle('國內網站直接上網', st.bypass_cn, (v) => kit.api('settings', { bypass_cn: v }), '只影響用「分流」的裝置'))
			])
		]));
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
