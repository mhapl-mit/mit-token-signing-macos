// Install guide: shows the state of every step from TokenSigningCheck.detect()
(function() {
    var OS_NAMES = {windows: "Windows", macos: "macOS", linux: "Linux"};
    var BROWSER_NAMES = {chrome: "Google Chrome", edge: "Microsoft Edge", firefox: "Firefox", safari: "Safari", opera: "Opera"};

    function step(id, cls, text) {
        var el = document.getElementById(id);
        el.classList.remove("ok", "missing", "update", "next");
        if (cls) {
            el.classList.add(cls);
        }
        el.querySelector(".state").textContent = text;
    }

    function latestVersion() {
        return fetch("version.json", {cache: "no-store"}).then(function(r) {
            return r.ok ? r.json() : {};
        }).then(function(json) {
            return json.version || null;
        }, function() {
            return null;
        });
    }

    function check() {
        ["browser", "extension", "host"].forEach(function(id) {
            step(id, null, "Zjišťuji…");
        });
        document.getElementById("done").style.display = "none";
        document.getElementById("versions").textContent = "";
        latestVersion().then(function(latest) {
            return TokenSigningCheck.detect({latestVersion: latest}).then(function(s) {
                show(s, latest);
            });
        });
    }

    function show(s, latest) {
        var browser = BROWSER_NAMES[s.browser] || "tento prohlížeč";
        if (s.status === "unsupported_os") {
            step("browser", "missing", "Tento systém není podporován, podepisovat lze na Windows, macOS a Linuxu.");
            step("extension", null, "Nejdřív je potřeba krok 1.");
            step("host", null, "Nejdřív je potřeba krok 1.");
            return;
        }
        if (s.status === "unsupported_browser") {
            step("browser", "missing", browser + " není podporován.");
            step("extension", null, "Nejdřív je potřeba krok 1.");
            step("host", null, "Nejdřív je potřeba krok 1.");
            return;
        }
        step("browser", "ok", browser + " na " + OS_NAMES[s.os] + " je v pořádku.");
        var safari = s.browser === "safari";
        if (safari) {
            // In Safari the extension comes with the program: program is step 2, extension step 3
            var host = document.getElementById("host"), extension = document.getElementById("extension");
            host.parentNode.insertBefore(host, extension);
            host.querySelector(".mark").textContent = "2";
            extension.querySelector(".mark").textContent = "3";
        }
        document.getElementById("store").href = s.store;
        document.getElementById("how-store").hidden = safari;
        document.getElementById("how-safari").hidden = !safari;
        document.getElementById("how-edge").hidden = s.browser !== "edge";

        var download = document.getElementById("download");
        download.href = s.download;
        download.setAttribute("download", "");
        download.textContent = "Stáhnout program pro " + OS_NAMES[s.os] + (latest ? " (verze " + latest + ")" : "");
        ["windows", "macos", "linux"].forEach(function(os) {
            document.getElementById("how-" + os).hidden = os !== s.os;
        });

        if (s.status === "no_extension") {
            if (safari) {
                // In Safari the extension comes with the program, so step 3 goes first
                // Without the extension the page cannot tell whether the program is installed
                step("host", "next", "Pokud program ještě nemáte, stáhněte ho a nainstalujte. "
                    + "Pokud ho už máte, pokračujte krokem 3.");
                step("extension", "missing", "Rozšíření není zapnuté nebo nemá povolenou tuto stránku.");
            } else {
                step("extension", "missing", "Rozšíření v prohlížeči chybí.");
                step("host", null, "Ověří se po instalaci rozšíření.");
            }
            return;
        }
        // Without the host the extension cannot report its version
        var installed = "Rozšíření je nainstalované" + (s.extensionVersion ? " (verze " + s.extensionVersion + ")." : ".");
        if (s.updates.indexOf("extension") < 0) {
            step("extension", "ok", installed);
        } else if (safari) {
            step("extension", "ok", installed + " Novější verzi přinese aktualizace programu.");
        } else if (s.browser === "edge") {
            // The add-on in the Edge store is not updated, the current version is in the Chrome Web Store
            step("extension", "update", installed + " Nainstalujte novou verzi z Internetového obchodu Chrome a starou odeberte.");
        } else {
            step("extension", "ok", installed + " Novější verzi prohlížeč nainstaluje sám.");
        }
        if (s.status === "no_host") {
            step("host", "missing", "Program v počítači chybí.");
            return;
        }
        var doneText = document.getElementById("done-text");
        if (s.updates.indexOf("host") >= 0) {
            step("host", "update", "Program je nainstalovaný ve verzi " + s.hostVersion
                + ", nainstalujte novější verzi " + latest + ". Podepisovat lze i se stávající.");
            doneText.textContent = "Podepisovat lze i se stávající verzí programu.";
        } else {
            step("host", "ok", "Program je nainstalovaný (verze " + s.hostVersion + ").");
            doneText.textContent = "Vše potřebné je nainstalované.";
        }
        // With the host answering, the signing test checks the card driver and the card
        document.getElementById("done").style.display = "block";
        document.getElementById("versions").textContent = "Rozšíření " + s.extensionVersion + " · program " + s.hostVersion;
    }

    // Reload, not only check(): a newly installed or allowed extension (Chrome, Edge, Safari) injects
    // its script only into pages loaded after that, a plain re-check would still find no extension
    document.getElementById("again").onclick = function() {
        location.reload();
    };
    check();

    // Uninstall: only the instructions for this OS (all of them on another OS), the macOS script
    // from the same folder as this page (repos.mit-consulting.cz or the copy served by ERMS).
    // After check(): a page from an older guide (cached) has no uninstall part
    (function() {
        if (!document.getElementById("uninstall")) {
            return;
        }
        var os = TokenSigningCheck.platform().os;
        if (OS_NAMES[os]) {
            ["windows", "macos", "linux"].forEach(function(o) {
                document.getElementById("uninstall-" + o).hidden = o !== os;
            });
        }
        var command = document.getElementById("uninstall-command");
        command.textContent = "curl -fsSL " + new URL("uninstall.sh", location.href).href + " | sh";
        document.getElementById("uninstall-copy").onclick = function() {
            var button = this;
            navigator.clipboard.writeText(command.textContent).then(function() {
                button.textContent = "Zkopírováno";
            });
        };
    })();
})();
