# Non-HFP iPhone accessory capture feasibility — Issue #20

- Research date: 2026-12-13
- Status: candidate ranking from public platform documentation; no physical accessory acceptance
- Decision: prioritize a full-duplex USB Audio Class accessory as the first non-HFP hardware experiment; retain acoustic speakerphone capture as a lower-cost fallback; do not prototype contact/vibration capture until a bench test proves a two-sided signal path.
- Evidence tier: Apple platform documentation and engineering inference; all call-media behavior requires physical validation.

## Executive decision

A non-HFP accessory can only help if it becomes a real part of the call's physical audio path or independently captures sound emitted by the phone. iOS exposes USB audio as an input/output port and supports USB interfaces with selectable input/output data sources. This makes a full-duplex USB audio accessory the strongest non-HFP candidate to test first.

That documentation does **not** prove that every iPhone/adapter/USB interface combination will route native Phone call audio to the interface, nor that both directions are available in a form the accessory can record. The iOS app itself must not attempt to capture Phone.app's active call microphone: Apple's AVAudioSession priority rules prohibit that. If the USB accessory is selected by Phone as the actual audio endpoint, any hardware-side tap must be implemented in the accessory/interface itself and independently verified.

Acoustic speakerphone capture is a second, physically independent candidate: an external microphone array can hear the phone speaker and the local participant without reading system audio. It trades electrical isolation for room acoustics, echo, privacy and positioning sensitivity. Contact/vibration capture remains a hypothesis until a bench test demonstrates remote speech with the phone's normal call route.

## Candidate ranking

| Candidate | Documented platform fact | What it could capture | Principal uncertainty | Decision |
|---|---|---|---|---|
| Full-duplex USB Audio Class accessory | Apple exposes USB audio as a distinct input/output port and documents USB interfaces with selectable input/output sources. | Potentially separate digital downlink and uplink at the accessory's hardware boundary, if Phone routes the call through it. | Whether native Phone calls route both directions on the exact iPhone/adapter/interface tuple; interface firmware must tap and store both paths. | **First experiment** |
| Acoustic speakerphone accessory | iOS has a built-in speaker output route; external microphones can record room sound without system call-audio APIs. | Remote speech emitted by the speaker plus local speech captured by a separate close microphone. | Echo, room noise, speaker volume, microphone geometry, clipping, AGC/noise suppression and user placement. | **Second experiment** |
| Wired analog headset / inline tap | iOS exposes wired headset, line-in/line-out and USB audio route types depending on hardware/peripheral. | Potential analog receive and microphone paths if a supported accessory is the active call endpoint and exposes/taps both circuits. | Current iPhone connector/adapter support, accessory certification, analog levels, route switching and whether both signals are available to the inline device. | Keep as a USB/analog variant, not a separate app API |
| Contact / vibration conduction | No Apple public API or reviewed primary source establishes a usable two-sided phone-call vibration path. | Hypothetically, a contact sensor could capture vibration coupled from a speaker or enclosure. | Whether remote speech couples with sufficient bandwidth/SNR, whether the phone's active route uses the relevant transducer, and whether local voice can be isolated. | **Do not prototype yet** |

## USB audio architecture candidate

```text
Remote participant <-> cellular network <-> iPhone Phone / call audio system
                                                   |
                                          USB audio input/output
                                                   |
                                  Full-duplex USB Audio Class interface
                                      |                       |
                             downlink capture tap      uplink capture tap
                                      |                       |
                                      +---- timestamped ------+
                                            two-track writer
                                                   |
                                          protected local media
                                                   |
                                  separate user-authorized data channel
                                                   |
                                           iOS companion app
```

The diagram is a target design, not an observed route. The USB accessory must be the actual input/output endpoint selected for the call. A separate data/control channel is needed to retrieve the recording; the USB audio stream itself is not automatically exposed to the companion app while Phone owns the call.

Apple's AVAudioSession documentation describes USB audio input/output ports and notes that some USB interfaces expose multiple data sources (for example, built-in versus external microphone input). The platform reports input and output sides as separate USB audio ports. This is useful for device discovery and app-owned audio sessions, but it does not prove that the Phone app routes a cellular call to a particular accessory or that the app can observe that call's media.

## Acoustic speakerphone architecture candidate

```text
iPhone built-in speaker -> room acoustic field -> accessory remote-facing mic
Local participant ---------------------------> accessory close-talk mic
                                                   |
                                         separate synchronized tracks
                                                   |
                                           local recording writer
                                                   |
                                     user-authorized app retrieval
```

This candidate avoids electrical or software access to Phone audio. The accessory must be positioned so one microphone is optimized for the phone speaker and another for the local participant. The two tracks must be preserved separately and tested for leakage; channel count alone does not establish speaker attribution.

Minimum experiment:
- Fix phone-to-accessory distance and orientation.
- Record remote-only, local-only, alternating speech and simultaneous speech.
- Repeat at multiple speaker volumes and room-noise levels.
- Measure intelligibility, SNR, echo, clipping, leakage between tracks, AGC behavior, latency and dropout.
- Test call interruptions and speaker/receiver/USB route changes.
- Reject any setup that cannot reliably distinguish both directions at the beginning, middle and end of at least three independent calls.

## iOS and accessory integration boundaries

- `AVAudioSessionPortUSBAudio` identifies an I/O connection to a USB device. It is not a permission for a third-party app to attach to Phone.app's active call audio.
- Apple documents USB audio input/output data sources and route-change notifications. An app may inspect routes for its own audio session; it must not infer the Phone app's call route or media from its own session state.
- Apple's `setActive` documentation says an app cannot capture the microphone of a call hosted by another app; record/playAndRecord activation fails when the system call session has higher priority.
- The External Accessory framework is for MFi accessory communication and manufacturer-defined protocols. It can provide a control/file-transfer interface for supported accessories; it is not itself a USB/HFP call-audio capture API.
- BLE GATT can be used as a separate app-to-accessory control/data protocol where supported, but BLE connectivity does not expose a USB audio stream or the Phone app's native call audio.
- A future accessory must disclose recording and obtain affirmative participant consent before any capture begins. No hidden or silent capture workflow is in scope.

## First physical test protocol

1. Select one named iPhone model, iOS build, connector/adapter, USB interface firmware and exact input/output configuration.
2. Connect the USB interface and verify that iOS exposes the expected USB audio input and output routes.
3. Place a test cellular call with consenting participants; verify which route Phone actually uses. Do not infer this from an unrelated app audio session.
4. Inject distinct test phrases from the remote participant and local participant. Capture the interface's input and output taps separately.
5. Confirm both directions independently at the beginning, middle and end; inspect channel mapping, sample rate, clipping, SNR, echo, drift and gaps.
6. Repeat with incoming/outgoing calls, speaker/receiver transitions, call waiting, interruption, USB disconnect/reconnect and lock/background transitions.
7. For acoustic capture, run the separate microphone-placement matrix; do not mix acoustic results with USB-route results.
8. Verify consent gating, protected local storage, file integrity, power-loss recovery and user-initiated retrieval.
9. Require at least three independent positive calls per exact tuple before recording a candidate as OBSERVED-PASS.

## Disposition

- **Prioritize:** full-duplex USB Audio Class hardware as the first non-HFP experiment because iOS explicitly models USB audio input and output.
- **Retain:** acoustic speakerphone capture as a fallback experiment that does not depend on USB call routing.
- **Defer:** contact/vibration-conduction prototypes until a repeatable bench signal demonstrates both remote and local speech at useful quality.
- **Do not implement:** an iOS app microphone tap, CallKit workaround, or claim that USB route visibility equals call-audio access.
- **Do not claim:** physical iPhone acceptance, two-way intelligibility, accessory certification, universal compatibility or legal approval.

## Primary sources reviewed 2026-12-13

- [Apple AVAudioSessionPortUSBAudio](https://developer.apple.com/documentation/avfaudio/avaudiosession/port/usbaudio) — USB device I/O route type.
- [Apple AVAudioSessionPortDescription.dataSources](https://developer.apple.com/documentation/avfaudio/avaudiosessionportdescription/datasources) — USB interfaces may expose separate input/output ports and selectable sources.
- [Apple Responding to audio route changes](https://developer.apple.com/documentation/avfaudio/responding-to-audio-route-changes) — route changes when USB audio devices connect/disconnect.
- [Apple TN3190: USB audio device design considerations](https://developer.apple.com/documentation/technotes/tn3190-usb-audio-device-design-considerations) — USB audio accessory design considerations.
- [Apple AVAudioSession.setActive(_:options:)](https://developer.apple.com/documentation/avfaudio/avaudiosession/setactive%28_%3Aoptions%3A%29) — no capture of a call microphone hosted by another app.
- [Apple External Accessory](https://developer.apple.com/documentation/externalaccessory) — MFi accessory communication boundary.
- [Apple QA1657](https://developer.apple.com/library/archive/qa/qa1657/_index.html) — ExternalAccessory Bluetooth accessory requirements and BLE/CoreBluetooth distinction.

**Confidence:** HIGH that iOS supports USB audio input/output interfaces; MEDIUM that a hardware-side full-duplex tap is technically viable if the interface is the active call route; LOW for any exact iPhone/USB call-routing behavior until physically measured.
