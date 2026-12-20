"""Offline luma experiment. Run with Python 3.11+, numpy, psutil and FFmpeg.
Only the selected VFR samples enter each method. No audio or output -r.
"""
import argparse
import bisect
import hashlib
import json
import platform
import subprocess
import tempfile
import threading
import time
from fractions import Fraction
from pathlib import Path

import numpy as np
import psutil

W, H, N, FPS = 160, 96, 90, 30
Y, X = np.indices((H, W))
SIZE = W * H * 3 // 2
CASES = ("irregular", "blur", "noise", "occlusion", "fast", "cut")
MODES = ("dup", "blend", "mci", "adaptive")
# Exposure holds of 33–200 ms. Cut falls between captured samples.
ANCHORS = [0]
while ANCHORS[-1] < N - 1:
    gap = (2, 3, 1, 2, 4, 2, 6, 2)[(len(ANCHORS)-1) % 8]
    ANCHORS.append(min(N-1, ANCHORS[-1]+gap))
CUT = 46


def truth(case, tick, seed):
    """Known dim scene, sub-frame shutter samples, textured motion and foreground."""
    def expose(t):
        speed = 8 if case == "fast" else 2
        u = (X - int(speed*t)) % W
        v = (Y + int(9*np.sin(t/10))) % H
        background = 26 + (X//8 + Y//7) % 2 * 7
        light = 49 + ((u//4 + v//4) % 2)*47 + (u % 9)*3
        plane = np.where((u < 52) & (v > 19) & (v < 75), light, background)
        if case == "occlusion":
            plane = np.where((X > 64) & (X < 87), 42 + Y % 5, plane)
        if case == "cut" and tick >= CUT:
            plane = 112 - plane//2 + (Y//3 % 2)*12
        return plane

    offsets = (-1, -.5, 0, .5, 1) if case == "blur" else (0,)
    signal = np.mean([expose(tick+d) for d in offsets], axis=0)
    noise = np.random.default_rng(seed+tick).normal(0, 10 if case == "noise" else 2, signal.shape)
    return np.clip(signal + noise, 16, 235).astype('uint8')


def command(*args):
    return ['ffmpeg', '-v', 'error', '-nostdin', '-y', '-filter_threads', '1', *map(str, args)]


def fixture(folder, case, seed):
    raw, src = folder/'ground.yuv', folder/'sample.nut'
    with raw.open('wb') as file:
        for i in range(N):
            file.write(truth(case, i, seed).tobytes())
            file.write(bytes([128])*(SIZE-W*H))
    select = '+'.join(f'eq(n,{t})' for t in ANCHORS)
    subprocess.run(command('-f','rawvideo','-pixel_format','yuv420p','-video_size',f'{W}x{H}',
                           '-framerate',FPS,'-i',raw,'-vf',f"select='{select}'",'-c:v','rawvideo',
                           '-fps_mode','passthrough',src), check=True)
    probe = json.loads(subprocess.check_output(['ffprobe','-v','error','-of','json','-show_entries',
                                               'stream=time_base:frame=pts',src]))
    base = Fraction(probe['streams'][0]['time_base'])
    assert [f['pts']*base*FPS for f in probe['frames']] == ANCHORS
    return src, raw


def gate(a, b, candidate, distance, span):
    # A frame-level heuristic. It has no ground truth access or cut index.
    # Reject large changes and long gaps, then check local disagreement.
    diff = np.abs(a-b)
    if diff.mean() > 20 or span > 4:
        return 'dup'
    blend = a + (b-a)*(distance/span)
    disagreement = np.abs(candidate-blend).reshape(H//8,8,W//8,8).mean(axis=(1,3))
    if np.percentile(disagreement, 95) > 19 or np.median(diff) > 8:
        return 'blend'
    return 'mci'


def frame(file, i):
    file.seek(i*SIZE)
    return np.frombuffer(file.read(W*H), np.uint8).reshape(H,W).astype(np.float32)


def measure(src, raw, mode, folder):
    result = folder/'grid.nut'
    native = 'mci' if mode == 'adaptive' else mode
    graph = f'tpad=stop_mode=clone:stop_duration=0.4,minterpolate=fps={FPS}:mi_mode={native}'
    # Measure host child and controller RSS separately at 5 ms intervals.
    peak = [0, 0]
    stop = threading.Event()
    current = psutil.Process()
    def sample():
        while not stop.is_set():
            peak[0] = max(peak[0], current.memory_info().rss)
            try:
                peak[1] = max(peak[1], child.memory_info().rss)
            except psutil.Error:
                pass
            stop.wait(.005)
    begin = time.perf_counter()
    process = subprocess.Popen(command('-i',src,'-vf',graph,'-frames:v',N,'-fps_mode','passthrough',
                                       '-c:v','rawvideo',result))
    child = psutil.Process(process.pid)
    monitor = threading.Thread(target=sample)
    monitor.start()
    try:
        if process.wait():
            raise RuntimeError(graph)
        runtime = time.perf_counter()-begin
        probe = json.loads(subprocess.check_output(['ffprobe','-v','error','-of','json','-show_entries',
                                                   'stream=time_base:frame=pts',result]))
        base = Fraction(probe['streams'][0]['time_base'])
        assert [f['pts']*base*FPS for f in probe['frames']] == list(range(N))
        decoded = folder/'decoded.yuv'
        subprocess.run(command('-i',result,'-c:v','copy','-f','rawvideo',decoded), check=True)
        assert decoded.stat().st_size == N*SIZE
        artifact = folder/'output.y'
        history = []
        changed = 0
        decision_time = 0
        with decoded.open('rb') as generated, raw.open('rb') as original, artifact.open('wb') as file:
            for i in range(N):
                out = frame(generated,i)
                j = bisect.bisect_left(ANCHORS, i)
                right = ANCHORS[j]
                if right == i:
                    changed += int(not np.array_equal(out, frame(original,i)))
                    out = frame(original,i)
                    decision = 'source'
                    left = i
                else:
                    left = ANCHORS[j-1]
                    decision = mode
                    if mode == 'adaptive':
                        start = time.perf_counter()
                        a, b = frame(original,left), frame(original,right)
                        d, span = i-left, right-left
                        decision = gate(a,b,out,d,span)
                        if decision == 'dup':
                            out = a if d*2 <= span else b
                        if decision == 'blend':
                            out = np.rint(a + (b-a)*(d/span))
                        decision_time += time.perf_counter()-start
                    # FFmpeg can internally select an endpoint on detected cuts.
                    # Record literal repeats separately from synthesized values.
                    if np.array_equal(out, frame(original,left)):
                        decision = 'repeat-left'
                    elif np.array_equal(out, frame(original,right)):
                        decision = 'repeat-right'
                history.append([i,left,right,decision])
                file.write(out.astype('uint8').tobytes())
    finally:
        stop.set()
        monitor.join()
    # Metrics include only missing frames except temporal residual (all transitions).
    metrics = []
    temporal = []
    previous = None
    with artifact.open('rb') as output, raw.open('rb') as original:
        for i in range(N):
            actual = np.frombuffer(output.read(W*H),np.uint8).reshape(H,W).astype(np.float32)
            expected = frame(original,i)
            error = actual-expected
            if previous is not None:
                temporal.append(float(np.abs(error-previous).mean()))
            previous = error
            if i in ANCHORS:
                assert np.array_equal(actual,expected)
                continue
            def gradients(x):
                return np.concatenate([np.diff(x,axis=k).ravel() for k in [0,1]])
            g = gradients(expected)
            edges = np.abs(g) >= 24
            retention = np.clip(gradients(actual)[edges]/g[edges],0,1)
            metrics.append([np.abs(error).mean(),(error**2).mean(),(np.abs(error)>32).mean(),
                            retention.mean() if retention.size else np.nan])
    mae, mse, severe, detail = np.nanmean(metrics,axis=0)
    elapsed = runtime+decision_time
    assert not any(d=='dup' for _,_,_,d in history)
    assert artifact.stat().st_size == W*H*N
    return dict(method=mode, mae=float(mae), rmse=float(np.sqrt(mse)), temporal=np.mean(temporal),
                severe_pct=100*severe, edge_retention_pct=100*detail, seconds=elapsed, fps=N/elapsed,
                ffmpeg_peak_rss=peak[1], controller_peak_rss=peak[0], temporary_bytes=sum(
                    f.stat().st_size for f in (result,decoded,artifact)), changed_raw_anchors=changed,
                graph=graph, output_sha256=digest(artifact), frames=history)


def digest(path):
    with path.open('rb') as file:
        return hashlib.file_digest(file, 'sha256').hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    version = subprocess.check_output(['ffmpeg','-version'],text=True).splitlines()[0]
    rows = []
    for case in CASES:
        for seed in (1701, 2871, 3901):
            with tempfile.TemporaryDirectory() as tmp:
                folder = Path(tmp)
                src, raw = fixture(folder,case,seed)
                for mode in MODES:
                    r = measure(src,raw,mode,folder)
                    r.update(case=case,seed=seed,source_sha256=digest(src))
                    r['cross_cut_mix'] = sum(case=='cut' and l<CUT<=h and m in ('mci','blend')
                                             for _,l,h,m in r['frames'])
                    rows.append(r)
    args.output.write_text(json.dumps(dict(version=version, numpy=np.__version__, psutil=psutil.__version__,
        python=platform.python_version(), platform=platform.machine(), time_base='1/30',
        duration_ticks=N, frame_fields=['pts','left','right','decision'],rows=rows),allow_nan=False)+'\n')
    for mode in MODES:
        selected = [r for r in rows if r['method']==mode]
        print(mode, {key: round(float(np.mean([r[key] for r in selected])),4)
              for key in ('mae','rmse','temporal','severe_pct','edge_retention_pct','fps','ffmpeg_peak_rss','changed_raw_anchors')})


if __name__ == '__main__':
    main()
