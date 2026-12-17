'use strict';
'require view';
'require form';
'require rpc';
'require ui';

return view.extend({
	render: function() {
		var m, s, o;
		var updateRules = rpc.declare({ object: 'knot-resolver', method: 'domain_rules_update' });
		var getRulesStatus = rpc.declare({ object: 'knot-resolver', method: 'domain_rules_status' });
		var getDohStatus = rpc.declare({ object: 'knot-resolver', method: 'doh_status' });

		m = new form.Map('knot-resolver', 'Knot Resolver · 基础设置',
			'设置只保存到本插件自己的 UCI 配置，不修改 PassWall 节点、凭据、dnsmasq、DHCP 或系统 53 端口。');

		s = m.section(form.TypedSection, 'resolver', '解析服务');
		s.anonymous = true;
		s.addremove = false;

		o = s.option(form.Flag, 'enabled', '启用 Knot Resolver');
		o.default = '1';
		o.rmempty = false;
		o.description = '服务启停由 procd 管理。';

		o = s.option(form.DummyValue, 'listen_address', '监听地址');
		o.cfgvalue = function() { return '127.0.0.1'; };

		o = s.option(form.DummyValue, 'listen_port', '监听端口');
		o.cfgvalue = function() { return '5703（UDP + TCP）'; };

		o = s.option(form.DummyValue, 'dnssec_validation', 'DNSSEC 验证');
		o.cfgvalue = function() { return '关闭（按当前需求）'; };

		s = m.section(form.TypedSection, 'doh', '国内 DNS · 加密 DoH');
		s.anonymous = true;
		s.addremove = false;

		o = s.option(form.Flag, 'enabled', '启用国内 DoH');
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Value, 'primary_url', '阿里 DNS DoH 地址');
		o.default = 'https://dns.alidns.com/dns-query';
		o.rmempty = false;

		o = s.option(form.Value, 'primary_ip', '阿里 DNS 引导 IP');
		o.default = '223.5.5.5';
		o.datatype = 'ip4addr';
		o.rmempty = false;
		o.description = '通过 hosts 固定引导地址；HTTPS 请求仍使用域名进行 SNI 和证书主机名校验。';

		o = s.option(form.Value, 'secondary_url', 'DNSPod DoH 备用地址');
		o.default = 'https://doh.pub/dns-query';
		o.rmempty = false;

		o = s.option(form.DummyValue, '_secondary_bootstrap', 'DNSPod 引导');
		o.cfgvalue = function() { return '通过阿里 DNS 的 HTTPS JSON API 动态解析 doh.pub，并保留 doh.pub 的 TLS 主机名校验。'; };

		o = s.option(form.DummyValue, '_doh_status', 'DoH 运行探测');
		o.cfgvalue = function() {
			return getDohStatus().then(function(v) {
				return '阿里 DNS：' + v.primary + '；DNSPod：' + v.secondary + '；TLS：' + v.tls_validation;
			}).catch(function() { return '状态不可用'; });
		};

		s = m.section(form.TypedSection, 'rules', '国内/国外域名分类与自动规则');
		s.anonymous = true;
		s.addremove = false;

		o = s.option(form.Flag, 'enabled', '启用分类规则');
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Value, 'domestic_url', '国内域名规则源');
		o.default = 'https://raw.githubusercontent.com/Loyalsoldier/v2ray-rules-dat/release/direct-list.txt';
		o.rmempty = false;

		o = s.option(form.Value, 'foreign_url', '国外域名规则源');
		o.default = 'https://raw.githubusercontent.com/Loyalsoldier/v2ray-rules-dat/release/proxy-list.txt';
		o.rmempty = false;

		o = s.option(form.ListValue, 'interval_hours', '自动更新间隔');
		o.value('6', '每 6 小时');
		o.value('12', '每 12 小时');
		o.value('24', '每天');
		o.default = '12';
		o.rmempty = false;

		o = s.option(form.DummyValue, '_rules_status', '规则运行状态');
		o.cfgvalue = function() {
			return getRulesStatus().then(function(v) {
				return '结果：' + (v.result || '未知') + '；国内：' + (v.domestic_count || 0) +
					'；国外：' + (v.foreign_count || 0) + '；冲突项：' + (v.conflict_count || 0) + '；未支持正则：' + (v.skipped_regex_count || 0) + '；SHA256：' + (v.sha256 || '无');
			}).catch(function() { return '尚无有效规则或状态不可用'; });
		};

		o = s.option(form.Button, '_update_rules', '域名规则');
		o.inputtitle = '立即更新';
		o.inputstyle = 'apply';
		o.onclick = function() {
			return updateRules().then(function(v) {
				ui.addNotification(null, E('p', {}, '规则更新任务已执行，结果：' + (v.result || '请查看运行状态')), 'info');
				return getRulesStatus();
			}).catch(function() {
				ui.addNotification(null, E('p', {}, '规则更新失败；旧规则保持不变。'), 'error');
			});
		};

		s = m.section(form.TypedSection, 'socks5', '国外递归 · SOCKS5 备用线路');
		s.anonymous = true;
		s.addremove = false;

		o = s.option(form.Flag, 'enabled', '启用 SOCKS5 备用线路');
		o.default = '0';
		o.rmempty = false;
		o.description = '仅在 PassWall 主递归线路不可用时作为备用。当前版本会提供真实 UDP ASSOCIATE + DNS 探测；未通过探测时不会标记为可用。';

		o = s.option(form.Value, 'host', 'SOCKS5 IPv4 地址');
		o.datatype = 'ip4addr';
		o.placeholder = '例如 192.168.1.2';
		o.rmempty = true;
		o.description = '当前探测后端要求填写数字 IPv4，避免启动时通过系统明文 DNS 解析代理主机名。';

		o = s.option(form.Value, 'port', 'SOCKS5 端口');
		o.datatype = 'port';
		o.default = '1080';
		o.rmempty = false;

		o = s.option(form.Value, 'username', '用户名');
		o.rmempty = true;

		o = s.option(form.Value, 'password', '密码');
		o.password = true;
		o.rmempty = true;

		o = s.option(form.Value, 'probe_domain', 'UDP 递归探测域名');
		o.default = 'www.iana.org';
		o.datatype = 'hostname';
		o.rmempty = false;

		return m.render();
	}
});
