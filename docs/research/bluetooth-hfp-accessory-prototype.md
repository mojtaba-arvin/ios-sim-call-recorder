# Bluetooth HFP accessory prototype — Issue #3

**Status:** development-platform candidate selected from primary implementation documentation; no board has been purchased and no physical iPhone call has been tested.  
**Decision:** use an original ESP32-DevKitC-class ESP32 (Bluetooth Classic/BR/EDR) as the first HFP Hands-Free Unit (HFU) prototype. Do not substitute ESP32-S3 based on family-name similarity; confirm the exact module's Classic Bluetooth support before procurement.

## Why this is a credible prototype

The project must not rely on an iOS application reading Phone.app audio. Instead, the accessory itself becomes the Bluetooth HFP endpoint selected by iOS for call audio.

Espressif documents an HFP Client API for an accessory acting as the Hands-Free Client and connecting to a smartphone Audio Gateway. The API exposes an incoming audio callback when Voice over HCI is enabled, and an audio-send API for application-provided uplink audio. This gives a concrete implementation surface for the two directions:

- **Downlink (remote party → accessory):** receive the phone's HFP SCO/eSCO audio payload through the HFP Client incoming-audio callback.
- **Uplink (local participant → phone):** capture the accessory microphone through an ADC/I2S input and submit audio frames through the HFP Client audio-send API.

The Espressif HFP HCI Audio I2S example independently demonstrates the same bidirectional signal path: SCO RX to I2S playback and I2S microphone capture to SCO TX. Its reference codec pairing is PCM5102A DAC plus PCM1808 ADC. The example is a bridge, not a recorder; recording both streams to durable storage is project work still to implement.

## Selected development platform

| Component | First-prototype choice | Reason / constraint |
|---|---|---|
| Bluetooth controller + MCU | Original ESP32 DevKitC with a verified Classic Bluetooth-capable module | Espressif's HFP Hands-Free Client example explicitly lists ESP32-DevKitC-class boards. HFP requires Bluetooth Classic; do not select an ESP32-S3-only board. |
| HFP stack | ESP-IDF Bluedroid HFP Client (HFU role) | Official HFP Client API, connection/audio state events, incoming Voice-over-HCI callback and audio-send API. |
| Audio datapath | HCI / Voice over HCI | Required for application-level access to received SCO audio. The PCM datapath routes audio to controller GPIOs rather than the application callback. |
| Microphone path | I2S ADC such as PCM1808, following the Espressif reference bridge | Captures the local speaker's voice for the HFP uplink and a separate local recording track. |
| Playback monitor | Optional I2S DAC such as PCM5102A | Useful for bench verification; not required for recording the two tracks. |
| Storage | microSD over SPI/SDMMC, with a bounded writer queue | Keeps the prototype self-contained; never stream test audio to a public service. |

The initial firmware should start from Espressif's `bluetooth/bluedroid/classic_bt/hfp_hf` example, configure the HFP SCO datapath as HCI/vHCI, and register the HFP client audio-data callback. Use the Espressif HFP HCI Audio I2S example as a wiring and codec reference, not as evidence that recording or iPhone interoperability already works.

## Recording architecture

1. Pair the prototype with the iPhone as an HFP hands-free accessory and confirm the iPhone actually routes a test call to it.
2. On HFP audio-connected events, start a new recording session only after a deliberate local record action and the required participant notice/consent.
3. Copy incoming SCO/HCI frames out of the callback promptly into a bounded queue; do not perform SD writes, blocking locks or expensive encoding in the Bluetooth callback.
4. Capture microphone PCM frames independently from I2S. Preserve the two sources as distinct tracks:
   - Track 1: accessory microphone / local participant / HFP uplink.
   - Track 2: received HFP audio / remote participant / HFP downlink.
5. Record codec, negotiated sample rate, frame counters, timestamps, dropped-frame counts and disconnect/route events in a metadata sidecar. Do not infer sample rate from a marketing label; use the negotiated HFP audio state.
6. Finalize WAV headers atomically after the writer drains. On power loss, leave a recognizable incomplete artifact rather than claiming success.
7. Import the completed artifact through the existing user-mediated iOS file importer. Do not add a background upload or native Phone.app interception.

Espressif's example documents CVSD at 8 kHz narrowband and mSBC at 16 kHz wideband. Preserve the negotiated codec and rate. Do not upsample and market the result as higher fidelity.

## First proof sequence

The first hardware experiment is deliberately small. It is not a carrier/device compatibility claim.

1. Bench-test HFP pairing and service-level connection between the ESP32 and a second known HFP Audio Gateway.
2. Verify Voice-over-HCI downlink callback payloads and HFP uplink submission with synthetic phrases before adding storage.
3. Add the separate PCM writer and generate two tracks from a controlled loopback test; verify timestamps, frame counts, channel mapping and truncation handling.
4. Pair with a physical iPhone. Confirm the iPhone exposes the accessory as a call-audio route and that an incoming and an outgoing cellular call both route through it.
5. Use two consenting participants and alternating synthetic phrases. Have the local participant speak only during one interval and the remote participant only during another. Confirm each phrase appears in the expected track, then repeat with overlapping speech.
6. Repeat at least three independent incoming and three outgoing calls on the exact same iPhone/iOS/carrier tuple. Retain failures and record negotiated codec, sample rate, route transitions, reconnects, clipping, gaps, intelligibility and battery/thermal behavior.
7. Test HFP disconnection, incoming second call, hold/resume, route switching and unexpected power loss. A failed or partial file must never be shown as a complete recording.

## Consent, privacy and product boundaries

- This is an external accessory that receives audio only when the iPhone routes a call to it; it does not grant the iOS app access to Phone.app audio.
- The prototype must have an unmistakable recording indicator and an explicit user start/stop control. Do not implement silent recording. Obtain jurisdiction-specific legal review of the exact disclosure and consent flow before any real participant test.
- Use test numbers, synthetic phrases and consenting participants only. Keep raw audio, phone numbers and device identifiers out of public CI and GitHub artifacts.
- Store only local test recordings during feasibility work. Define deletion and secure-transfer behavior before collecting any non-synthetic audio.
- HFP supports a hands-free call-audio connection; it does not guarantee that a specific iPhone, carrier, iOS build or call state will expose a usable two-way route. Physical iPhone acceptance remains mandatory.
- This accessory path is separate from carrier conference merge (#18), non-HFP/wired/acoustic accessories (#20), and the app-owned Twilio Conference (#121).

## Open technical risks

- Confirm the exact original ESP32 module and ESP-IDF version's HFP HFU support, memory headroom and Bluetooth qualification status before buying a batch.
- Verify that the iPhone accepts the prototype as a normal HFP headset and does not change call routing unexpectedly.
- Verify the Voice-over-HCI callback payload format for both CVSD and mSBC, frame-loss behavior and codec negotiation with current iOS.
- Validate whether the ESP-IDF HFP audio callback and the microphone transmit API can be used concurrently at the required frame cadence without starving Bluetooth tasks.
- Add a robust recording file format, monotonic timing, dropped-frame accounting, watchdog recovery, storage-full behavior and encryption-at-rest before any non-synthetic use.
- Evaluate Bluetooth qualification, radio certification, accessory program and manufacturing requirements only after the feasibility prototype passes.

## Primary references

- Espressif ESP-IDF HFP Client API: https://docs.espressif.com/projects/esp-idf/en/stable/esp32/api-reference/bluetooth/esp_hf_client.html
- Espressif ESP-IDF Hands-Free Client example (lists ESP32-DevKitC-class boards and HCI/PCM datapaths): https://github.com/espressif/esp-idf/tree/master/examples/bluetooth/bluedroid/classic_bt/hfp_hf
- Espressif HFP HCI Audio I2S bridge example (SCO RX to I2S playback; I2S microphone capture to SCO TX; PCM5102A/PCM1808 reference): https://github.com/espressif/arduino-esp32/tree/master/libraries/ESP32/examples/HFP_HCI_Audio_I2S
- Bluetooth SIG Hands-Free Profile specification overview: https://www.bluetooth.com/specifications/specs/hands-free-profile/
- Existing project physical-device protocol: ../engineering/physical-device-test-protocol.md
- Existing project remote-device validation kit: ../validation/remote-device-validation-kit.md
