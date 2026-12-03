'use strict';
'require view';
'require rpc';
'require uci';
'require ui';

var callStatus = rpc.declare({
	object: 'luci.doornet1',
	method: 'status',
	expect: {}
});

var callUciChanges = rpc.declare({
	object: 'uci',
	method: 'changes',
	expect: {}
});

var callAction = rpc.declare({
	object: 'luci.doornet1',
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

function formatUptime(seconds) {
	if (seconds == null || !isFinite(seconds) || seconds < 0)
		return '-';
	seconds = Math.floor(seconds);
	var d = Math.floor(seconds / 86400);
	var h = Math.floor(seconds % 86400 / 3600);
	var m = Math.floor(seconds % 3600 / 60);
	var s = seconds % 60;
	return d + 'd ' + h + 'h ' + m + 'm ' + s + 's';
}

return view.extend({
	load: function() {
		return L.resolveDefault(callStatus(), {});
	},

	applyChanges: function() {
		return uci.load('doornet1').then(function() {
			uci.set('doornet1', 'global', 'wifi_control', document.getElementById('doornet1-wifi-control').checked ? '1' : '0');
			uci.set('doornet1', 'global', 'fan_control', document.getElementById('doornet1-fan-control').checked ? '1' : '0');
			return callUciChanges();
		}).then(function(changes) {
			if (!changes || !changes.doornet1) {
				ui.addNotification(null, E('p', _('No pending DoorNet1 UCI changes')));
				return;
			}
			return uci.apply().then(function() {
				ui.addNotification(null, E('p', _('Applied DoorNet1 UCI changes')));
				return callStatus();
			}).then(function(status) {
				this.render(status || {});
			}.bind(this));
		}.bind(this)).catch(function(e) {
			ui.addNotification(null, E('p', e.message));
		});
	},

	runAction: function(name, confirmed) {
		if (confirmed === false)
			return;
		return callAction(name).then(function(res) {
			if (res && res.ok) {
				ui.addNotification(null, E('p', _('Action completed: %s').format(name)));
			} else {
				ui.addNotification(null, E('p', _('Action failed: %s').format(
					res && res.error ? res.error : (res && res.output ? res.output : name))));
			}
			return callStatus();
		}).then(function(status) {
			this.render(status || {});
		}.bind(this)).catch(function(e) {
			ui.addNotification(null, E('p', e.message));
		});
	},

	render: function(status) {
		var temp = status.temperature_c != null
			? status.temperature_c + ' °C'
			: '-';
		var fan = status.fan || {};
		var stats = status.stats || {};
		var wifi = status.wifi || {};
		var controls = status.controls || {};
		var services = status.services || {};

		var statusTable = table([
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th' }, [ _('Metric') ]),
				E('th', { 'class': 'th' }, [ _('Value') ])
			]),
			row(_('Temperature (thermal_zone0)'), temp),
			row(_('PWM fan duty'), fan.duty_percent != null ? fan.duty_percent + ' %' : '-'),
			row(_('PWM enable'), fan.enabled == null ? '-' : (fan.enabled ? _('on') : _('off'))),
			row(_('Boot count'), stats.boot_count),
			row(_('Cumulative uptime'), formatUptime(stats.live_seconds)),
			row(_('WiFi'), wifi.enabled ? _('enabled') : _('disabled')),
			row(_('WiFi SSID'), wifi.ssid)
		]);

		var actions = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, [ _('Quick actions') ]),
			E('p', { 'class': 'cbi-map-descr' }, [
				_('Only fixed, whitelisted operations are available. WiFi toggling persists in UCI; fan changes are runtime-only. UCI toggles in the UCI options section take effect after clicking Apply UCI changes.')
			]),
			E('div', { 'class': 'cbi-section-actions' }, [
				controls.wifi !== false ? E('button', {
					'class': 'btn cbi-button-action',
					'click': ui.createHandlerFn(this, 'runAction', wifi.enabled ? 'wifi-off' : 'wifi-on')
				}, [ wifi.enabled ? _('Disable WiFi') : _('Enable WiFi') ]) : '',
				controls.fan !== false ? E('button', {
					'class': 'btn cbi-button-action',
					'click': ui.createHandlerFn(this, 'runAction', 'fan-auto')
				}, [ _('Fan: automatic') ]) : '',
				controls.fan !== false ? E('button', {
					'class': 'btn cbi-button-action',
					'click': ui.createHandlerFn(this, 'runAction', 'fan-off')
				}, [ _('Fan: off') ]) : ''
			])
		]);

		var deps = table([
			row(_('Fan temperature daemon'), services.fan_daemon ? _('installed') : _('missing')),
			row(_('Boot statistics daemon'), services.stats_daemon ? _('installed') : _('missing')),
			row(_('Action helper'), services.action_helper ? _('installed') : _('missing')),
			row(_('UCI config'), '/etc/config/doornet1')
		]);

		return E([], [
			E('h2', {}, [ _('DoorNet1 Status and Quick Actions') ]),
			E('div', { 'class': 'cbi-map-descr' }, [
				_('This page reads local device state and runs a fixed set of safe operations. It stores no credentials.')
			]),
			E('div', { 'class': 'cbi-section' }, statusTable),
			actions,
			E('h3', {}, [ _('Dependencies') ]),
			E('div', { 'class': 'cbi-section' }, deps),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, [ _('UCI options') ]),
				E('p', { 'class': 'cbi-map-descr' }, [
					_('Enable or disable quick actions. Changes are stored in /etc/config/doornet1.')
				]),
				E('div', { 'class': 'cbi-section-node' }, [
					E('button', {
						'class': 'btn cbi-button-action',
						'click': ui.createHandlerFn(this, 'applyChanges')
					}, [ _('Apply UCI changes') ]),
					E('label', {}, [
						E('input', { 'type': 'checkbox', 'id': 'doornet1-wifi-control', 'checked': controls.wifi !== false }),
						' ', _('WiFi control')
					]),
					E('br'),
					E('label', {}, [
						E('input', { 'type': 'checkbox', 'id': 'doornet1-fan-control', 'checked': controls.fan !== false }),
						' ', _('Fan control')
					])
				])
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});