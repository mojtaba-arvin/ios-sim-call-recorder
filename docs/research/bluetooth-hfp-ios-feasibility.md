# Bluetooth HFP accessory feasibility for iOS — Issue #3

- Research date: 2026-12-13
- Status: documented architecture candidate; no physical accessory or iPhone acceptance
- Decision: use an ESP32 Classic Bluetooth target with Espressif ESP-IDF 6.0.2 Bluedroid HFP Hands-Free (HF) Client as the first firmware prototype platform.
- Evidence tier: primary Bluetooth SIG, Apple and Espressif documentation. Hardware signal capture remains unobserved.

## Executive decision

The app-only iOS route is not a viable way to capture a native Phone call's audio while Phone owns the active call audio session. Apple's AVAudioSession documentation says an app may play audio while another app hosts a call, but may not capture that call's microphone; record/playAndRecord activation is denied at the higher call priority. Enabling a Bluetooth HFP input route for the app's own audio session does not override this boundary.

A dedicated accessory is a distinct architecture. In the Bluetooth Hands-Free Profile, the iPhone acts as the Audio Gateway (AG), and the accessory acts as the Hands-Free unit (HF), which is the AG's remote audio input/output mechanism. The HFP audio connection carries voice in both directions. An accessory firmware implementation can therefore be designed to tap its own microphone uplink and the incoming AG-to-accessory audio path. Whether a particular iPhone, iOS build, accessory controller, codec and call topology deliver intelligible two-way audio is still a physical test, not a result established by the specification.

## Selected development platform

**Prototype baseline:** original ESP32 family target with Bluetooth Classic, Espressif ESP-IDF 6.0.2, Bluedroid HFP Client (HF role), and the Voice-over-HCI audio data path.

Why this platform:
- Espressif publishes an HFP Client API for the ESP32 target and an official `bluetooth/bluedroid/classic_bt/hfp_hf` example.
- For the first PCM-tap prototype, configure the HCI audio data path with Espressif's internal-codec callbacks: `esp_hf_client_register_data_callback(incoming, outgoing)`. The official HF example registers separate receive and transmit callbacks; the receive callback gets AG-to-HF audio and the transmit callback supplies HF-to-AG audio. This is preferable for two-track PCM capture to the external-codec callback, which exposes HCI synchronous payload buffers and requires explicit codec handling. The API also exposes negotiated audio state and frame sizing.
- Espressif's example documents CVSD and mSBC codec paths and the distinction between the PCM and Voice-over-HCI data paths.
- The original ESP32 target supports Bluetooth Classic HFP; do not substitute BLE-only ESP32 variants for this HFP prototype.
- A prototype board must expose an I2S-compatible microphone/audio codec path and enough nonvolatile or removable storage for a bounded local recording buffer. The exact board/codec combination is intentionally not selected until its pinout, codec driver, power and storage behavior are checked.

This is a software-platform selection, not a claim that a particular ESP32 board has been validated with iPhone. The first prototype should pin the ESP-IDF version and exact target board before firmware implementation.

## Signal-path model

```text
Remote participant
      |
Cellular network
      |
iPhone / Bluetooth Audio Gateway (AG)
      |
      | Bluetooth Classic HFP audio connection (eSCO/SCO)
      |
ESP32 accessory / Hands-Free unit (HF)
      |                                  |
AG -> HF received audio                  HF microphone -> AG transmitted audio
      |                                  |
registered HCI receive callback          I2S microphone / codec ADC
      |                                  |
remote/downlink PCM queue                 registered HCI transmit callback
      |                                  |
separate timestamped tracks -> local recording writer
      |
encrypted/controlled local file
      |
separate app data channel (e.g. BLE GATT) for user-initiated retrieval
      |
iOS companion app
```

The HFP audio connection and the app-to-accessory file-transfer channel are separate interfaces. The app must not assume that HFP audio frames are readable through CoreBluetooth or ExternalAccessory.

### Direction and attribution

- **AG → HF:** the incoming audio callback receives HFP synchronous-link payloads from the iPhone. This is the candidate remote/downlink signal.
- **HF → AG:** the accessory's own microphone is the uplink source. Tap it before HFP encoding/transmission and retain a separate timestamped track.
- Preserve the two directions separately. Do not mix them before verification; do not label them as speakers until a controlled test confirms their acoustic meaning.
- A carrier conference may deliver mixed or transformed audio to the iPhone's AG route. HFP does not create per-participant channels and cannot undo upstream mixing. Issue #18 remains the owner of native-SIM merge/provider topology acceptance.

## iOS integration boundary

- Apple's AVAudioSession `allowBluetoothHFP` option makes a paired HFP device available as an input route for the app's own `record` or `playAndRecord` audio session. Selecting an HFP input also routes output to the corresponding HFP device.
- This route option is not a way for a background/third-party app to attach to Phone.app's active call audio session. Apple's separate `setActive` documentation says the app cannot capture the microphone of a call hosted by another app and that record/playAndRecord activation fails with insufficient priority.
- The accessory firmware, not the iOS app, owns the HFP audio tap. The iOS app only receives a completed file through a separately designed, user-authorized data protocol.
- Apple's External Accessory framework is for communicating with MFi accessories and manufacturer-defined protocols. BLE GATT devices use CoreBluetooth; BLE connectivity alone does not expose the HFP audio stream.
- Do not make the app a CallKit participant merely to attempt native Phone audio access. CallKit remains for the app's own VoIP service.

## Protocol facts and constraints

- Bluetooth SIG HFP 1.10 (adopted 2025-12-15) defines the Audio Gateway as the device providing the audio gateway for input and output (typically a cellular phone) and the HF as its remote audio input/output mechanism.
- HFP establishes a service-level control connection and a separate synchronous audio connection. The presence of the control connection alone does not prove that the audio connection is active.
- HFP supports one audio connection per service-level connection at a time. Codec negotiation and actual audio-link establishment must be recorded for every run.
- Espressif's official HF example has two HCI data callbacks: an incoming callback for audio received from the AG and an outgoing callback that supplies audio sent from the HF to the AG. Use the internal-codec callback path for the first PCM capture experiment; do not confuse it with the external-codec callback, which exposes HCI synchronous payload buffers and requires codec-aware handling. Validate the actual sample format, rate and codec on the pinned build.
- The documented Espressif example supports CVSD and mSBC paths. Do not assume a codec, sample rate, bitrate, channel count, or quality level without recording the negotiated state.
- The HFP specification defines a voice link and call-control interoperability. It does not define an app-facing recording file API, a privacy-consent workflow, a durable recording format, or a method for an iOS app to download the accessory's local files.

## First prototype acceptance plan

The first hardware test must use a test SIM/number and consenting participants. It is not a production or carrier-compatibility claim.

1. Pair the ESP32 HF accessory with one named iPhone model/iOS build and establish the HFP service-level connection.
2. Place a normal cellular call and verify that the HFP audio connection becomes active. Record the negotiated codec, frame size, packet counters and route transitions.
3. Inject a distinct test phrase from the remote participant and a different phrase into the accessory microphone. Capture both directions independently at the accessory.
4. Verify intelligibility of each track independently at the beginning, middle and end; measure packet loss, bad frames, clipping, gaps, latency, echo, sample rate and drift.
5. Repeat after hold/resume, route transfer, Bluetooth disconnect/reconnect, incoming call interruption and phone lock/background transitions.
6. Verify recording starts only after explicit participant disclosure/consent, and that stopping/revocation prevents further capture.
7. Test local file integrity, power-loss recovery, storage exhaustion, encryption/access control and user-initiated retrieval through a separate app protocol.
8. Repeat at least three independent calls for the exact device/iOS/region/accessory firmware/codec tuple before calling it a positive candidate.

## Decision and non-claims

- **Selected for prototype:** ESP32 Classic Bluetooth + ESP-IDF 6.0.2 HFP HF Client, Voice-over-HCI path.
- **Not selected:** using an iOS app's AVAudioSession to capture the Phone app's active call; using CallKit as a native SIM audio tap; assuming BLE or MFi transports HFP call audio automatically.
- **Not proven:** a particular ESP32 board's iPhone interoperability, both-side intelligibility, supported carrier matrix, legal acceptability, production reliability, accessory certification or manufacturability.
- **Next gate:** choose an exact ESP32 development board and audio codec, implement the HFP HF example with a separate two-track capture buffer, then run the physical test matrix. Do not add a production app integration before the physical signal path passes.

## Primary sources reviewed 2026-12-13

- [Bluetooth SIG Hands-Free Profile v1.10](https://docs.bluetooth.com/download/hfp_v1-10_showing_changes_since_hfp_v1-9/) — roles, audio connection setup, transfer and codec negotiation.
- [Espressif ESP-IDF v6.0.2 HFP Client API](https://docs.espressif.com/projects/esp-idf/en/stable/esp32/api-reference/bluetooth/esp_hf_client.html) — Voice-over-HCI incoming audio callback and outgoing frame API.
- [Espressif HFP HF example (release/v6.0)](https://github.com/espressif/esp-idf/tree/release/v6.0/examples/bluetooth/bluedroid/classic_bt/hfp_hf) — internal-codec receive/transmit callbacks and CVSD/mSBC data-path configuration.
- [Espressif HFP Client API header (release/v6.0)](https://github.com/espressif/esp-idf/blob/release/v6.0/components/bt/host/bluedroid/api/include/api/esp_hf_client_api.h) — `esp_hf_client_register_data_callback` and related HFP client interfaces.
- [Apple AVAudioSession allowBluetoothHFP](https://developer.apple.com/documentation/avfaudio/avaudiosession/categoryoptions-swift.struct/allowbluetoothhfp) — HFP input routing for the app's own record/playAndRecord session.
- [Apple AVAudioSession setActive](https://developer.apple.com/documentation/avfaudio/avaudiosession/setactive%28_%3Aoptions%3A%29) — restriction on capturing microphone audio while another app hosts a call.
- [Apple External Accessory](https://developer.apple.com/documentation/externalaccessory) — MFi accessory communication boundary.
- [Apple QA1657](https://developer.apple.com/library/archive/qa/qa1657/_index.html) — ExternalAccessory Bluetooth support is limited to accessories designed for app communication under MFi; BLE devices use CoreBluetooth.

**Confidence:** HIGH that HFP provides a bidirectional voice transport and that Espressif exposes a documented HF-client audio data path; LOW that this exact platform will satisfy the product's two-way recording requirement until physical iPhone tests pass.
