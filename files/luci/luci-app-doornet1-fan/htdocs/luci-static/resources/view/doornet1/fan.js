'use strict';
'require view';
'require rpc';
'require ui';

var callStatus = rpc.declare({
	object: 'luci.doornet1-fan',
	method: 'status',
	expect: {}
});

var callAction = rpc.declare({
	object: 'luci.doornet1-fan',
	method: 'action',
	expect: { ok: false }
});

function row(label, value) {
	return E('tr', { 'class': 'tr' }, [
		E('td', { 'class': 'td left', 'width': '40%' }, [ label ]),
		E('td', { 'class': 'td left' }, [ value != null && value !== '' ? String(value) : '-' ])
	]);
}

function table(rows) {
	return E('table', { 'class': 'table' }, rows);
}

return view.extend({
	load: function() {
		return L.resolveDefault(callStatus(), {});
	},

	runAction: function(name) {
		return callAction(name).then(function(res) {
			if (res && res.ok)
				ui.addNotification(null, E('p', _('Action completed: %s').format(name)));
			else
				ui.addNotification(null, E('p', _('Action failed: %s').format(
					res && res.error ? res.error : (res && res.output ? res.output : name))));
			return callStatus();
		}).then(function(status) {
			this.render(status || {});
		}.bind(this)).catch(function(e) {
			ui.addNotification(null, E('p', e.message));
		});
	},

	render: function(status) {
		var fan = status.fan || {};
		var temp = fan.temperature_c != null ? fan.temperature_c + ' °C' : '-';
		var fanTable = table([
			row(_('CPU temperature'), temp),
			row(_('PWM period'), fan.period_ns != null ? fan.period_ns + ' ns' : '-'),
			row(_('PWM duty'), fan.duty_ns != null ? fan.duty_ns + ' ns' : '-'),
			row(_('Fan speed'), fan.duty_percent != null ? fan.duty_percent + ' %' : '-'),
			row(_('PWM enabled'), fan.enabled == null ? '-' : (fan.enabled ? _('on') : _('off'))),
			row(_('Temperature daemon'), fan.daemon ? _('installed') : _('missing'))
		]);

		var actions = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, [ _('Fan actions') ]),
			E('p', { 'class': 'cbi-map-descr' }, [
				_('Only fixed whitelisted operations are available. Automatic mode needs /usr/bin/rockchip-fan.sh installed; manual modes are runtime-only and will be overwritten when the automatic daemon is active.')
			]),
			E('div', { 'class': 'cbi-section-actions' }, [
				E('button', { 'class': 'btn cbi-button-action', 'click': ui.createHandlerFn(this, 'runAction', 'fan-auto') }, [ _('Automatic (temperature control)') ]),
				E('button', { 'class': 'btn cbi-button-action', 'click': ui.createHandlerFn(this, 'runAction', 'fan-full') }, [ _('Full speed (100%)') ]),
				E('button', { 'class': 'btn cbi-button-action', 'click': ui.createHandlerFn(this, 'runAction', 'fan-off') }, [ _('Off') ])
			])
		]);

		return E([], [
			E('h2', {}, [ _('DoorNet1 Fan Control') ]),
			E('div', { 'class': 'cbi-map-descr' }, [
				_('Independent PWM fan control for DoorNet1 (塑料外壳带风扇版本). Reads local device state only; stores no credentials.')
			]),
			E('div', { 'class': 'cbi-section' }, fanTable),
			actions
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
