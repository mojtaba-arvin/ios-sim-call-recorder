# Non-HFP accessory validation plan — Issue #20

**Status:** candidate order and test protocol selected from current manufacturer documentation; no accessory was purchased and no physical call was tested.  
**Decision:** use PLAUD Note Pro as the first contact-sensor candidate, PLAUD Note as the second candidate/control, and an independent speakerphone recorder as the acoustic baseline. Keep Tovel AI Card as an unverified reserve candidate until its capture mechanism and exported audio are independently inspected.

## Product boundary

This work evaluates an accessory-owned capture path. It does not give the iOS app access to Phone.app audio, does not use HFP, and does not establish a carrier conference bridge. The accessory must produce an audio file that the user explicitly imports into the existing app.

A contact/vibration sensor may receive sound conducted through the handset body while the phone speaker is active. It is not a direct electrical tap into the carrier call and must not be described as one. A mono recording can contain both voices without separating them into independent speaker channels.

## Candidate order

| Priority | Candidate | Manufacturer-documented mode | Known setup constraints | Decision |
|---|---|---|---|---|
| 1 | PLAUD Note Pro | Phone-call mode uses a contact sensor; automatically selects call mode when attached to the phone | Attach to phone back; no headphones/earphones; remove thick case; call volume guidance varies by article (60–80% in setup, at least 80% in troubleshooting); speakerphone use requires moving the device off the phone to avoid double pickup/distortion | First physical candidate, not certified |
| 2 | PLAUD Note | Dedicated slider-controlled Phone Call Recording mode using its Vibration Conduction Sensor | Attach to phone back; no headphones/earphones; handset volume high; thick cases can reduce pickup | Second candidate / cross-check |
| 3 | Independent acoustic recorder | Speakerphone output plus a separate recorder captures both voices acoustically | Control distance, orientation, room noise, echo and phone speaker volume | Required baseline/control |
| 4 | Tovel AI Card | Manufacturer claims a magnetic-back card records both sides without Bluetooth or an app during the call | Public material reviewed does not disclose enough technical detail to independently establish the transducer, signal path or file/channel semantics | Reserve only; do not treat as verified |
| Excluded | PLAUD NotePin / NotePin S | Manufacturer documentation describes in-person recording only and says phone-call recording is unsupported | Not a valid phone-call capture candidate | Exclude from call-capture compatibility matrix |
| Conditional | Wired / USB-C / Lightning accessories | Generic audio interfaces may expose only a microphone input or app-owned audio | Test only a named accessory with documentation for both call directions and a documented iPhone route | Do not buy generic adapters as a proxy for call-audio access |

## Test design

### Configuration record

For each run, record:

- Exact iPhone model identifier and marketed model.
- iOS version/build, device region and language.
- Physical country, carrier, plan family, SIM/eSIM type, active line and network mode.
- Accessory exact model, hardware revision, firmware and app version.
- Case type/thickness, magnetic ring/case, attachment position and orientation.
- Call direction (incoming/outgoing), receiver/speaker route and whether headphones were absent.
- Phone volume setting, accessory gain/mode, battery level and room-noise conditions.
- Whether recording indication was active and every participant's affirmative consent was obtained.

### Controlled sequence per candidate

1. Confirm firmware/app updates and factory/default configuration; record settings before changes.
2. Use two physical phones and two consenting participants. Speak only the synthetic phrase set from the existing physical-device protocol.
3. For contact-sensor candidates, test attached-to-back receiver mode with no headphones and no case first. Sweep call volume at 60%, 80% and maximum while keeping all other variables fixed.
4. For the PLAUD Note Pro, separately test speakerphone mode with the recorder removed from the phone and placed beside it, as its support guidance warns that leaving it attached during speakerphone can cause double pickup and distortion.
5. For the acoustic baseline, use speakerphone and a separate recorder at a documented distance/orientation. Record room noise and echo conditions.
6. Make the local and remote participants speak in alternating non-overlapping intervals, then overlapping intervals. Do not rely on a single "both voices audible" subjective check.
7. Export the original file without AI speech enhancement or other post-processing. Preserve the untouched original for private analysis.
8. Analyze format, duration, sample rate, channel count, per-channel RMS/peak, silence, clipping, gaps and channel correlation. Listen to the beginning, middle and end independently.
9. Repeat at least three independent incoming and three outgoing calls for each candidate/configuration that appears positive. Retain every failed or inconclusive run.
10. Repeat the best configuration on a second day before reporting feasibility. Any different iPhone, iOS build, accessory firmware, case, route or carrier is a new compatibility tuple.

### Acceptance and interpretation

- **Feasibility:** at least three successful two-way intelligibility runs on one exact tuple, with failures retained and the original artifacts independently reviewed.
- **Bounded support claim:** at least 20 consecutive successful core runs plus interruption/route-change scenarios on that exact tuple.
- Confirm local and remote speech independently at the beginning, middle and end. A recording that contains only the local microphone is a failure.
- If the output is mono/mixed, report "both voices intelligible in a mixed recording"; do not claim independent channels or speaker separation.
- If only one direction is present, reject the candidate for two-way call recording.
- Any use of a recording app's enhancement/transcription feature is a separate processing test; it cannot be used to hide a raw-capture failure.

## Safety, consent and cost controls

- No silent recording. Use a visible recording indicator and an explicit user-operated start/stop control; obtain jurisdiction-specific counsel review of the exact disclosure and consent process before human call testing.
- Use test numbers and consenting participants only. Never publish raw audio, phone numbers, private correspondence or account identifiers.
- Do not upload audio to a vendor cloud or enable AI processing during raw capture acceptance unless a separately reviewed data-processing path is explicitly authorized.
- No accessory purchase, paid pilot, shipping or tester reimbursement is authorized by this plan. Obtain a budget and owner approval before spending.
- Keep the raw sample in a restricted evidence location, hash it locally, publish only sanitized metrics, and verify deletion after review.

## Current evidence and limitations

Manufacturer documentation is evidence that the vendor offers a phone-call mode and specifies its setup; it is not independent proof of two-way intelligibility on any iPhone/carrier tuple. PLAUD's own troubleshooting material documents cases where only one voice is captured or sound is distorted, reinforcing the need for raw-file acceptance rather than relying on feature claims. Tovel's marketing page describes the workflow but does not independently establish its transducer or channel topology.

No hardware result is available yet. Do not close Issue #20 or advertise accessory support until physical runs satisfy the acceptance criteria above.

## Primary references

- PLAUD Note Pro call-recording setup and contact sensor: https://support.plaud.ai/hc/en-us/articles/50947244050201-Start-recording
- PLAUD Note Pro poor call-audio troubleshooting (headphones, placement, speakerphone, case and volume constraints): https://support.plaud.ai/hc/en-us/articles/52155815616665-Low-volume-or-poor-sound-quality-on-Plaud-Note-Pro
- PLAUD Note call-recording mode and Vibration Conduction Sensor: https://support.plaud.ai/hc/en-us/articles/50837232018585-What-is-the-difference-between-Note-Recording-and-Phone-Call-Recording
- PLAUD Note call recording setup: https://support.plaud.ai/hc/en-us/articles/50826681209113-Start-recording
- PLAUD Note poor call-audio troubleshooting: https://support.plaud.ai/hc/en-us/articles/52138746210457-Low-volume-or-poor-sound-quality-on-Plaud-Note
- PLAUD NotePin phone-call limitation: https://support.plaud.ai/hc/en-us/articles/50841183397273-Start-recording
- Tovel AI Card manufacturer product description (claim only): https://launch.tovel.ai/call-recorder-iphone
- Existing physical-device test protocol: ../engineering/physical-device-test-protocol.md
- Existing remote-device validation kit: remote-device-validation-kit.md
- Existing audio-quality analyzer instructions: ../testing/audio-quality-validation.md
