#!/bin/zsh
# Compiles every module that doesn't know a platform as Embedded Swift, with strict memory safety and warnings as errors,
# and checks that none of them says `unsafe`. Usage: Tools/audit.sh [path to swiftc]. Run `swift build` first: it gets the packages.
set -e
root=${0:A:h:h}
swiftc=${1:-swiftc}
out=$(mktemp -d)
trap "rm -rf '$out'" EXIT
export SDKROOT=${SDKROOT:-$(xcrun --show-sdk-path)}
flags=(-O -wmo -parse-as-library -swift-version 6 -enable-experimental-feature Embedded -enable-experimental-feature Lifetimes -strict-memory-safety -I $out)
own=(-warnings-as-errors -package-name Loom -enable-upcoming-feature InternalImportsByDefault)
failed=0
# What these stand on has its own audit. Here it only has to be there.
for m in SIMDKit GPU Raster CG FontCore FontUnicode FontPhrases FontParser FontShaper FontHinting FontGraphics FontSubsetter FontBuilding FontLayout FontRules FontDrawing; do
    sources=($root/.build/checkouts/*/Sources/$m(N))
    $swiftc $flags -suppress-warnings -package-name SwiftFont -module-name $m -emit-module -emit-module-path $out/$m.swiftmodule $sources[1]/**/*.swift 2> $out/log || { print "$m: FAILED"; head -20 $out/log; exit 1 }
done
for m in LoomFlow LoomLayout LoomLight Loom LoomGPU LoomAgents; do
    if $swiftc $flags $own -module-name $m -emit-module -emit-module-path $out/$m.swiftmodule -emit-object -o $out/$m.o $root/Sources/$m/**/*.swift 2> $out/log; then
        print "$m: ok ($(stat -f %z $out/$m.o) bytes)"
    else
        print "$m: FAILED"; grep -E "error:|warning:|Stack dump" -A3 $out/log | head -40 || tail -20 $out/log; failed=1
    fi
    # Comments may use the word.
    if sed 's,//.*,,' $root/Sources/$m/**/*.swift | grep -nE '(^|[^a-zA-Z])(unsafe|@safe|@unchecked)([^a-zA-Z]|$)|Unsafe[A-Z][a-zA-Z]*Pointer'; then
        print "$m: contains unsafe code"; failed=1
    fi
done
# Views need a main actor, so they aren't Embedded. Nothing in them is unsafe either.
if grep -rnE '(^|[^a-zA-Z])(unsafe|@safe|@unchecked)([^a-zA-Z]|$)|Unsafe[A-Z][a-zA-Z]*Pointer' $root/Sources/LoomViews; then print "LoomViews: contains unsafe code"; failed=1; else print "LoomViews: ok"; fi
exit $failed
