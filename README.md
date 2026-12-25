# Band11Face (Fase 3)

App iOS personale (SwiftUI, CoreBluetooth, Keychain, CoreGraphics) per creare e installare watchface direttamente su **Xiaomi Smart Band 11** senza server di terze parti, analytics o pubblicità.

## Stato verificato sul dispositivo reale
- **Fase 1 — COMPLETATA** su Xiaomi Smart Band 11 (`M2616B1`, firmware `4.200.086`, batteria `91%`):
  - Scoperta dispositivi BLE (`FE95`, `0050`, `005E`, `005F`) anche quando già connessi a iOS.
  - Sessione L1 BLE V2 (`maxWriteLength=512`, finestra negoziata `win=3`, `mps=32768`).
  - Autenticazione mutua con Auth Key salvata esclusivamente nel Keychain iOS (`companion=iOS`).
  - Lettura cifrata AES-128-CTR di modello, firmware, seriale e batteria.
- **Fase 2 — COMPLETATA** su Xiaomi Smart Band 11 reale:
  - Installata watchface `.bin` (`id=167210103`, `1.107.520 B`) via `PREPARE_INSTALL_WATCH_FACE` (`4,4`) + `MASS PREPARE` (`22,0`, **solo `data_type = 16`**) + ripresa automatica (`resume=85910`, `slice=6144`) + esito `code=3 (Installata e gia' attivata)`.
  - Lista quadranti sul Band aggiornata (`8 -> 9` elementi).
  - **Migliorie incluse in Fase 3**: timeout L1 dinamico durante l'upload MASS (rispetta `sendTimeoutMs` negoziato, 10–15s) per evitare timeout prematuri su flash; soppressa la notifica di disconnessione spuria durante la riconnessione allo stesso dispositivo.
  - **Nessun** comando firmware/OTA (`PREPARE_OTA` / `MassDataType.Firmware` assenti intenzionalmente).
- **Fase 3 — IN TEST**:
  - Compilatore nativo pure-Swift in `BandKit/Sources/BandKit/Compiler/` per il container Xiaomi `5A A5 34 12` (header schermo esteso da 160 B `0x16 = 1`, compressione BGRA RLE4 `0x5AA521E0`, deduplicazione immagini/liste) basato su `Aem2512/Facet`.
  - Rasterizzatore CoreGraphics (`scale = 1.0`, pixel esatti `212×520`, capsule `R = 106 px`) e widget con codici sorgente verificati: ora (`0A11`/`0911`, `1211`/`1111`), data (`1A12`/`1912`, `1212`/`1112`), giorno settimana IT (`2012`), passi (`0821`), batteria (`0841` con `%`).
  - Editor SwiftUI con anteprima live `212×520`, guida bordi capsule, preset rapidi, sfondo colore/gradiente/foto (`PhotosPicker`), posizione/dimensione/colore elementi, installazione diretta sul Band ed esportazione `.bin`.

## Riferimenti open source (clean-room)
- Gadgetbridge (`codeberg.org/Freeyourgadget/Gadgetbridge`, AGPL-3.0-or-later)
- Facet (`github.com/Aem2512/Facet`, GPL-3.0 / `link` AGPL-3.0-or-later)
- AstroBox-NG (`github.com/AstralSightStudios/AstroBox-NG`, AGPL-3.0 con clausola di attribuzione)
- vela-band-facekit (`github.com/aadct/vela-band-facekit`, MIT)

Nessun codice o grafica di app chiuse è stato decompilato o copiato.

---

## Come testare la Fase 3 sul Band 11 reale

1. Aspetta che la workflow GitHub Actions **Build iOS (unsigned IPA)** diventi verde (include `swift test` per tutti i test `BandKit` + compilazione `.ipa`).
2. Scarica **`Band11Face-unsigned-ipa`** e installa la nuova `.ipa` su iPhone con Sideloadly/SideStore (la Auth Key nel Keychain rimane salvata).
3. Chiudi forzatamente **Mi Fitness** (swipe-up).
4. Apri **Band11Face**:
   - Tocca **Cerca dispositivi** → **Connetti e Autentica**.
   - Tocca **Crea watchface personalizzata (212×520)**.
   - Personalizza sfondo (colore, gradiente o foto), ora, data/giorno, passi e batteria e controlla l'anteprima capsule.
   - Tocca **Genera e Installa sul Band** e attendi la verifica finale sul Band (puoi anche usare **Prepara file .bin** → **Condividi / Salva .bin** per ispezionare il file).
5. In caso di anomalie grafiche o errori, tocca **Copia report diagnostico** e descrivi cosa vedi sul display del Band 11.
