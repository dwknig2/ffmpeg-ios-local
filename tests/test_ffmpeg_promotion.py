import io
from pathlib import Path
import plistlib
import sys
import tarfile
import tempfile
import unittest


sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ios"))
import promote_ffmpeg


PROVENANCE = "\n".join(promote_ffmpeg.EXPECTED_PROVENANCE) + "\n"


def write_candidate(path: Path, *, omit=None, bad_slice=None, unsafe=False, provenance=PROVENANCE):
    omit = omit or set()
    with tarfile.open(path, "w:gz") as archive:
        root = tarfile.TarInfo(promote_ffmpeg.CANDIDATE_ROOT)
        root.type = tarfile.DIRTYPE
        archive.addfile(root)
        provenance_info = tarfile.TarInfo(f"{promote_ffmpeg.CANDIDATE_ROOT}/PROVENANCE.txt")
        provenance_bytes = provenance.encode()
        provenance_info.size = len(provenance_bytes)
        archive.addfile(provenance_info, io.BytesIO(provenance_bytes))
        for name in promote_ffmpeg.FRAMEWORK_NAMES:
            if name in omit:
                continue
            framework = f"{promote_ffmpeg.CANDIDATE_ROOT}/{name}.xcframework"
            directory = tarfile.TarInfo(framework)
            directory.type = tarfile.DIRTYPE
            archive.addfile(directory)
            libraries = [
                {"SupportedPlatform": "ios", "SupportedArchitectures": ["arm64"]},
                {"SupportedPlatform": "ios", "SupportedPlatformVariant": "simulator", "SupportedArchitectures": ["arm64"]},
            ]
            if name == bad_slice:
                libraries = libraries[:1]
            info = plistlib.dumps({"AvailableLibraries": libraries})
            metadata = tarfile.TarInfo(f"{framework}/Info.plist")
            metadata.size = len(info)
            archive.addfile(metadata, io.BytesIO(info))
        if unsafe:
            member = tarfile.TarInfo(f"{promote_ffmpeg.CANDIDATE_ROOT}/../escape")
            member.size = 0
            archive.addfile(member, io.BytesIO(b""))


class FFmpegPromotionTests(unittest.TestCase):
    def test_valid_candidate_requires_pinned_provenance_and_both_arm64_slices(self):
        with tempfile.TemporaryDirectory() as temporary:
            archive = Path(temporary) / "candidate.tar.gz"
            write_candidate(archive)
            result = promote_ffmpeg.validate_candidate(archive)
            self.assertEqual(len(result["sha256"]), 64)
            self.assertIn("FFmpeg source: arthenica/FFmpeg n9.1", result["provenance"])

    def test_rejects_missing_framework(self):
        with tempfile.TemporaryDirectory() as temporary:
            archive = Path(temporary) / "candidate.tar.gz"
            write_candidate(archive, omit={"libavdevice"})
            with self.assertRaisesRegex(promote_ffmpeg.PromotionError, "contents mismatch"):
                promote_ffmpeg.validate_candidate(archive)

    def test_rejects_missing_simulator_slice(self):
        with tempfile.TemporaryDirectory() as temporary:
            archive = Path(temporary) / "candidate.tar.gz"
            write_candidate(archive, bad_slice="libavcodec")
            with self.assertRaisesRegex(promote_ffmpeg.PromotionError, "missing arm64"):
                promote_ffmpeg.validate_candidate(archive)

    def test_rejects_provenance_mismatch_and_path_traversal(self):
        with tempfile.TemporaryDirectory() as temporary:
            archive = Path(temporary) / "candidate.tar.gz"
            write_candidate(archive, provenance="FFmpeg source: n9.0\n")
            with self.assertRaisesRegex(promote_ffmpeg.PromotionError, "provenance mismatch"):
                promote_ffmpeg.validate_candidate(archive)
            write_candidate(archive, unsafe=True)
            with self.assertRaisesRegex(promote_ffmpeg.PromotionError, "Unsafe"):
                promote_ffmpeg.validate_candidate(archive)

    def test_only_a_successful_manual_qualification_run_is_promotable(self):
        good = {
            "status": "completed", "conclusion": "success", "event": "workflow_dispatch",
            "jobs": [
                {"name": "build", "conclusion": "skipped"},
                {"name": "qualify-ffmpeg", "conclusion": "success"},
            ],
        }
        self.assertTrue(promote_ffmpeg.qualification_succeeded(good))
        self.assertFalse(promote_ffmpeg.qualification_succeeded({**good, "conclusion": "failure"}))
        self.assertFalse(promote_ffmpeg.qualification_succeeded({**good, "event": "pull_request"}))
        self.assertFalse(promote_ffmpeg.qualification_succeeded({**good, "jobs": []}))

    def test_promotion_updates_package_checksum_and_qualification_record(self):
        with tempfile.TemporaryDirectory() as temporary:
            temporary = Path(temporary)
            archive = temporary / "candidate.tar.gz"
            package = temporary / "FFmpeg.tar.gz"
            fetch = temporary / "fetch_ffmpeg.py"
            notice = temporary / "FFmpeg-PROVENANCE.txt"
            write_candidate(archive)
            fetch.write_text("ASSET_SHA256 = '" + "0" * 64 + "'\n")
            notice.write_text("Qualification: old run\n")
            digest = promote_ffmpeg.promote_candidate(archive, package, fetch, notice, "https://github.com/x/y/actions/runs/123")
            self.assertEqual(package.read_bytes(), archive.read_bytes())
            self.assertIn(digest, fetch.read_text())
            self.assertIn("run 123", notice.read_text())


if __name__ == "__main__":
    unittest.main()
