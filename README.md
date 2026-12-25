# Band11Face (Fase 2)

App iOS personale (SwiftUI, CoreBluetooth, Keychain) per comunicare direttamente con **Xiaomi Smart Band 11** senza server di terze parti, analytics o pubblicità.

## Stato verificato sul dispositivo reale
- **Fase 1 — COMPLETATA** su Xiaomi Smart Band 11 (`M2616B1`, firmware `4.200.086`, batteria `91%`):
  - Scoperta dispositivi BLE (`FE95`, `0050`, `005E`, `005F`) anche quando già connessi a iOS.
  - Sessione L1 BLE V2 (`maxWriteLength=512`, finestra negoziata `win=3`, `mps=32768`).
  - Autenticazione mutua con Auth Key salvata esclusivamente nel Keychain iOS (`companion=iOS`).
  - Lettura cifrata AES-128-CTR di modello, firmware, seriale e batteria.
- **Fase 2 — IN TEST**:
  - Parser/validatore locale per file watchface `.bin` / `.face` (magic `5A A5 34 12`, ID numerico, versione, titolo, MD5, CRC-32 IEEE).
  - Coda di scrittura BLE serializzata con priorità ai frame di controllo (`ACK`/`NAK`).
  - Lettura lista quadranti (`type=4, id=0`), attivazione (`id=1`), rimozione (`id=2`).
  - Upload watchface tramite `PREPARE_INSTALL_WATCH_FACE` (`type=4, id=4`) + `MASS PREPARE` (`type=22, id=0`, **solo `data_type = 16`**) + trasferimento L2 `channel=2` con avanzamento live + attesa `REPORT_INSTALL_RESULT` (`type=4, id=5`) + attivazione automatica.
  - **Nessun** comando firmware/OTA (`PREPARE_OTA` / `MassDataType.Firmware` assenti intenzionalmente).
- **Fase 3**: editor semplice (sfondo, ora, data, passi, batteria, anteprima `212×520`) — partirà solo dopo la conferma della Fase 2 sul Band 11 reale.

## Riferimenti open source (clean-room)
- Gadgetbridge (`codeberg.org/Freeyourgadget/Gadgetbridge`, AGPL-3.0-or-later)
- Facet (`github.com/Aem2512/Facet`, GPL-3.0 / `link` AGPL-3.0-or-later)
- AstroBox-NG (`github.com/AstralSightStudios/AstroBox-NG`, AGPL-3.0 con clausola di attribuzione)
- vela-band-facekit (`github.com/aadct/vela-band-facekit`, MIT)

Nessun codice o grafica di app chiuse è stato decompilato o copiato.

---

## Come testare la Fase 2 sul Band 11 reale

1. Carica il nuovo commit su GitHub (`git push`) e aspetta che **Build iOS (unsigned IPA)** in **Actions** diventi verde.
2. Scarica l'artifact **`Band11Face-unsigned-ipa`** e installa la nuova `.ipa` su iPhone con Sideloadly/SideStore (la Auth Key nel Keychain resta salvata se usi lo stesso bundle ID).
3. Procura un file `.bin` o `.face` **già funzionante per Smart Band 11 (`212×520`)** e salvalo nell'app **File** di iPhone.
4. Chiudi forzatamente **Mi Fitness** (swipe-up).
5. Apri **Band11Face**:
   - Tocca **Cerca dispositivi** → **Connetti e Autentica**.
   - Controlla che compaia la sezione **Quadranti sul Band** con la lista dei quadranti installati.
   - Tocca **Scegli file watchface**, seleziona il `.bin`/`.face` e controlla ID, titolo, versione e dimensione.
   - Tocca **Installa sul Band** e attendi la barra di avanzamento fino alla verifica finale e attivazione.
6. In caso di errore (o per confermare la Fase 2), tocca **Copia report diagnostico** e condividi il report sanitizzato.
