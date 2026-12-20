"""Whole-command host cost at camera resolutions. No output files or score claims."""
import json
import subprocess
import time
import psutil


def run(size, mode):
    pattern = f'testsrc2=size={size}:rate=30:duration=2'
    graph = ("select='not(mod(n,2))+eq(n,59)-eq(n,20)-eq(n,22)',"
             f"tpad=stop_mode=clone:stop_duration=0.4,minterpolate=fps=30:mi_mode={mode}")
    args = ['ffmpeg','-nostdin','-v','error','-filter_threads','1','-f','lavfi','-i',pattern,
            '-vf',graph,'-frames:v','60','-fps_mode','passthrough','-progress','pipe:1','-f','null','-']
    start = time.perf_counter()
    p = subprocess.Popen(args,stdout=subprocess.PIPE,text=True)
    child = psutil.Process(p.pid)
    peak = 0
    while p.poll() is None:
        try:
            peak = max(peak, child.memory_info().rss)
        except psutil.NoSuchProcess:
            break
        time.sleep(.005)
    output, _ = p.communicate()
    seconds = time.perf_counter() - start
    fields = dict(line.split('=',1) for line in output.splitlines())
    assert p.returncode == 0 and int(fields['frame']) == 60 and fields['progress'] == 'end'
    return dict(size=size,mode=mode,seconds=seconds,fps=60/seconds,rss_bytes=peak)


if __name__ == '__main__':
    print(json.dumps([run(size,mode) for size in ('1280x720','1920x1080')
                      for mode in ('dup','blend','mci')],indent=2))
