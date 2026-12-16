'use strict';
'require view';
'require form';

return view.extend({
	render: function() {
		var m, s, o;

		m = new form.Map('knot-resolver', 'Knot Resolver · 基础设置',
			'此页面只开放当前服务已接入的基础控制。国内加密 DNS、PassWall 节点跟随和 SOCKS5 备用线路将在对应后端完成后开放控制。');

		s = m.section(form.TypedSection, 'resolver', '解析服务');
		s.anonymous = true;
		s.addremove = false;

		o = s.option(form.Flag, 'enabled', '启用 Knot Resolver');
		o.default = '1';
		o.rmempty = false;
		o.description = '保存并应用后，由 procd 管理服务启停。';

		o = s.option(form.DummyValue, 'listen_address', '监听地址');
		o.cfgvalue = function() { return '127.0.0.1'; };

		o = s.option(form.DummyValue, 'listen_port', '监听端口');
		o.cfgvalue = function() { return '5703（UDP + TCP）'; };

		o = s.option(form.DummyValue, 'dnssec_validation', 'DNSSEC 验证');
		o.cfgvalue = function() { return '关闭（按当前需求）'; };

		return m.render();
	}
});
