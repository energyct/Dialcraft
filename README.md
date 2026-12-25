# Band11Face v1.2.0

Studio iOS personale (SwiftUI, CoreBluetooth, Keychain, CoreGraphics) per progettare, salvare e installare quadranti su **Xiaomi Smart Band 11** (`212×520`, capsule `R = 106 px`) — **100% locale, zero server esterni, zero analytics, zero pubblicità**.

## Funzionalità principali
- **Dashboard Home iniziale**:
  - Card hero con stato live del Band, batteria, modello/firmware, miniatura del quadrante e azione rapida contestuale.
  - Azioni rapide 2×2 (`Crea quadrante`, `Importa .bin`, `I miei design`, `Il mio Band`).
  - Sezione dedicata per caricare e installare direttamente file `.bin` / `.face` già esistenti con avanzamento live.
  - Carosello dei design salvati (Modifica / Installa in un tocco), modelli in evidenza, statistiche e consigli d'uso.
- **Editor professionale (`212×520` esatto)**:
  - Anteprima live con cornice metallica capsule, toggle **Normale / Always-On**, guida bordi opzionale e barra azioni inferiore fissa (`.ultraThinMaterial`).
  - **6 modelli rapidi con miniatura live**: Ocean Digital, Minimal OLED, Fitness Pro, Classic Analog, Meteo & Salute, Photo Clean.
  - **Sfondo**: colore solido, gradiente (verticale, diagonale, radiale), oppure foto dalla libreria (`PhotosPicker`) con zoom, spostamento verticale, sfocatura e oscuramento.
  - **Orologio e Secondi completi**: digitale in riga (`HH:MM` / `HH:MM:SS` compatti o estesi con auto-adattamento), impilato (`HH / MM` o `HH / MM / SS`), **analogico** (quadrante + lancette ore/minuti/secondi `.hand` `0x30`), o **ibrido**; secondi con **colore dedicato** e scelta tra **scatti (1s)** o **movimento fluido** (`30 ms`); 5 font × 5 spessori, 12h/24h con AM/PM, separatore personalizzabile anche lampeggiante (`.animation`), colore minuti separato, ombra per leggibilità.
  - **Data & testo**: 6 formati (incluso nome giorno, mese e anno), italiano e inglese, etichetta personalizzata.
  - **4 slot widget personalizzabili** (griglia 2×2, centrato o compatto): Passi, Battito cardiaco, Batteria, Calorie, SpO2, Stress, Sonno, Ore in piedi, Temperatura e Meteo (`3031`), visualizzabili come numero con icona, **anello di progresso** o **barra di progresso**.
  - **Always-On Display (OLED)**: doppia schermata nativa (`"norm"` + `"night"`) su sfondo nero puro con luminosità regolabile.
  - **Icone di stato**: avviso Bluetooth scollegato (`2041`), Non Disturbare (`1841`), blocco schermo (`3041`).
  - **Libreria locale design**: salva, riapri o elimina i tuoi template (foto ridotte a `212×520` JPEG senza EXIF/GPS, escluse da backup iCloud).
  - **Esportazione `.bin`** locale tramite `ShareLink` e importazione di file `.bin`/`.face` esterni.
- **Gestione Band 11 verificata su hardware reale (`M2616B1`, firmware `4.200.086`)**:
  - Fase 1 (connessione BLE V2 `FE95`/`005E`/`005F`, autenticazione mutua, batteria), Fase 2 (installazione MASS `data_type = 16` con resume e attivazione automatica) e Fase 3 (editor + compilatore `5A A5 34 12`) **confermate sul dispositivo reale**.
- **Design & Privacy pronti per App Store**:
  - Icona app dedicata `1024×1024` RGB (senza canale alpha), `PrivacyInfo.xcprivacy` (zero tracking, zero dati raccolti), `LSApplicationCategoryType`, `arm64`, onboarding guidato a 3 schermate e UI a schede (`Crea`, `Il mio Band`, `Impostazioni`).

## Garanzie di sicurezza
- **Auth Key solo nel Keychain iOS** (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, nessun `kSecAttrAccessGroup` personalizzato). Mai in codice, `UserDefaults`, log, report o git.
- **Nessun comando firmware/OTA**: `MassDataType` contiene intenzionalmente solo `watchface = 16`.
- **Report diagnostico sanitizzato**: non include mai Auth Key né seriale del dispositivo.
- **Esportazione/crittografia (App Store)**: usa solo API di crittografia standard Apple per il canale Bluetooth locale con il wearable personale.

## Riferimenti open source (clean-room)
- Gadgetbridge (`codeberg.org/Freeyourgadget/Gadgetbridge`, AGPL-3.0-or-later)
- Facet (`github.com/Aem2512/Facet`, GPL-3.0 / `link` AGPL-3.0-or-later)
- AstroBox-NG (`github.com/AstralSightStudios/AstroBox-NG`, AGPL-3.0 con clausola di attribuzione)
- vela-band-facekit (`github.com/aadct/vela-band-facekit`, MIT)

Nessun codice o grafica di app chiuse è stato decompilato o copiato.
