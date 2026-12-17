'use strict';
'require view';
'require rpc';

var callEvents = rpc.declare({
	object: 'knot-resolver',
	method: 'query_events'
});

function cell(value, preformatted) {
	return E('td', { 'style': 'vertical-align:top;max-width:420px;overflow-wrap:anywhere' },
		preformatted ? E('pre', { 'style': 'white-space:pre-wrap;max-height:220px;overflow:auto;margin:0;font-size:11px' }, value || '—') : (value || '—'));
}

return view.extend({
	load: function() {
		return callEvents().catch(function(err) { return { events: [], error: String(err) }; });
	},

	render: function(data) {
		var events = data && Array.isArray(data.events) ? data.events : [];
		var rows = events.slice().reverse().map(function(event) {
			var msg = event.message || {};
			return E('tr', {}, [
				cell(msg.query_time || msg.response_time || '—'),
				cell(msg.type || event.type || '—'),
				cell(msg.query_address || '—'),
				cell(msg.query_message || '—', true),
				cell(msg.response_message || '—', true)
			]);
		});

		return E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, '实时 DNS 查询'),
			E('p', { 'style': 'color:var(--text-color-secondary)' },
				'数据来自 Knot Resolver 官方 dnstap 查询与响应事件。响应内容是解析器实际发出的 DNS 报文；没有事件时不会显示模拟记录。'),
			data && data.error ? E('div', { 'class': 'alert-message warning' }, data.error) : '',
			E('div', { 'class': 'cbi-section' }, [
				E('div', { 'style': 'padding:12px;color:var(--text-color-secondary)' },
					'当前保留 ' + events.length + ' 条事件；按配置上限循环覆盖旧记录。')
			]),
			E('table', { 'class': 'table' }, [
				E('tr', {}, [
					E('th', {}, '时间'),
					E('th', {}, '事件类型'),
					E('th', {}, '客户端'),
					E('th', {}, '查询报文'),
					E('th', {}, '实际响应报文')
				])
			].concat(rows.length ? rows : [
				E('tr', {}, [ E('td', { 'colspan': '5', 'style': 'text-align:center;color:var(--text-color-secondary)' }, '暂无真实 DNS 查询事件') ])
			]))
		]);
	}
});
