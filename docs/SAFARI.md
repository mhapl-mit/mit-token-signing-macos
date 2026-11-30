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

## Produkční řešení (od 1.2.0.29)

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

## Ověření podepsaného balíčku 1.2.0.29 (30. 11. 2026)

Balíček z Codemagic (build 14), podepsaný Developer ID a notarizovaný, nainstalovaný dvojklikem
na MacBooku (macOS 13.7.8, Safari 18.6, ProID+Q), bez *Povolit nepodepsaná rozšíření*:
VERSION, CERT (12 s), SIGN (25 s), SIGN_BATCH (28 s) vše `ok`. Bridge spustil launchd po
instalaci sám, spojení od podepsané app extension prošlo kontrolou podpisu.

Po instalaci bylo nutné rozšíření v Safari povolit pro web (tlačítko na liště → *Vždy povolit
na tomto webu*), dřívější povolení nepodepsané verze Safari nepřevzal.

## Safari ukončí pozadí rozšíření po 30 s (30. 11. 2026)

Při čisté instalaci zadával uživatel PIN 75 s. Safari 30 s po poslední události ukončil service worker
rozšíření, i když čekal na odpověď z `sendNativeMessage()`; host podepsal (`SIGN ... 91.2 s: ok`),
odpověď ale neměl kdo předat a stránka zůstala viset. Testy do 30 s procházely.

Oprava (od 1.2.0.30): `host-safari/safari-keepalive.js` přidaný za `content.js` posílá, dokud stránka
čeká na odpověď, každých 10 s `KEEPALIVE`, událost, která service worker udrží; `background.js` ho
při sestavení dostane ignorovat. Rozšíření pro Chrome a Edge beze změny.

Ověřeno 30. 11. 2026 s 1.2.0.30 nainstalovanou přes 1.2.0.29 (aktualizace vyměnila bridge):
SIGN s PINem zadaným po 169 s `ok`, stránka odpověď dostala, pak SIGN_BATCH `ok`.

## Dialog pro PIN otevřený 30 minut (30. 11. 2026, 1.2.0.30, opraveno v 1.2.0.31)

Uživatel nechal dialog pro PIN otevřený asi 34 minut. Hlídač nečinnosti v bridge (hosta bez zpráv
ukončí po 15 minutách) nerozlišil hosta, který čeká na PIN: ukončil ho, bridge skončil a stránka
dostala `technical_error`. Oprava: host s rozpracovaným požadavkem se nikdy neukončí a bridge
neskončí, dokud nějaký požadavek čeká (jako v Chrome, kde dialog čeká, dokud ho uživatel nezavře).

## Co zbývá

1. Ověřit s eTokenem (SafeNet) a na Apple Silicon a aktualizaci z 1.2.0.29
   na další verzi (bridge se má vyměnit bez odhlášení).
