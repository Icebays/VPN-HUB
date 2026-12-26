'use strict';
'require view';
'require vhos.kit as kit';
'require ui';

/* vhOS: static routes, to a network behind another router at home. */

const { h } = kit;

return view.extend({
	load() { return kit.api('routes'); },

	render(j) {
		this.page = h('div.vh-page');
		this.draw(j);
		return this.page;
	},

	draw(j) {
		const DEV = (r) => r.gateway || '直接連接';
		this.page.replaceChildren(
			kit.card('靜態路由', j.routes.length ? h('ul.vh-list', {}, j.routes.map(r => h('li', {}, h(r.managed ? 'button' : 'div', r.managed ? { type: 'button', on: { click: () => this.edit(r) } } : {}, [
				h('i', {}, kit.icon('route')),
				h('span', {}, [ h('b', {}, r.target), h('small', {}, '經 ' + (r.gateway || r.via) + (r.managed ? '' : '，在高級模式加入')) ]),
				h('em', {}, r.enabled ? '使用中' : '已停用')
			])))) : h('p.vh-sub', {}, '沒有靜態路由。'),
			'家裏有另一部路由器，後面還有一個網絡，就在這裏告訴路由器怎樣去。去這些網絡不會經 VPN。', kit.button('加入', () => this.edit(null), 'primary')),
			kit.card('路由表', h('table.vh-table', {}, [
				h('thead', {}, h('tr', {}, [ '目的網絡', '閘道', '網絡介面' ].map(t => h('th', {}, t)))),
				h('tbody', {}, j.table.map(r => h('tr', {}, [ r.target == 'default' ? '所有其他地址' : r.target, DEV(r), r.dev ].map(t => h('td', {}, t)))))
			]), '路由器現在實際用的路線。'));
	},

	edit(r) {
		const target = kit.input(r ? r.target : '', { placeholder: '10.0.5.0/24' }), gw = kit.input(r ? r.gateway : '', { inputmode: 'decimal', placeholder: '192.168.1.2' });
		const on = kit.toggle('使用', r ? r.enabled : true), error = h('p.vh-bad');
		const send = (a) => kit.api('routes', a).then(j => { ui.hideModal(); this.draw(j); }, e => { error.textContent = e.message; });
		ui.showModal(r ? '更改路由' : '加入路由', [
			h('div.vh-form', {}, [ kit.field('目的網絡', target, '/24 即是子網掩碼 255.255.255.0'), kit.field('閘道', gw, '另一部路由器在這個網絡的 IP') ]),
			on, error,
			h('div.right', {}, [
				r ? kit.button('刪除', () => send({ delete: r.id }), 'cbi-button-negative') : null,
				h('button.btn', { type: 'button', on: { click: () => ui.hideModal() } }, '取消'),
				kit.button('儲存', () => send(Object.assign({ target: target.value.trim(), gateway: gw.value.trim(), enabled: on.input.checked }, r ? { id: r.id } : {})), 'primary')
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
