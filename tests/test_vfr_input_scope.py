"""Host FFmpeg behavioral reference for the two rate menus. No device claims."""
import array
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


def run(*arguments):
    return subprocess.check_output(["ffmpeg", "-v", "error", *map(str, arguments)])


def measure(path):
    probe = subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_frames",
        "-show_entries", "frame=pts_time,pkt_size", "-of", "json", str(path),
    ])
    frames = json.loads(probe)["frames"]
    pts = [float(f["pts_time"]) for f in frames]
    sizes = {int(f["pkt_size"]) for f in frames}
    # One average luma byte per decoded image, without duplicating VFR frames.
    luma = run("-i", path, "-map", "0:v:0", "-vf", "scale=1:1,format=gray",
               "-fps_mode", "passthrough", "-f", "rawvideo", "-")
    assert len(luma) == len(pts)
    flash = pts[next(index for index, value in enumerate(luma) if value > 200)]
    pcm = array.array("h", run("-i", path, "-map", "0:a:0", "-ac", "1",
                               "-ar", "48000", "-f", "s16le", "-"))
    tone = next(index for index, value in enumerate(pcm) if abs(value) > 1200) / 48000
    print(f"{path.name}: {len(pts)} frames, flash {flash:.4f}s, tone {tone:.4f}s, offset {flash-tone:+.4f}s")
    return pts, sizes, flash, tone


class VariableRateReference(unittest.TestCase):
    def test_dim_interval_and_independent_audio_clock(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "dim-vfr.mp4"
            # Six seconds at 30, 15 and 30 fps. Keep the original presentation
            # times through the dim interval. Align a flash and beep at 5 s.
            run("-f", "lavfi", "-i", "testsrc2=size=160x96:rate=30:duration=6",
                "-f", "lavfi", "-i", "sine=frequency=1000:sample_rate=48000:duration=1,adelay=5000:all=1",
                "-vf", "eq=brightness=-0.30:enable='between(n,60,119)',"
                "select='not(between(n,60,119)*mod(n,2))',"
                "drawbox=color=white:t=fill:enable='eq(n,120)'",
                "-fps_mode", "passthrough", "-c:v", "libx264", "-threads", "1", "-crf", "23",
                "-color_range", "tv", "-color_primaries", "bt709", "-color_trc", "bt709",
                "-colorspace", "bt709", "-c:a", "aac", source)
            pts, sizes, flash, tone = measure(source)
            self.assertEqual(len(pts), 150)
            self.assertGreater(len(sizes), 2)
            self.assertEqual({round((b - a) * 30) for a, b in zip(pts, pts[1:])}, {1, 2})
            self.assertAlmostEqual(flash, tone, delta=0.01)
            # Quality-first video-only preset. Compare decoded frames in order
            # with a shared synthetic clock. A dropped or repeated frame should
            # fail the count or per-image comparison on this moving test pattern.
            video = Path(directory) / "video-only.mp4"
            run("-ss", "0", "-r", "30", "-i", source, "-t", "6", "-c:v", "libx264",
                "-preset", "slow", "-crf", "16", "-an", video)
            desc = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-show_streams",
                "-of", "json", str(video)]))["streams"]
            self.assertEqual([s["codec_type"] for s in desc], ["video"])
            self.assertEqual(int(desc[0]["nb_frames"]), len(pts))
            self.assertEqual(desc[0]["avg_frame_rate"], "30/1")
            stats = Path(directory) / "scores"
            run("-i", video, "-i", source, "-filter_complex",
                "[0:v]settb=1/30,setpts=N[v];[1:v]settb=1/30,setpts=N[ref];"
                f"[v][ref]ssim=stats_file={stats}", "-f", "null", "-")
            scores = [float(row.split("All:")[1].split()[0]) for row in stats.read_text().splitlines()]
            self.assertEqual(len(scores), len(pts))
            print(f"video-only: {len(scores)} pairs, SSIM min {min(scores):.5f}, mean {sum(scores)/len(scores):.5f}")
            self.assertGreater(min(scores), 0.95)
            for scope in ["input", "output"]:
                output = Path(directory) / f"{scope}.mp4"
                rate = ["-r", "30"]
                run("-ss", "0", *(rate if scope == "input" else []), "-i", source, "-t", "6",
                    *(rate if scope == "output" else []), "-c:v", "libx264", "-threads", "1", "-c:a", "aac", output)
                times, _, event, sound = measure(output)
                self.assertAlmostEqual(sound, 5, delta=0.01)
                if scope == "input":
                    self.assertAlmostEqual(event, 4, delta=1/30)
                    self.assertEqual(len(times), 150)
                else:
                    self.assertAlmostEqual(event, sound, delta=2/30)
                    self.assertTrue(all(abs(b - a - 1/30) < 0.00001 for a, b in zip(times, times[1:])))


if __name__ == "__main__":
    unittest.main()
