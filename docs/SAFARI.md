# Safari: ověření (spike) 30. 11. 2026

Cíl: zjistit, zda jde v Safari na macOS podepisovat kartou se stejným programem pro podpis
jako v Chrome a Edge, a kterou cestou.

Prostředí: MacBook Pro 2017 (Intel), macOS 13.7.8, Safari 18.6, karta ProID+Q, program
pro podpis 1.2.0.26 (instalace z průvodce). Kód v `host-safari/`, sestavení
`sh host-safari/build.sh` jen s Command Line Tools, aplikace podepsaná lokálně (ad hoc),
v Safari zapnuté *Vývoj → Povolit nepodepsaná rozšíření*.

## Jak to funguje

Safari nespouští program přes stdin/stdout jako Chrome. Rozšíření musí být v aplikaci pro macOS
a `browser.runtime.sendNativeMessage()` doručí zprávu do její pomocné části (app extension),
která vždy běží v sandboxu.

```
stránka ERMS ─ page.js / content.js ─ background.js (rozšíření, stejný kód jako pro Chrome)
   │ sendNativeMessage({session, message})
   ▼
TokenSigningExtension.appex (sandbox) ── XPC ──► token-signing-bridge (launchd agent, mimo sandbox)
                                                     │ stdin/stdout, 4 B délka + JSON
                                                     ▼
                                            chrome-token-signing (stávající host 1.2.0.26)
```

- Chrome port (jeden proces hosta na záložku) se emuluje v `host-safari/safari-native.js`:
  každá zpráva nese ID relace, bridge pro relaci drží jeden proces hosta, takže SIGN použije
  certifikát vybraný v CERT. Ostatní kód rozšíření se nemění.
- API pro stránku (`TokenSigning`, `getCertificate`, `sign`, `signBatch`) je stejné.

## Výsledky

| Varianta | Výsledek |
|---|---|
| A: host spuštěný přímo z app extension (v sandboxu) | VERSION OK, CERT `driver_error`. Sandbox zakáže ovladačům číst konfiguraci: `/etc/eToken.conf`, `/etc/eToken.policy.conf` (SafeNet), `/usr/local/etc/crplus/proidproxy.cfg` (ProID). Šlo by obcházet výjimkami pro jednotlivé soubory, pro každého výrobce jinými, proto ne. |
| B: přes bridge agenta mimo sandbox | **Funguje celé:** VERSION, CERT (výběr certifikátu 12 s), SIGN (PIN 26 s), SIGN_BATCH (29 s), vše `ok`, jeden proces hosta pro celou relaci. Dialogy hosta se ukazují normálně. |

- Safari spojení během čekání na PIN neukončilo (nejdelší požadavek 29 s). Delší čekání
  (minuty) zatím neověřeno.
- Testovací stránka Safari odmítá podle User-Agent (`unsupported_browser`), pro test se
  použilo *Vývoj → User Agent → Google Chrome*.
- Rozšíření nemá ikonu na liště, takže si samo neřekne o přístup ke stránkám. Uživatel ho musí
  povolit v Safari → Nastavení → Rozšíření → Upravit webové stránky.

## Produkční řešení (rozpracováno)

- `.pkg` pro macOS obsahuje i Safari: `/Applications/MIT Token Signing.app` (aplikace s rozšířením),
  `token-signing-bridge` vedle hosta a `/Library/LaunchAgents/cz.mit.consulting.tokensigning.bridge.plist`
  (pro všechny uživatele, spouští ho launchd na vyžádání). `postinstall` ho načte přihlášenému
  uživateli. Sestavuje `host-safari/build.sh`, volaný z `host-osx/Makefile`.
- Varianta A (host v sandboxu) z kódu odstraněna, app extension jen přeposílá do bridge.
- Bridge přijme jen naši app extension podepsanou Developer ID (Team 6XLXADSD3Q), na macOS 13+
  přes `setCodeSigningRequirement`, na 11–12 kontrolou podpisu podle pid. Hosta bez zpráv
  ukončí po 15 minutách, sám skončí po 10 minutách bez relací.
- Rozšíření pro Safari má tlačítko na liště (`action`), přes něj Safari nabídne povolení stránky.
- Codemagic podepisuje a notarizuje i části pro Safari a kontroluje jejich podpis.

## Co zbývá

1. Ověřit podepsaný balíček z Codemagic: rozšíření bez „Povolit nepodepsaná rozšíření“,
   kontrolu podpisu volajícího, instalaci a aktualizaci.
2. Průvodce a test: Safari na macOS mezi podporované prohlížeče, krok „zapněte rozšíření
   a povolte web“, `token-signing-check.js` bez blokace Safari.
3. Ověřit s eTokenem (SafeNet), na Apple Silicon a delší čekání na PIN.
