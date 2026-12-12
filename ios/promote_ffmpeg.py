"""Validate and promote a successful FFmpeg qualification artifact."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import tarfile
import tempfile


ROOT = Path(__file__).resolve().parent
PACKAGE = ROOT / "Dependencies" / "FFmpegKitNext-FFmpeg-9.1-iOS.tar.gz"
FETCH_SCRIPT = ROOT / "fetch_ffmpeg.py"
PROVENANCE = ROOT / "LocalCut" / "Notices" / "FFmpeg-PROVENANCE.txt"
CANDIDATE_ROOT = "ffmpeg-9.1-candidate"
FRAMEWORK_NAMES = (
    "ffmpegkit", "libavcodec", "libavdevice", "libavfilter", "libavformat",
    "libavutil", "libswresample", "libswscale",
)
EXPECTED_PROVENANCE = (
    "FFmpegKitNext commit: 9f04bf1e3c97def70b98e198cb80a57b43ef5b45",
    "FFmpeg source: arthenica/FFmpeg n9.1",
    "Compatibility patches: omit removed --disable-opengl option and two unused headers removed in FFmpeg n9.1",
    "Build: GPL, x264, x265, iOS VideoToolbox, arm64 device and simulator",
)
PIN_PATTERN = re.compile(r"ASSET_SHA256 = '([0-9a-f]{64})'")


class PromotionError(ValueError):
    """Candidate or qualification metadata failed validation."""


def file_sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def _safe_archive_member(member: tarfile.TarInfo) -> PurePosixPath:
    path = PurePosixPath(member.name)
    if path.is_absolute() or ".." in path.parts or not path.parts or path.parts[0] != CANDIDATE_ROOT:
        raise PromotionError(f"Unsafe or unexpected package path: {member.name}")
    if not (member.isdir() or member.isfile() or member.issym()):
        raise PromotionError(f"Unsupported package entry: {member.name}")
    if member.issym():
        link = PurePosixPath(member.linkname)
        if link.is_absolute():
            raise PromotionError(f"Absolute symlink in package: {member.name}")
        resolved = list(path.parent.parts)
        for part in link.parts:
            if part in ("", "."):
                continue
            if part == "..":
                if len(resolved) <= 1:
                    raise PromotionError(f"Symlink escapes candidate root: {member.name}")
                resolved.pop()
            else:
                resolved.append(part)
        if not resolved or resolved[0] != CANDIDATE_ROOT:
            raise PromotionError(f"Symlink escapes candidate root: {member.name}")
    return path


def validate_candidate(archive_path: Path) -> dict[str, str]:
    """Validate package provenance and arm64 device/simulator slices without extracting it."""
    if not archive_path.is_file():
        raise PromotionError(f"Candidate archive does not exist: {archive_path}")
    try:
        archive = tarfile.open(archive_path, "r:gz")
    except (tarfile.TarError, OSError) as error:
        raise PromotionError(f"Candidate is not a readable gzip tar archive: {error}") from error

    with archive:
        members = archive.getmembers()
        by_name: dict[str, tarfile.TarInfo] = {}
        for member in members:
            _safe_archive_member(member)
            if member.name in by_name:
                raise PromotionError(f"Duplicate package entry: {member.name}")
            by_name[member.name] = member

        candidate_root = by_name.get(CANDIDATE_ROOT)
        if candidate_root is None or not candidate_root.isdir():
            raise PromotionError("Candidate archive has no root directory")

        required_roots = {f"{name}.xcframework" for name in FRAMEWORK_NAMES} | {"PROVENANCE.txt"}
        top_level = {
            PurePosixPath(member.name).parts[1]
            for member in members
            if len(PurePosixPath(member.name).parts) >= 2
        }
        if top_level != required_roots:
            raise PromotionError(
                f"Candidate contents mismatch; missing={sorted(required_roots - top_level)}, "
                f"unexpected={sorted(top_level - required_roots)}"
            )

        provenance_member = by_name.get(f"{CANDIDATE_ROOT}/PROVENANCE.txt")
        if provenance_member is None or not provenance_member.isfile():
            raise PromotionError("Candidate has no regular PROVENANCE.txt file")
        provenance_file = archive.extractfile(provenance_member)
        if provenance_file is None:
            raise PromotionError("Unable to read candidate provenance")
        try:
            provenance = provenance_file.read().decode("utf-8")
        except UnicodeDecodeError as error:
            raise PromotionError("Candidate provenance is not UTF-8 text") from error
        missing_provenance = [line for line in EXPECTED_PROVENANCE if line not in provenance.splitlines()]
        if missing_provenance:
            raise PromotionError(f"Candidate provenance mismatch: {missing_provenance}")

        for name in FRAMEWORK_NAMES:
            relative = f"{CANDIDATE_ROOT}/{name}.xcframework/Info.plist"
            plist_member = by_name.get(relative)
            if plist_member is None or not plist_member.isfile():
                raise PromotionError(f"Missing framework metadata: {name}.xcframework/Info.plist")
            plist_file = archive.extractfile(plist_member)
            if plist_file is None:
                raise PromotionError(f"Unable to read framework metadata: {name}")
            try:
                import plistlib

                metadata = plistlib.loads(plist_file.read())
                libraries = metadata["AvailableLibraries"]
            except (KeyError, TypeError, ValueError) as error:
                raise PromotionError(f"Invalid framework metadata for {name}: {error}") from error
            has_device = any(
                item.get("SupportedPlatform") == "ios"
                and item.get("SupportedPlatformVariant") is None
                and "arm64" in item.get("SupportedArchitectures", [])
                for item in libraries
            )
            has_simulator = any(
                item.get("SupportedPlatform") == "ios"
                and item.get("SupportedPlatformVariant") == "simulator"
                and "arm64" in item.get("SupportedArchitectures", [])
                for item in libraries
            )
            if not has_device or not has_simulator:
                raise PromotionError(f"{name}.xcframework is missing arm64 iOS device or simulator slices")

    return {"sha256": file_sha256(archive_path), "provenance": provenance.strip()}


def qualification_succeeded(run: dict) -> bool:
    """Require a successful manual qualification lane, not the standard app-build lane."""
    if run.get("status") != "completed" or run.get("conclusion") != "success" or run.get("event") != "workflow_dispatch":
        return False
    jobs = run.get("jobs", [])
    qualification = next((job for job in jobs if job.get("name") == "qualify-ffmpeg"), None)
    build = next((job for job in jobs if job.get("name") == "build"), None)
    return bool(qualification and qualification.get("conclusion") == "success" and build and build.get("conclusion") == "skipped")


def verify_qualification_run(run_id: str) -> dict:
    result = subprocess.run(
        ["gh", "run", "view", run_id, "--json", "status,conclusion,event,jobs,url"],
        check=True,
        capture_output=True,
        text=True,
    )
    run = json.loads(result.stdout)
    if not qualification_succeeded(run):
        raise PromotionError(f"Actions run {run_id} is not a successful FFmpeg qualification run")
    return run


def promote_candidate(
    archive_path: Path,
    package_path: Path,
    fetch_script: Path,
    provenance_path: Path,
    qualification_url: str,
) -> str:
    """Replace the pinned package and its checksum after all candidate checks pass."""
    candidate = validate_candidate(archive_path)
    fetch_contents = fetch_script.read_text()
    if len(PIN_PATTERN.findall(fetch_contents)) != 1:
        raise PromotionError("Expected one package checksum pin in fetch_ffmpeg.py")
    updated_fetch = PIN_PATTERN.sub(f"ASSET_SHA256 = '{candidate['sha256']}'", fetch_contents, count=1)
    provenance_contents = provenance_path.read_text()
    if len(re.findall(r"^Qualification:.*$", provenance_contents, flags=re.MULTILINE)) != 1:
        raise PromotionError("Expected one qualification record in FFmpeg-PROVENANCE.txt")
    updated_provenance = re.sub(
        r"^Qualification:.*$",
        f"Qualification: GitHub Actions run {qualification_url.rsplit('/', 1)[-1]} ({qualification_url}), successful FFmpeg candidate build, app tests, unsigned device build, and IPA framework verification.",
        provenance_contents,
        count=1,
        flags=re.MULTILINE,
    )

    package_path.parent.mkdir(parents=True, exist_ok=True)
    staging: list[tuple[Path, Path]] = []
    try:
        for destination, content in (
            (package_path, None),
            (fetch_script, updated_fetch.encode("utf-8")),
            (provenance_path, updated_provenance.encode("utf-8")),
        ):
            with tempfile.NamedTemporaryFile(dir=destination.parent, delete=False) as temporary:
                staged = Path(temporary.name)
            if content is None:
                shutil.copyfile(archive_path, staged)
            else:
                staged.write_bytes(content)
            staging.append((staged, destination))
        for staged, destination in staging:
            if destination.exists():
                os.chmod(staged, destination.stat().st_mode)
            os.replace(staged, destination)
    finally:
        for staged, _ in staging:
            staged.unlink(missing_ok=True)
    return candidate["sha256"]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path, help="qualified FFmpegKitNext tar.gz from the Actions artifact")
    parser.add_argument("--apply", action="store_true", help="replace the checked-in package and checksum pin")
    parser.add_argument("--qualified-run", help="successful workflow_dispatch qualification run ID")
    arguments = parser.parse_args()
    candidate = validate_candidate(arguments.candidate)
    print(f"Validated FFmpeg 9.1 candidate SHA-256: {candidate['sha256']}")
    if not arguments.apply:
        print("Validation only; pass --apply --qualified-run RUN_ID to promote after a successful qualification run.")
        return
    if not arguments.qualified_run:
        parser.error("--apply requires --qualified-run")
    run = verify_qualification_run(arguments.qualified_run)
    digest = promote_candidate(
        arguments.candidate,
        PACKAGE,
        FETCH_SCRIPT,
        PROVENANCE,
        run["url"],
    )
    print(f"Promoted qualified FFmpeg 9.1 package with SHA-256 {digest} from {run['url']}")


if __name__ == "__main__":
    main()
