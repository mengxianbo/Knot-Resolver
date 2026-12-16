'use strict';
'require view';
'require rpc';
'require ui';

var callDiagnose = rpc.declare({
	object: 'knot-resolver',
	method: 'diagnose'
});

var callProbe = rpc.declare({
	object: 'knot-resolver',
	method: 'probe_local'
});

var callPasswall = rpc.declare({
	object: 'knot-resolver',
	method: 'passwall_status'
});

var callSocksStatus = rpc.declare({
	object: 'knot-resolver',
	method: 'socks5_status'
});

var callSocksProbe = rpc.declare({
	object: 'knot-resolver',
	method: 'probe_socks5_udp'
});

var callPasswallProbe = rpc.declare({
	object: 'knot-resolver',
	method: 'probe_passwall_udp'
});

var callServiceStart = rpc.declare({
	object: 'knot-resolver',
	method: 'service_start'
});

var callServiceStop = rpc.declare({
	object: 'knot-resolver',
	method: 'service_stop'
});

var callServiceRestart = rpc.declare({
	object: 'knot-resolver',
	method: 'service_restart'
});

function text(value, fallback) {
	return value === undefined || value === null || value === '' ? (fallback || '未知') : String(value);
}

function metric(label, value, detail) {
	return E('div', { 'class': 'cbi-section', 'style': 'margin:0;padding:16px;min-width:150px;flex:1 1 180px' }, [
		E('div', { 'style': 'font-size:13px;color:var(--text-color-secondary);margin-bottom:8px' }, label),
		E('div', { 'style': 'font-size:22px;font-weight:600;line-height:1.3' }, value),
		detail ? E('div', { 'style': 'font-size:12px;color:var(--text-color-secondary);margin-top:6px' }, detail) : ''
	]);
}

function statusRow(label, value, detail) {
	return E('tr', {}, [
		E('td', {}, label),
		E('td', {}, E('strong', {}, value)),
		E('td', { 'style': 'color:var(--text-color-secondary)' }, detail || '')
	]);
}

return view.extend({
	load: function() {
		return Promise.all([
			callDiagnose().catch(function(err) { return { error: String(err) }; }),
			callProbe().catch(function(err) { return { error: String(err) }; }),
			callPasswall().catch(function(err) { return { error: String(err), sync_state: 'unavailable' }; }),
			callSocksStatus().catch(function(err) { return { error: String(err), enabled: false }; })
		]);
	},

	render: function(data) {
		var d = data[0] || {};
		var p = data[1] || {};
		var pw = data[2] || {};
		var socks = data[3] || {};
		var features = d.features || {};
		var telemetry = d.telemetry || {};
		var ready = d.release_ready === true;
		var processState = d.process_running === true ? '运行中' : '未运行';
		var udpState = p.udp_query === 'passed' ? '正常' : text(p.udp_query, '未检测');
		var tcpState = p.tcp_query === 'passed' ? '正常' : text(p.tcp_query, '未检测');
		var warning = d.error || p.error || '当前版本仍处于开发阶段；未实现的功能会明确显示，不会伪造运行状态。';
		var rows = [
			statusRow('Knot Resolver 进程', processState, 'PID: ' + text(d.pid, '—')),
			statusRow('本地 DNS · UDP', udpState, '127.0.0.1:5703'),
			statusRow('本地 DNS · TCP', tcpState, '127.0.0.1:5703'),
			statusRow('国内加密 DNS', text(features.domestic_doh), 'DoH / DoT 后端尚未接入'),
			statusRow('PassWall 当前节点', text(pw.configured_node, '未选择'), '运行时节点：' + text(pw.active_node, '未检测') + '；同步状态：' + text(pw.sync_state, '未知') + '；本地 SOCKS：' + text(pw.socks_server, '未运行')),
			statusRow('国外递归出口闸门', text(pw.guard_state, '未知'), '状态原因：' + text(pw.guard_reason, '未检测') + '；未通过时阻断 kresd 明文 DNS 出站'),
			statusRow('PassWall 迭代递归', text(features.passwall_iterative_egress), '由 PassWall 闸门检查节点标记、路由规则和端到端迭代探测'),
			statusRow('SOCKS5 备用线路', socks.enabled ? '已配置' : '未启用', text(socks.host, '未填写') + ':' + text(socks.port, '1080')),
			statusRow('SOCKS5 UDP ASSOCIATE', (features.socks5_udp_associate === 'manual_probe_available' ? '手动探测可用' : text(features.socks5_udp_associate)), '已实现 UDP ASSOCIATE 与根 DNS UDP 探测；完整迭代递归和自动接管尚未实现'),
			statusRow('出口防回环', text(features.egress_loop_prevention), 'nftables 仅允许 kresd DNS 流量携带 PassWall mark；仍需设备级抓包验收')
		];

		var passwallProbeButton = E('button', {
			'class': 'btn cbi-button cbi-button-action',
			'click': ui.createHandlerFn(this, function() {
				return callPasswallProbe().then(function(result) {
					var message = result.udp_associate === 'passed' ?
						'PassWall 当前节点 SOCKS UDP ASSOCIATE 与根 DNS 响应测试通过；完整迭代递归尚未验证。' :
						'PassWall 当前节点 UDP 探测未通过：' + text(result.reason, '未知原因');
					ui.addNotification(null, E('p', {}, message), result.udp_associate === 'passed' ? 'info' : 'warning');
				}).catch(function(err) {
					ui.addNotification(null, E('p', {}, 'PassWall UDP 探测调用失败：' + String(err)), 'error');
				});
			})
		}, '测试 PassWall 当前节点 UDP');

		function serviceButton(view, label, action) {
			return E('button', {
				'class': 'btn cbi-button cbi-button-action',
				'click': ui.createHandlerFn(view, function() {
					return action().then(function(result) {
						var ok = result && result.exit_code === 0;
						ui.addNotification(null, E('p', {}, ok ? (label + '已执行') : (label + '失败，退出码：' + text(result && result.exit_code, '未知'))), ok ? 'info' : 'error');
						if (ok)
							window.setTimeout(function() { window.location.reload(); }, 900);
					}).catch(function(err) {
						ui.addNotification(null, E('p', {}, label + '调用失败：' + String(err)), 'error');
					});
				})
			}, label);
		}

		var controlButtons = [
			serviceButton(this, '启动服务', callServiceStart),
			serviceButton(this, '停止服务', callServiceStop),
			serviceButton(this, '重启服务', callServiceRestart)
		];

		var probeButton = E('button', {
			'class': 'btn cbi-button cbi-button-action',
			'click': ui.createHandlerFn(this, function() {
				return callSocksProbe().then(function(result) {
					var message = result.udp_associate === 'passed' ?
						'SOCKS5 UDP ASSOCIATE 与根 DNS 响应测试通过；完整迭代递归尚未验证。' :
						'SOCKS5 UDP 探测未通过：' + text(result.reason, '未知原因');
					ui.addNotification(null, E('p', {}, message), result.udp_associate === 'passed' ? 'info' : 'warning');
				}).catch(function(err) {
					ui.addNotification(null, E('p', {}, 'SOCKS5 UDP 探测调用失败：' + String(err)), 'error');
				});
			})
		}, '测试 SOCKS5 UDP 根 DNS');

		return E('div', { 'class': 'cbi-map' }, [
			E('div', { 'style': 'display:flex;align-items:flex-start;justify-content:space-between;gap:16px;flex-wrap:wrap;margin-bottom:18px' }, [
				E('div', {}, [
					E('h2', { 'style': 'margin-bottom:6px' }, 'Knot Resolver'),
					E('div', { 'style': 'color:var(--text-color-secondary)' }, '官方解析核心 · OpenWrt 中文控制中心')
				]),
				E('div', { 'class': 'cbi-button cbi-button-action', 'style': 'pointer-events:none;opacity:0.85' }, ready ? '验收通过' : '开发中 · 未达到发布条件')
			]),
			E('div', { 'class': 'alert-message ' + (ready ? 'success' : 'warning') }, warning),
			E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap;margin:12px 0' }, controlButtons.concat([ probeButton, passwallProbeButton ])),
			E('div', { 'style': 'display:flex;gap:12px;flex-wrap:wrap;margin:16px 0' }, [
				metric('服务状态', processState, '配置开关：' + text(d.enabled)),
				metric('本地 UDP', udpState, '监听端口 5703'),
				metric('本地 TCP', tcpState, '监听端口 5703'),
				metric('真实查询记录', text(telemetry.records, '0'), telemetry.available ? '采集器已连接' : '采集器未就绪')
			]),
			E('h3', {}, '解析与代理线路'),
			E('table', { 'class': 'table' }, [
				E('tr', {}, [
					E('th', {}, '功能'),
					E('th', {}, '当前状态'),
					E('th', {}, '说明')
				])
			].concat(rows)),
			E('h3', { 'style': 'margin-top:22px' }, '运行信息'),
			E('div', { 'class': 'cbi-section' }, [
				E('div', { 'style': 'display:flex;gap:24px;flex-wrap:wrap;padding:12px' }, [
					E('div', {}, [ E('small', {}, '监听地址'), E('div', {}, text(d.listen_address, '127.0.0.1') + ':' + text(d.listen_port, '5703')) ]),
					E('div', {}, [ E('small', {}, '进程 PID'), E('div', {}, text(d.pid, '—')) ]),
					E('div', {}, [ E('small', {}, '检测工具'), E('div', {}, text(p.probe_tool, '不可用')) ]),
					E('div', {}, [ E('small', {}, '发布就绪'), E('div', {}, ready ? '是' : '否') ])
				])
			]),
			E('p', { 'style': 'margin-top:14px;color:var(--text-color-secondary);font-size:12px' },
				'说明：SOCKS5 按钮会实际执行 UDP ASSOCIATE 并通过代理发送 DNS 查询；它不代表递归查询流量已经自动接管。编译成功也不代表节点跟随和防泄漏已经通过设备验收。')
		]);
	}
});
