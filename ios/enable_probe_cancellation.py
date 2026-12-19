"""Cooperative FFprobe cancellation in the pinned Apple FFmpegKitNext source."""
from pathlib import Path
import sys

path = Path(sys.argv[1]) / "apple/src/fftools/ffprobe.c"
text = path.read_text()
def replace(old, new):
    global text
    if text.count(old) != 1:
        raise SystemExit("Unexpected FFprobe source around " + old)
    text = text.replace(old, new)

start = "static int read_interval_packets("
replace(start, """extern __thread long globalSessionId;
extern int cancelRequested(long sessionId);

static int localcut_interrupted(void *opaque)
{
    return cancelRequested((long)(intptr_t)opaque);
}

""" + start)
replace("    err = set_decoders(fmt_ctx);", """    fmt_ctx->interrupt_callback.callback = localcut_interrupted;
    fmt_ctx->interrupt_callback.opaque = (void *)(intptr_t)globalSessionId;
    err = set_decoders(fmt_ctx);""")
replace("    while (!av_read_frame(fmt_ctx, pkt)) {", """    while (!cancelRequested(globalSessionId) && !av_read_frame(fmt_ctx, pkt)) {""")
for flag in ["&packet_new", "&(int){1}"]:
    replace("while (process_frame(tfc, ifile, frame, pkt, " + flag + ") > 0);",
            "while (!cancelRequested(globalSessionId) && process_frame(tfc, ifile, frame, pkt, " + flag + ") > 0);")
replace("    //Flush remaining frames that are cached in the decoder", """    if (cancelRequested(globalSessionId)) { ret = AVERROR_EXIT; goto end; }
    //Flush remaining frames that are cached in the decoder""")
replace("    av_frame_free(&frame);\n    av_packet_free(&pkt);", """    if (cancelRequested(globalSessionId)) ret = AVERROR_EXIT;
    av_frame_free(&frame);
    av_packet_free(&pkt);""")
path.write_text(text)
