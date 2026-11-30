/*
 * Safari: placed before background.js by host-safari/build.sh.
 *
 * Safari has no stdin/stdout native host. browser.runtime.sendNativeMessage() goes to the app
 * extension of the container app, one message and one reply. A Chrome port is emulated here:
 * every message carries the port's session id, so one host process serves the whole port and
 * keeps the certificate chosen by CERT for SIGN.
 */
const SAFARI_APP_ID = "cz.mit.consulting.tokensigning.safari";

function safariSendNative(message) {
	if (typeof browser !== "undefined" && browser.runtime && browser.runtime.sendNativeMessage) {
		return browser.runtime.sendNativeMessage(SAFARI_APP_ID, message);
	}
	return new Promise(function (resolve, reject) {
		chrome.runtime.sendNativeMessage(SAFARI_APP_ID, message, function (response) {
			response ? resolve(response) : reject(chrome.runtime.lastError);
		});
	});
}

function safariConnectNative(name) {
	const session = crypto.randomUUID();
	const onMessage = [], onDisconnect = [];
	let closed = false;
	function close() {
		if (!closed) {
			closed = true;
			onDisconnect.forEach(function (l) { l(); });
		}
	}
	return {
		postMessage: function (message) {
			if (closed) {
				return;
			}
			// background.js stops the host with an empty message
			const stop = Object.keys(message).length === 0;
			safariSendNative({session: session, message: message}).then(function (response) {
				if (response.error) {
					console.log("SAFARI " + session + ": " + response.error);
				}
				onMessage.forEach(function (l) { l(response.message); });
				if (stop || response.error) {
					close();
				}
			}, function (error) {
				console.log("SAFARI ERROR " + session + ": " + error);
				onMessage.forEach(function (l) { l(null); });
				close();
			});
		},
		disconnect: close,
		onMessage: {addListener: function (l) { onMessage.push(l); }},
		onDisconnect: {addListener: function (l) { onDisconnect.push(l); }}
	};
}
