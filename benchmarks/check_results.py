"""Validate frame provenance, endpoint timing, stress coverage and scores."""
import collections
import itertools
import json
import math
from pathlib import Path
from statistics import mean

from interpolation import ANCHORS, CASES, CUT, FPS, MODES, N


def check(folder):
    data = json.loads((folder/'interpolation-results.json').read_text())
    assert data['time_base'] == f'1/{FPS}' and data['duration_ticks'] == N
    cases = {(r['case'], r['seed'], r['method']): r for r in data['rows']}
    assert len(cases) == len(data['rows']) == 72
    totals = collections.defaultdict(list)
    for case, seed in itertools.product(CASES, (1701,2871,3901)):
        rows = [cases[case,seed,mode] for mode in MODES]
        assert len({r['source_sha256'] for r in rows}) == 1
        for row in rows:
            assert row['changed_raw_anchors'] == 0
            assert len(row['frames']) == N
            for t, (pts,left,right,decision) in enumerate(row['frames']):
                assert t == pts and left in ANCHORS and right in ANCHORS
                if t in ANCHORS:
                    assert t == left == right and decision == 'source'
                else:
                    assert left < t < right and ANCHORS.index(right) == ANCHORS.index(left)+1
                    assert decision in ('repeat-left','repeat-right','mci','blend')
                    if case == 'cut' and left < CUT <= right:
                        assert decision.startswith('repeat-')
            for key in ('temporal','mae','rmse','severe_pct','edge_retention_pct','fps','ffmpeg_peak_rss'):
                assert math.isfinite(row[key]) and row[key] > 0
            totals[row['method']].append(row)
    for method, rows in totals.items():
        print(method, *(round(mean(r[k] for r in rows),3) for k in
                        ('mae','rmse','temporal','severe_pct','edge_retention_pct','fps')))
    for case in CASES:
        print(case, *(round(mean(r['severe_pct'] for r in totals[m] if r['case']==case),3)
                      for m in MODES))
    scale = json.loads((folder/'scale-results.json').read_text())
    assert {(r['mode'],r['size']) for r in scale} == set(itertools.product(MODES[:3],('1280x720','1920x1080')))
    assert all(r['rss_bytes'] > 0 and math.isclose(r['fps']*r['seconds'],60) for r in scale)


if __name__ == '__main__':
    check(Path(__file__).parent)
