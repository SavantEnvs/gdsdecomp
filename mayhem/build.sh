#!/usr/bin/env bash
#
# mayhem/build.sh — build this repo's fuzz harness(es). EDIT per repo.
#
# Runs inside the commit image (mayhem/Dockerfile) as `mayhem` in /mayhem. The base image
# (ghcr.io/savantenvs/base) already exports the build contract — use these, don't redefine:
#   CC, CXX             stock clang / clang++
#   LIB_FUZZING_ENGINE  -fsanitize=fuzzer   (link into each harness that has a LLVMFuzzer entry)
#   SANITIZER_FLAGS     -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer
#                       (ASan + UBSan, both set to HALT — so Mayhem catches memory AND UB defects)
#   DEBUG_FLAGS         -g -gdwarf-3   (DWARF debug info — always on for fuzz/standalone builds,
#                       independent of the sanitizer off-switch; DWARF version must be < 4)
#   RUST_DEBUG_FLAGS    -C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3
#                       (thread through RUSTFLAGS on every cargo-fuzz build)
#   GO_DEBUG_FLAGS      -gcflags=all=-N -l
#                       (thread through go build / go-fuzz-build so the linked ELF keeps symbols)
#   SRC                 /mayhem (the repo source)
#
# Contract: build EVERYTHING here — one runnable binary per fuzz harness, AND the project's test
# suite (so mayhem/test.sh only has to RUN it, never compile). Keep it ADDITIVE (build upstream as
# upstream documents; don't edit upstream files). IMPORTANT: build the PROJECT ITSELF with
# $SANITIZER_FLAGS and $DEBUG_FLAGS (not just the harness) so the fuzzed code is instrumented
# AND carries DWARF < 4 symbols — otherwise ASan/UBSan only see the harness, not the library
# you're trying to find bugs in, and backtraces won't resolve project source lines. Build the TEST
# suite with the project's NORMAL flags (a clean, independent build) so test.sh stays an honest
# functional oracle and won't false-fail on benign UB. Leave the test binary/runner where test.sh
# expects it.
set -euo pipefail

# clang rejects SOURCE_DATE_EPOCH='' (empty) — it must be unset or a valid integer.
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

# Build knobs come from the ENVIRONMENT (overridable), with sane defaults — no if-statements,
# just parameter-expansion fallbacks. Default sanitizers are the base's ASan+UBSan (halting); override
# per build via the Dockerfile's `--build-arg SANITIZER_FLAGS="..."`.
# NB: SANITIZER_FLAGS uses `=` (no colon) on purpose — `=` only fills when the var is UNSET, so an
# explicit EMPTY value (`--build-arg SANITIZER_FLAGS=`) is honored and builds with NO sanitizers
# (useful when you want the program's natural crash / full backtrace, not an ASan report). The other
# knobs use `:=` (default on empty too). MAYHEM_JOBS sets build parallelism (falls back to nproc).
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
# DEBUG_FLAGS carries DWARF debug info INDEPENDENTLY of the sanitizer off-switch (so an empty
# SANITIZER_FLAGS still yields DWARF symbols). DWARF MUST be < 4 (Mayhem triage can't read >=4); clang-19's
# plain `-g` emits DWARF-5, so `-gdwarf-3` is explicit. Apply $DEBUG_FLAGS to the fuzz/harness/standalone
# builds (NOT the test/oracle build). Rust/Go carry the same intent via their language flags below.
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${RUST_DEBUG_FLAGS:=-C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3}"
: "${GO_DEBUG_FLAGS:=-gcflags=all=-N -l}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
# COVERAGE_FLAGS: empty by default → no effect on the normal oracle build. Set it via the Dockerfile's
# `--build-arg COVERAGE_FLAGS="-fprofile-instr-generate -fcoverage-mapping"` to instrument the TEST
# build for source-coverage measurement (how much of the project the test suite actually exercises —
# a quality signal for the oracle; complements the anti-reward-hack sabotage check). APPEND it to the
# test build's compile+link flags in step 3 (NOT the fuzz build); after `test.sh` runs, merge with
# `llvm-profdata` and report with `llvm-cov`. Empty value is honored (`=`, not `:=`).
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS RUST_DEBUG_FLAGS GO_DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"

# ---------------------------------------------------------------------------------------------
# gdsdecomp is a Godot module. Build tree (gitignored by mayhem/.gitignore):
#   mayhem/build/godot   a writable copy of the pinned Godot fork (from /opt/toolchains/deps)
#   mayhem/build/godot/modules/gdsdecomp   a tree of SYMLINKS to this checkout's sources, so the
#                        compiled code is the checkout's own (edits to /mayhem/* are rebuilt).
#   mayhem/build/out     the fuzz binaries, the -standalone reproducers and the plain godot binary.
# ---------------------------------------------------------------------------------------------
GODOT_SRC=/opt/toolchains/deps/godot-gdre-850c331/src
B="$SRC/mayhem/build"; G="$B/godot"; M="$G/modules/gdsdecomp"; OUT="$B/out"
mkdir -p "$B" "$OUT"
if [ ! -f "$G/SConstruct" ]; then
  rm -rf "$G"; cp -a "$GODOT_SRC" "$G"; chmod -R u+w "$G"
fi
if [ ! -f "$M/SCsub" ]; then
  mkdir -p "$M"
  for e in "$SRC"/*; do
    case "$(basename "$e")" in mayhem) continue ;; esac
    cp -rs "$e" "$M/"
  done
fi
# Upstream compile error on the disable_godot_mono_decomp path (no dotnet SDK in the image):
# utility/godot_mono_decomp_wrapper.cpp defines the STATIC member is_file_assembly() with a stray
# `const`. The build compiles a copy with that one qualifier dropped; the checkout is not modified.
rm -f "$M/utility/godot_mono_decomp_wrapper.cpp"
sed 's/^bool GodotMonoDecompWrapper::is_file_assembly(const String &file) const {/bool GodotMonoDecompWrapper::is_file_assembly(const String \&file) {/' \
  "$SRC/utility/godot_mono_decomp_wrapper.cpp" > "$M/utility/godot_mono_decomp_wrapper.cpp"
# cbindgen regenerates the vtracer header during the build: make it a real file in the build tree
# so the write never lands on the (tracked) checkout file through the symlink.
find "$M/external/vtracer/include" -type l | while read -r l; do cp --remove-destination "$(readlink "$l")" "$l"; done

FUZZ_CFLAGS="-fsanitize=fuzzer-no-link"
# Template builds reject --path/--script unless path overrides are compiled in; the harnesses
# (Main::setup --path fuzzproj) and test.sh (--script) need them.
SCONS_ARGS=(platform=linuxbsd target=template_debug use_llvm=yes linker=lld
  x11=no wayland=no alsa=no pulseaudio=no dbus=no speechd=no fontconfig=no udev=no accesskit=no sdl=no
  disable_godot_mono_decomp=yes deprecated=yes minizip=yes module_text_server_fb_enabled=yes
  ignore_godot_branch_check=yes werror=no debug_symbols=no verbose=yes
  disable_path_overrides=no)
# Godot's core/typedefs.h refuses a sanitizer it was not told about: declare the ones in use.
SAN_DEFS=""
case " $SANITIZER_FLAGS " in *address*) SAN_DEFS="$SAN_DEFS ASAN_ENABLED" ;; esac
case " $SANITIZER_FLAGS " in *undefined*) SAN_DEFS="$SAN_DEFS UBSAN_ENABLED" ;; esac
GBIN="$G/bin/godot.linuxbsd.template_debug.x86_64.llvm"
rm -f "$GBIN"   # always relink, so the link line is printed (and captured) on every run
( cd "$G" && scons -j"$MAYHEM_JOBS" "${SCONS_ARGS[@]}" \
    cppdefines="$SAN_DEFS" ccflags="$SANITIZER_FLAGS $FUZZ_CFLAGS $DEBUG_FLAGS" linkflags="$SANITIZER_FLAGS" ) > "$B/scons.log" 2>&1 \
  || { tail -60 "$B/scons.log"; exit 1; }

# The compile line of a module source and the final link line, as scons ran them: the harnesses
# reuse both (same defines/includes/ABI as the engine; Godot's main() object swapped for libFuzzer's).
# SCons prints `$CXX -o <obj> -c <flags...> <source>`.
CC_LINE=$(grep -E -- ' -c .*modules/gdsdecomp/register_types\.cpp$' "$B/scons.log" | tail -1 || true)
[ -n "$CC_LINE" ] && printf '%s\n' "$CC_LINE" > "$B/compile.cmd"
[ -s "$B/compile.cmd" ] || { echo "no compile line for register_types.cpp in scons.log:" >&2; grep -n 'register_types' "$B/scons.log" | head -5 >&2; exit 1; }
LINK_LINE=$(grep -E -- " -o bin/godot\.linuxbsd\.template_debug" "$B/scons.log" | tail -1 || true)
[ -n "$LINK_LINE" ] && printf '%s\n' "$LINK_LINE" > "$B/link.cmd"
[ -s "$B/link.cmd" ] || { echo "no link line in scons.log" >&2; tail -5 "$B/scons.log" >&2; exit 1; }
CC_LINE=$(cat "$B/compile.cmd"); LINK_LINE=$(cat "$B/link.cmd")
CC_BASE=$(printf '%s' "$CC_LINE" | sed -E 's/ -o [^ ]+ / /; s# [^ ]*modules/gdsdecomp/register_types\.cpp$##')
LINK_BASE=$(printf '%s' "$LINK_LINE" | sed -E 's/ -o [^ ]+ / /; s# [^ ]*platform/linuxbsd/godot_linuxbsd[^ ]*\.o # #; s/ -s / /')
LINK_MAIN=$(printf '%s' "$LINK_LINE" | sed -E 's/ -o [^ ]+ / /; s/ -s / /')

H="$SRC/mayhem/harnesses"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$B/lsan_off.o"
$CC $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$B/standalone_main.o"
# The plain engine binary (test.sh's runner): scons' own link plus the LSan-off hook, unstripped.
( cd "$G" && eval "$LINK_MAIN $B/lsan_off.o -o $OUT/godot" )
TARGETS=(fuzz_bin_to_txt fuzz_txt_to_bin fuzz_gdscript_decompile fuzz_texture_export fuzz_pck_recover)
for t in "${TARGETS[@]}"; do
  ( cd "$G" && eval "$CC_BASE -I$H -o $B/$t.o -c $H/$t.cpp" )
  ( cd "$G" && eval "$LINK_BASE $B/$t.o $B/lsan_off.o $LIB_FUZZING_ENGINE -o $OUT/$t" )
  ( cd "$G" && eval "$LINK_BASE $B/$t.o $B/lsan_off.o $B/standalone_main.o -o $OUT/$t-standalone" )
done
rm -rf "$OUT/fuzzproj"; cp -r "$H/fuzzproj" "$OUT/fuzzproj"
ls -la "$OUT"
