# LCUT-007 staged qualification

## Configuration provenance

Preflight on 2026-12-16: local and remote development/v0.3.0 agree at b00d27bae58a4b8a88cede1dad223d79140cafd0; qualified Build 7 remains 7d32591b995be2b71b452861c8f998ef2552d26f. Remote work no longer exists. PR #7 merged work into rewrite/from-feature-request at 2026-12-15 09:25:12Z, producing squash b37a8e3b9f175f780213430c7be7ff6dd5735c07. That commit's tree equals historical work 08a1463a986676dcdb4804cac47009e152f5f2b5, but its ancestry differs: development and the current base share merge-base 6a61fd90819597dabe05b700fa156ed804d08400. Both REST and GraphQL PR #6 timelines return no base-ref-change event. Automatic redirection after merging/deleting the former base is consistent with this evidence, but the exact retarget actor/mechanism is not established by the available audit events. Earlier records describing work were historically valid; the current base and history must not be silently rewritten. PR #6 is draft and reports nonmergeable. No retarget, merge, branch deletion or tag operation was performed here.

## 007A — Build 8 in progress

Canonical positive MediaRatio rates, signed clock-bearing timestamps and exact full-width comparison extend existing contracts. TimingPolicy distinguishes preserve, repair, CFR, speed and interpolation; only existing preserve/CFR execution is exposed in this stage. Integer FPS recipes decode unchanged; fractional override is optional. Unusual positive rates remain unchanged. Packet samples are explicitly separate from complete decoded-frame scans. A bounded line parser reduces FFprobe's temporary on-disk frame report to per-stream counters and extrema; it does not retain frame arrays. Missing PTS, duplicate PTS, decode-clock discontinuities and presentation reorder observations are distinct. Irregular deltas indicate uncertainty, not proof that gaps are intended VFR. Proxy timing is explicitly approximate/unmapped and cannot assert frame accuracy.

Fixtures use native FFmpeg lavfi testsrc2 64x64, libx264 one thread, two B-frames and a 120000-tick MP4 clock for fractional and unusual rates. Deterministic compact frame records cover missing/duplicate timestamps, gaps and signed offsets. Qualification is pending; do not advance to 007B before 007A passes.

## 007B / 007C

Not started. Color/HDR, backend enforcement and comprehensive integration remain unqualified. Build 7's full-decode integrity check and publication boundary remain intact. No new physical-device acceptance is claimed.
