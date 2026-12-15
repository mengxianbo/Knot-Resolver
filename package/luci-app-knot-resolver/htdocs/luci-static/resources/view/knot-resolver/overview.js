'use strict';
'require view';
'require form';
'require rpc';
'require ui';

var callStatus = rpc.declare({
	object: 'luci',
	method: 'getFeatures',
	expect: { features: {} }
});

return view.extend({
	load: function() {
		return Promise.resolve({});
	},

	render: function() {
		var root = E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('Knot Resolver DNS 管理')),
			E('p', { 'class': 'alert-message notice' },
				_('目标监听：127.0.0.1:5703（UDP + TCP）。本页面只展示后端提供的真实数据；没有采集到查询时不会生成示例记录。')),
			E('div', { 'class': 'alert-message warning' },
				_('实时查询采集后端尚未接入：当前不显示伪造的查询量、延迟、缓存命中率或解析结果。')),
			E('h3', {}, _('协议与线路')),
			E('table', { 'class': 'table' }, [
				E('tr', {}, [ E('th', {}, _('项目')), E('th', {}, _('状态')) ]),
				E('tr', {}, [ E('td', {}, _('本地 DNS UDP')), E('td', {}, _('待后端实测')) ]),
				E('tr', {}, [ E('td', {}, _('本地 DNS TCP')), E('td', {}, _('待后端实测')) ]),
				E('tr', {}, [ E('td', {}, _('PassWall 递归 UDP / TCP')), E('td', {}, _('待端到端验证')) ]),
				E('tr', {}, [ E('td', {}, _('OpenRung 递归 UDP / TCP')), E('td', {}, _('待端到端验证')) ])
			]),
			E('h3', {}, _('实时 DNS 查询')),
			E('p', {}, _('暂无真实查询数据。完成查询事件采集器后，此处显示时间、客户端、域名、类型、传输协议、真实答案、TTL、响应码、耗时及两路竞速详情。'))
		]);
		return root;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
