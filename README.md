# Band11Face (Fase 1)

App iOS personale (SwiftUI, CoreBluetooth, Keychain) per comunicare direttamente con **Xiaomi Smart Band 11** senza server di terze parti, analytics o pubblicità.

## Stato attuale: **Fase 1**
- Scoperta dispositivi BLE (include dispositivi `FE95` già connessi a iOS tramite `retrieveConnectedPeripherals`).
- Modalità **Ispeziona GATT** (funziona anche **senza Auth Key**) per leggere tutti i servizi e caratteristiche UUID esposti dal Band 11.
- Protocollo Xiaomi Vela BLE V2 (framing L1/SAR, canale L2, cifratura AES-128-CTR e AUTH_CONFIRM AES-128-CCM).
- Salvataggio esclusivo della **Auth Key** nel **Keychain iOS** (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, nessun `kSecAttrAccessGroup` personalizzato per compatibilità con Apple ID gratuito).
- Lettura di **modello**, **firmware**, **seriale** e **batteria**.
- **Nessun** comando firmware/OTA (`PREPARE_OTA` / `MassDataType.Firmware` assenti di proposito).
- Le Fasi 2 (upload watchface) e 3 (editor/compilatore) verranno aggiunte solo dopo aver verificato la Fase 1 sul dispositivo reale.

## Riferimenti open source (clean-room)
- Gadgetbridge (`codeberg.org/Freeyourgadget/Gadgetbridge`, AGPL-3.0-or-later)
- Facet (`github.com/Aem2512/Facet`, GPL-3.0 / `link` AGPL-3.0-or-later)
- AstroBox-NG (`github.com/AstralSightStudios/AstroBox-NG`, AGPL-3.0 con clausola di attribuzione)
- vela-band-facekit (`github.com/aadct/vela-band-facekit`, MIT)

Nessun codice o grafica di app chiuse è stato decompilato o copiato.

---

## 1. Compilare senza Mac (GitHub Actions)

1. Crea un repository **privato** su GitHub (es. `Band11Face`).
2. Carica questa cartella sul branch `main`:
   ```bash
   git add .
   git commit -m "feat: implement Band11Face phase 1 (BLE V2, Keychain auth, battery)"
   git branch -M main
   git remote add origin https://github.com/<tuo-utente>/Band11Face.git
   git push -u origin main
   ```
3. Apri la tab **Actions** su GitHub: il workflow **Build iOS (unsigned IPA)** esegue su `macos-15`:
   - `swift test --package-path BandKit` (test unitari crittografia, L1/L2, protobuf e mock Band 11)
   - `xcodegen generate`
   - `xcodebuild` (Release, `iphoneos`, non firmato)
   - pubblica l'artifact **`Band11Face-unsigned-ipa`** contenente `Band11Face-unsigned.ipa`.

## 2. Installare su iPhone da Windows

1. Scarica ed estrai `Band11Face-unsigned.ipa` dall'artifact di GitHub Actions.
2. Usa **Sideloadly** oppure **SideStore** sul PC Windows con il tuo Apple ID gratuito:
   - Collega l'iPhone via USB, carica `Band11Face-unsigned.ipa`, inserisci il tuo Apple ID e firma/installa.
   - Su iPhone: **Impostazioni → Generali → VPN e gestione dispositivi**, autorizza il profilo sviluppatore.
   - Con Apple ID gratuito l'app va rinnovata ogni 7 giorni (con **SideStore** il rinnovo successivo avviene direttamente da iPhone via Wi-Fi).

## 3. Ottenere la tua Auth Key (in locale, senza condividerla)

La Auth Key da 16 byte (32 cifre hex) si recupera sul tuo PC Windows usando lo strumento open source **huami-token** (MIT): `https://codeberg.org/argrento/huami-token`.

1. Installa Python 3.10+ e segui il README di `huami-token`.
2. Esegui in locale (con il tuo account Xiaomi già abbinato in Mi Fitness):
   ```powershell
   huami-token --method xiaomi --email <tua-email> --password <tua-password> --bt_keys
   ```
3. Copia la stringa `Key` (32 cifre hex, con o senza `0x`) e incollala **direttamente nell'app Band11Face su iPhone** dentro **Auth Key (solo Keychain iOS)**.
   - Non scriverla mai in chat, in file nel repository, su git o in screenshot.

## 4. Checklist test Fase 1 sul Band 11 reale

1. **Chiudi forzatamente Mi Fitness** (swipe-up dal multitasking iOS).
2. Apri **Band11Face**, consenti l'uso del Bluetooth e premi **Cerca dispositivi**.
3. **Prima prova senza Auth Key**: tocca **Ispeziona GATT** sul tuo Smart Band 11 (lo trovi sotto *Gia' connessi a iOS (FE95)* oppure *Scansione BLE*).
   - Controlla nella sezione **Diagnostica GATT e Log** se compaiono il servizio `FE95` e le caratteristiche `005E`, `005F` (ed eventualmente `0050`).
   - Se vuoi condividere il risultato per il debug, usa **Copia report diagnostico** (non contiene mai la chiave).
4. **Seconda prova con Auth Key**: salva la Auth Key nel Keychain e premi **Connetti e Autentica**.
   - Se iOS mostra un popup di abbinamento Bluetooth, accettalo.
   - Verifica che compaiano **modello**, **firmware**, **seriale** e **batteria %** e prova **Aggiorna batteria**.
   - Se `AUTH_VERIFY` viene rifiutato con `companion=iOS`, prova il selettore **Tipo companion → Android** in Diagnostica e riprova.
