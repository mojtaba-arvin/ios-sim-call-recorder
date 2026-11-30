from __future__ import annotations

import math
import struct
import sys
import tempfile
import unittest
import wave
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from analyze_call_audio import analyze_wav


class CallAudioAnalysisTests(unittest.TestCase):
    def write_wav(
        self,
        path: Path,
        channels: list[list[int]],
        sample_rate: int = 8_000,
        sample_width: int = 2,
    ) -> None:
        frame_count = len(channels[0])
        self.assertTrue(all(len(channel) == frame_count for channel in channels))
        with wave.open(str(path), "wb") as output:
            output.setnchannels(len(channels))
            output.setsampwidth(sample_width)
            output.setframerate(sample_rate)
            frames = bytearray()
            for frame in range(frame_count):
                for channel in channels:
                    sample = channel[frame]
                    if sample_width == 1:
                        frames.append(sample + 128)
                    elif sample_width == 2:
                        frames.extend(struct.pack("<h", sample))
                    elif sample_width == 3:
                        frames.extend(sample.to_bytes(3, byteorder="little", signed=True))
                    elif sample_width == 4:
                        frames.extend(struct.pack("<i", sample))
                    else:
                        raise ValueError("Unsupported fixture sample width")
            output.writeframes(bytes(frames))

    def test_reports_stereo_channel_signal_and_duration(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.wav"
            count = 8_000
            left = [int(16_000 * math.sin(2 * math.pi * 440 * i / 8_000)) for i in range(count)]
            right = [int(8_000 * math.sin(2 * math.pi * 880 * i / 8_000)) for i in range(count)]
            self.write_wav(path, [left, right])

            result = analyze_wav(path)

            self.assertEqual(result["channel_count"], 2)
            self.assertEqual(result["duration_seconds"], 1.0)
            metrics = result["analysis"]["channels"]
            self.assertLess(metrics[0]["rms_dbfs"], -8)
            self.assertGreater(metrics[0]["rms_dbfs"], -11)
            self.assertGreater(metrics[1]["rms_dbfs"], metrics[0]["rms_dbfs"] - 8)
            self.assertEqual(metrics[0]["silent_window_ratio"], 0.0)

    def test_reports_near_perfect_correlation_for_duplicated_channels(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "duplicated.wav"
            count = 8_000
            signal = [
                int(12_000 * math.sin(2 * math.pi * 440 * index / 8_000))
                for index in range(count)
            ]
            self.write_wav(path, [signal, signal])

            result = analyze_wav(path)

            pairs = result["analysis"]["channel_pair_correlations"]
            self.assertEqual(len(pairs), 1)
            self.assertAlmostEqual(pairs[0]["pearson_correlation"], 1.0, places=5)

    def test_reports_negative_correlation_without_claiming_channel_separation(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "inverted.wav"
            count = 8_000
            signal = [
                int(12_000 * math.sin(2 * math.pi * 440 * index / 8_000))
                for index in range(count)
            ]
            self.write_wav(path, [signal, [-sample for sample in signal]])

            result = analyze_wav(path)

            correlation = result["analysis"]["channel_pair_correlations"][0]["pearson_correlation"]
            self.assertAlmostEqual(correlation, -1.0, places=5)
            self.assertIn("not speaker attribution", result["limitations"][-1])

    def test_reports_low_correlation_for_orthogonal_channel_signals(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "independent-tones.wav"
            count = 8_000
            left = [
                int(12_000 * math.sin(2 * math.pi * 440 * index / 8_000))
                for index in range(count)
            ]
            right = [
                int(12_000 * math.sin(2 * math.pi * 880 * index / 8_000))
                for index in range(count)
            ]
            self.write_wav(path, [left, right])

            result = analyze_wav(path)

            correlation = result["analysis"]["channel_pair_correlations"][0]["pearson_correlation"]
            self.assertIsNotNone(correlation)
            self.assertLess(abs(correlation), 0.001)

    def test_constant_channel_has_undefined_correlation(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "constant.wav"
            self.write_wav(path, [[0] * 800, [0] * 800])

            result = analyze_wav(path)

            self.assertIsNone(
                result["analysis"]["channel_pair_correlations"][0]["pearson_correlation"]
            )

    def test_reports_longest_silent_gap_in_frames_not_rounded_windows(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.wav"
            active = [int(12_000 * math.sin(2 * math.pi * 330 * i / 8_000)) for i in range(4_000)]
            self.write_wav(path, [[0] * 4_000 + active])

            result = analyze_wav(path)

            self.assertEqual(result["analysis"]["channels"][0]["longest_silent_gap_seconds"], 0.5)

    def test_identifies_a_silent_channel_without_claiming_speaker_identity(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.wav"
            count = 4_000
            active = [int(12_000 * math.sin(2 * math.pi * 330 * i / 8_000)) for i in range(count)]
            self.write_wav(path, [active, [0] * count])

            result = analyze_wav(path)

            self.assertEqual(result["analysis"]["channels"][1]["silent_window_ratio"], 1.0)
            self.assertIn("do not identify which participant", result["limitations"][0])

    def test_reports_clipping_ratio(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.wav"
            self.write_wav(path, [[32767] * 800])

            result = analyze_wav(path)

            self.assertEqual(result["analysis"]["channels"][0]["clipped_sample_ratio"], 1.0)

    def test_rejects_truncated_wav_payload_instead_of_reporting_shorter_duration(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "truncated.wav"
            self.write_wav(path, [[1_000] * 8_000])
            path.write_bytes(path.read_bytes()[:-512])

            with self.assertRaisesRegex(ValueError, "truncated or inconsistent"):
                analyze_wav(path)

    def test_detects_full_scale_clipping_in_unsigned_8_bit_pcm(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "8bit.wav"
            self.write_wav(path, [[127] * 800], sample_width=1)

            result = analyze_wav(path)

            self.assertEqual(result["sample_width_bits"], 8)
            self.assertEqual(result["analysis"]["channels"][0]["clipped_sample_ratio"], 1.0)

    def test_rejects_invalid_silence_threshold_and_window(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.wav"
            self.write_wav(path, [[100] * 800])
            with self.assertRaises(ValueError):
                analyze_wav(path, silence_threshold_dbfs=0)
            with self.assertRaises(ValueError):
                analyze_wav(path, window_ms=1)

    def test_rejects_malformed_input(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "bad.wav"
            path.write_bytes(b"not a wave file")
            with self.assertRaises((wave.Error, EOFError)):
                analyze_wav(path)


if __name__ == "__main__":
    unittest.main()
