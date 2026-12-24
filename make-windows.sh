#!/bin/bash
# Cross-compile KComm for Windows on a Mac.
#
#   ./make-windows.sh          build the 32-bit and 64-bit versions
#   ./make-windows.sh 32       build only one of them (32 or 64)
#   ./make-windows.sh clean    delete the cached build tools
#
# Results go in dist/windows-32bit and dist/windows-64bit. Any PSKCore.dll
# already in those folders is left alone.
#
# The first run builds Free Pascal and Lazarus units for Windows, which takes a
# few minutes. They are kept in ~/Library/Caches/kcomm-windows; the installed
# Free Pascal and Lazarus are not changed. Needs Free Pascal with its sources,
# Lazarus, the Xcode command line tools and, on Apple Silicon, Rosetta.
set -euo pipefail
cd "$(dirname "$0")"
PROJECT=$PWD
LAZARUS=${LAZARUS:-/Applications/lazarus}
FPCSRC=${FPCSRC:-$(ls -d /usr/local/share/fpcsrc/[0-9]* 2>/dev/null | tail -1)}
CACHE=${CACHE:-$HOME/Library/Caches/kcomm-windows}
SDK=$(xcrun --show-sdk-path)

fail() { echo "make-windows: $*" >&2; exit 1; }

build() {
  local bits=$1 cpu os cross
  case $bits in
    32) cpu=i386   os=win32 cross=ppcross386 ;;
    64) cpu=x86_64 os=win64 cross=ppcrossx64 ;;
  esac
  local dir=$CACHE/$bits log=$CACHE/build-$bits.log
  mkdir -p "$dir"
  : > "$log"

  # 1. Free Pascal units, and a cross-compiler where one is needed
  if [ ! -e "$dir/fpc.done" ]; then
    echo "$bits-bit: building Free Pascal units (first run only)"
    rm -rf "$dir/fpcsrc" "$dir/fpc"
    cp -Rc "$FPCSRC" "$dir/fpcsrc" 2>/dev/null || { rm -rf "$dir/fpcsrc"; cp -R "$FPCSRC" "$dir/fpcsrc"; }
    make -C "$dir/fpcsrc" crossinstall CPU_TARGET=$cpu OS_TARGET=$os \
      PP="$(command -v ppcx64)" OVERRIDEVERSIONCHECK=1 OPT="-XR$SDK -Fl$SDK/usr/lib" \
      INSTALL_PREFIX="$dir/fpc" FPMAKEOPT="-T 3" NOGDB=1 >> "$log" 2>&1
    rm -rf "$dir/fpcsrc"
    touch "$dir/fpc.done"
  fi
  local lib compiler
  lib=$(ls -d "$dir"/fpc/lib/fpc/*/units | head -1)
  compiler=$(find "$dir/fpc" -name $cross -type f | head -1)
  [ -n "$compiler" ] || compiler=$(command -v ppcx64)
  printf '%s\n' "-Fu$lib/$cpu-$os" "-Fu$lib/$cpu-$os/*" "-Fu$lib/$cpu-$os/rtl" \
    "-FD$(dirname "$(command -v fpcres)")" > "$dir/fpc.cfg"
  printf '#!/bin/sh\nexec "%s" -n "@%s" "$@"\n' "$compiler" "$dir/fpc.cfg" > "$dir/compiler.sh"
  chmod +x "$dir/compiler.sh"

  # 2. a private copy of Lazarus, which collects the Windows units
  if [ ! -e "$dir/lazarus.done" ]; then
    rm -rf "$dir/lazarus" "$dir/config"
    cp -Rc "$LAZARUS" "$dir/lazarus" 2>/dev/null || { rm -rf "$dir/lazarus"; cp -R "$LAZARUS" "$dir/lazarus"; }
    mkdir "$dir/config"
    touch "$dir/lazarus.done"
  fi

  # 3. KComm, from a copy so the Mac build is not disturbed
  echo "$bits-bit: building KComm"
  rm -rf "$dir/kcomm"
  mkdir "$dir/kcomm"
  git -C "$PROJECT" ls-files -z | tar -C "$PROJECT" --null -T - -cf - | tar -C "$dir/kcomm" -xf -
  "$dir/lazarus/lazbuild" --lazarusdir="$dir/lazarus" --pcp="$dir/config" \
    --compiler="$dir/compiler.sh" --os=$os --cpu=$cpu --ws=win32 "$dir/kcomm/kcomm.lpi" >> "$log" 2>&1
  local out=$PROJECT/dist/windows-${bits}bit
  mkdir -p "$out"
  cp "$dir/kcomm/kcomm.exe" "$dir"/kcomm/*.dat "$out/"
  echo "$bits-bit: done, dist/windows-${bits}bit/kcomm.exe"
}

case ${1:-both} in
  clean) rm -rf "$CACHE/32" "$CACHE/64" "$CACHE"/build-*.log; echo "Build tools deleted"; exit ;;
  32|64) targets=$1 ;;
  both)  targets="32 64" ;;
  *)     fail "use 32, 64 or clean" ;;
esac
for tool in ppcx64 fpcres make git; do
  command -v $tool >/dev/null || fail "$tool was not found"
done
[ -d "$FPCSRC/rtl" ] || fail "Free Pascal sources not found; set FPCSRC"
[ -x "$LAZARUS/lazbuild" ] || fail "Lazarus not found; set LAZARUS"

pids=()
for bits in $targets; do
  ( build $bits ) &
  pids+=($!)
done
status=0
for pid in "${pids[@]}"; do wait "$pid" || status=1; done
if [ $status -ne 0 ]; then
  grep -hE 'Error:|Fatal:' "$CACHE"/build-*.log | head -20 >&2 || true
  fail "build failed; see the logs in $CACHE"
fi
