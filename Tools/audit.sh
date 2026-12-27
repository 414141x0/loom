#!/bin/zsh
# Compiles everything but the platform as Embedded Swift, with strict memory safety and warnings as errors, checks that none of it says
# `unsafe`, and runs three programs made of it: one with views, Backyard Birds without its window, and `loom`. They need nothing but libSystem and libc++.
# Usage: Tools/audit.sh [path to swiftc]. Run `swift build` first: it gets the packages.
set -e
setopt extendedglob
root=${0:A:h:h}
swiftc=${1:-swiftc}
out=$root/.build/embedded
mkdir -p $out
actor=$(${0:A:h}/main-actor.sh $swiftc $out)
export SDKROOT=${SDKROOT:-$(xcrun --show-sdk-path)}
flags=(-O -wmo -swift-version 6 -enable-experimental-feature Embedded -enable-experimental-feature Lifetimes -strict-memory-safety -I $out ${actor:+-I} $actor)
own=(-warnings-as-errors -package-name Loom -enable-upcoming-feature InternalImportsByDefault -enable-upcoming-feature NonisolatedNonsendingByDefault -enable-experimental-feature SafeInteropWrappers -I $root/Sources/CLoomSystem)
failed=0

# What these stand on has its own audit. Here it only has to be there.
packages=(SIMDKit GPU Raster CG PackedBits ByteCodecs ImageCodecs MediaBits Movies Film FontCore FontUnicode FontPhrases FontParser FontShaper FontHinting FontGraphics FontSubsetter FontBuilding FontLayout FontRules FontDrawing VectorSymbols Timing)
for m in $packages; do
    sources=($root/.build/checkouts/*/Sources/$m(N))
    # It takes minutes and hardly ever changes.
    [[ $out/$m.o -nt $sources[1] && $out/$m.o -nt $swiftc ]] && continue
    $swiftc $flags -parse-as-library -suppress-warnings -package-name SwiftFont -module-name $m -emit-module -emit-module-path $out/$m.swiftmodule \
        -emit-object -o $out/$m.o $sources[1]/**/*.swift 2> $out/log || { print "$m: FAILED"; head -20 $out/log; exit 1 }
done

for m in LoomFoundation LoomFlow LoomLayout LoomLight Loom LoomGPU LoomAgents LoomViews LoomCharts LoomDocuments LoomSystem; do
    # As in Package.swift: views belong to the main actor.
    mode=(); [[ $m == Loom(Views|Charts|Documents) ]] && mode=(-default-isolation MainActor)
    if $swiftc $flags $own $mode -parse-as-library -module-name $m -emit-module -emit-module-path $out/$m.swiftmodule \
        -emit-object -o $out/$m.o $root/Sources/$m/**/*.swift 2> $out/log; then
        print "$m: ok"
    else
        print "$m: FAILED"; grep -E "error:|warning:|Stack dump" -A3 $out/log | head -40 || tail -20 $out/log; failed=1
    fi
    # Comments may use the word.
    if sed 's,//.*,,' $root/Sources/$m/**/*.swift | grep -nE '(^|[^a-zA-Z])(unsafe|@safe|@unchecked)([^a-zA-Z]|$)|Unsafe[A-Z][a-zA-Z]*Pointer'; then
        print "$m: contains unsafe code"; failed=1
    fi
done
(( failed )) && exit 1

# Swift's task groups need the C++ library, which every system has. It is left out again where nobody uses them.
link=(-Xlinker -dead_strip -lc++ -Xlinker -dead_strip_dylibs ${swiftc:A:h:h}/lib/swift/embedded/arm64-apple-macos/libswift{UnicodeDataTables,_Concurrency,_ConcurrencyDefaultExecutor}.a)
$swiftc $flags $own $link -module-name LoomTool $root/Sources/LoomTool/*.swift $out/{LoomSystem,LoomFoundation}.o -o $out/loom
$out/loom > /dev/null
$swiftc $flags $own $link -parse-as-library -module-name Example $root/Tests/Embedded/Main.swift $out/*.o -o $out/example
$out/example /System/Library/Fonts/Supplemental/Arial.ttf
# The sample app, but for the line that opens its window.
art=$root/Examples/BackyardBirds/Sources/BackyardBirds
ln -sfn $art/Art $out/Art
$swiftc $flags $own -default-isolation MainActor $link -Xfrontend -import-module -Xfrontend FontLayout -parse-as-library -module-name BackyardBirds $root/Tests/Embedded/Birds.swift $art/^main.swift(.) $out/*.o -o $out/birds
$out/birds /System/Library/Fonts/Supplemental/Arial.ttf
for p in loom example birds; do print "$p: $(stat -f %z $out/$p) bytes, needs $(otool -L $out/$p | tail -n +2 | awk '{print $1}' | xargs)"; done
