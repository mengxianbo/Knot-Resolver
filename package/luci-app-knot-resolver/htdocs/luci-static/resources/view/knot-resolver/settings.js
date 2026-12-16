'use strict';
'require view';
'require form';

return view.extend({
	render: function() {
		var m, s, o;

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
		o.rmempty = false;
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
