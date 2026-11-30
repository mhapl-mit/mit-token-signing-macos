/*
 * Safari: appended to content.js by host-safari/build.sh.
 *
 * Safari ends the background service worker of the extension 30 s after its last event, even
 * while it waits for the native host (the PIN dialog), and the reply is then lost. While a request
 * of the page is pending, the content script sends KEEPALIVE every 10 s, an event that keeps the
 * service worker running. background.js ignores it (patched by build.sh).
 */
(function () {
	let pending = 0;
	let timer = null;

	function stop() {
		clearInterval(timer);
		timer = null;
		pending = 0;
	}

	window.addEventListener("message", function (event) {
		if (event.source !== window || !event.data || event.data.src !== "page.js" || event.data.type === "DONE") {
			return;
		}
		pending++;
		if (!timer) {
			timer = setInterval(function () {
				try {
					chrome.runtime.sendMessage({type: "KEEPALIVE"});
				} catch (e) {
					stop();
				}
			}, 10000);
		}
	});

	// every request of the page gets one reply from background.js
	chrome.runtime.onMessage.addListener(function (message) {
		if (message && message.src === "background.js" && pending > 0 && --pending === 0) {
			stop();
		}
	});
})();
