"""Enable static 8/10-bit x265 in the pinned candidate build (not a package promotion)."""
from pathlib import Path
import sys

root = Path(sys.argv[1])
script = root / 'scripts/apple/x265.sh'
text = script.read_text()
start = text.index('cmake -Wno-dev')
end = text.index('\nmake -j', start)
configure = text[start:end]
if configure.count('-DENABLE_SHARED=0') != 1:
    raise SystemExit('Unexpected pinned x265 configure recipe')
base = configure.replace('-DENABLE_SHARED=0', '-DHIGH_BIT_DEPTH=ON -DMAIN12=OFF -DEXPORT_C_API=OFF -DENABLE_SHARED=0')
main = configure.replace('-DENABLE_SHARED=0', '-DHIGH_BIT_DEPTH=OFF -DLINKED_10BIT=ON -DEXTRA_LIB=x265_main10.a -DEXTRA_LINK_FLAGS="-L${BUILD_DIR}" -DENABLE_SHARED=0')
multilib = '''# LCUT-007: compile namespaced 10-bit objects, then the public 8-bit API.
mkdir -p "${BUILD_DIR}/main10" || return 1
cd "${BUILD_DIR}/main10" || return 1
''' + base + '''
make -j$(get_cpu_count) || return 1
cp libx265.a "${BUILD_DIR}/libx265_main10.a" || return 1
cd "${BUILD_DIR}" || return 1
''' + main
text = text[:start] + multilib + text[end:]
text = text.replace('make install || return 1', '''# Merge both archives so FFmpeg's static link retains both depth implementations.
cp libx265.a libx265_main.a || return 1
/usr/bin/libtool -static -o libx265.a libx265_main.a libx265_main10.a || return 1
make install || return 1''')
script.write_text(text)
