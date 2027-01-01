#!/bin/zsh
# Compiles everything but the platform as Embedded Swift, with strict memory safety and warnings as errors, checks that none of it says
# `unsafe`, and runs three programs made of it: one with views, Backyard Birds without its window, and `loom`. They need nothing but libSystem and libc++.
# Usage: Tools/audit.sh [path to swiftc]. Run `swift build` first: it gets the packages.
set -e
setopt extendedglob
root=${0:A:h:h}
swiftc=${1:-swiftc}
# Another package that uses this one has all of them beside it.
checkouts=${CHECKOUTS:-$root/.build/checkouts}
out=${OUT:-$root/.build/embedded}
mkdir -p $out
# What Embedded Swift lacks: tasks on all cores, the main actor and locks.
tasks=${EXECUTORS:-$checkouts/swift-executors}
runtime=$($tasks/Tools/runtime.sh $swiftc $out/runtime)
export SDKROOT=${SDKROOT:-$(xcrun --show-sdk-path)}
flags=(-O -wmo -swift-version 6 -enable-experimental-feature Embedded -enable-experimental-feature Lifetimes -enable-experimental-feature SafeInteropWrappers -strict-memory-safety -I $out -I $runtime -I $out/executors -I $checkouts/swift-parallel/Sources/CParallel -I $checkouts/swift-sync/Sources/CSync/include)
own=(-warnings-as-errors -package-name Loom -enable-upcoming-feature InternalImportsByDefault -enable-upcoming-feature NonisolatedNonsendingByDefault -I $root/Sources/CLoomSystem/include)
failed=0

# The C part, with checks of bounds, memory that is cleared, and signed pointers. Objective-C has all but the first.
strict=(-O2 -ftrivial-auto-var-init=zero -fstack-protector-strong -Wall -Wextra -Werror -Wno-unused-function)
for cpu in arm64 arm64e; do
    xcrun clang -target $cpu-apple-macos27.0 -std=c17 -fbounds-safety $strict -I $root/Sources/CLoomSystem/include -c $root/Sources/CLoomSystem/sound.c -o $out/strict.out
    print '#include "system.h"' | xcrun clang -x c -target $cpu-apple-macos27.0 -std=c17 -fbounds-safety $strict -I $root/Sources/CLoomSystem/include -c - -o $out/strict.out
    xcrun clang -target $cpu-apple-macos27.0 -fobjc-arc $strict -I $root/Sources/CLoomKit/include -c $root/Sources/CLoomKit/kit.m -o $out/strict.out
done
print "CLoomSystem, CLoomKit: ok"
# It also runs: a length that got lost on the way shows only then.
xcrun clang -std=c17 -fbounds-safety $strict -O1 -fsanitize=address -I $root/Sources/CLoomSystem/include $root/Tests/Bounds/main.c $root/Sources/CLoomSystem/sound.c \
    -framework AudioToolbox -framework CoreAudio -o $out/bounds && $out/bounds hello
xcrun clang -O2 -Wall -Werror -I $root/Sources/CLoomSystem/include -c $root/Sources/CLoomSystem/sound.c -o $out/CLoomSystem.o
mkdir -p $out/executors
cp $tasks/Sources/CExecutors/include/cexecutors.h $out/executors
print 'module CExecutors { header "cexecutors.h" }' > $out/executors/module.modulemap
for f in platform runtime; do xcrun clang -O2 -DEXEC_EMBEDDED -I $out/executors -c $tasks/Sources/CExecutors/$f.c -o $out/executors/$f.o; done

xcrun clang -O2 -I $checkouts/swift-sync/Sources/CSync/include -c $checkouts/swift-sync/Sources/CSync/csync.c -o $out/CSync.o

# The program that writes `@OnGPU` and `@Drawing` down runs on this machine, and is no part of an app.
plugin=($root/Packages/swift-shaders/Sources/ShaderDialectPlugin(N) $checkouts/swift-shaders/Sources/ShaderDialectPlugin(N))
[[ $out/plugin -nt $plugin[1]/Rewriter.swift && $out/plugin -nt $swiftc ]] || $swiftc -O -swift-version 6 -parse-as-library -module-name ShaderDialectPlugin -o $out/plugin $plugin[1]/*.swift
flags+=(-load-plugin-executable "$out/plugin#ShaderDialectPlugin")

# What these stand on has its own audit. Here it only has to be there.
packages=(Sync SIMDKit Parallel ColorKit CurveKit LocaleKit ShaderIR Shaders ShaderDialect ShaderShapes GPU Raster CG PackedBits ByteCodecs ImageCodecs MediaBits Movies Film Sound FontCore FontUnicode FontPhrases FontParser FontShaper FontHinting FontGraphics FontSubsetter FontBuilding FontLayout FontRules FontDrawing VectorSymbols Timing)
isOld=0
for m in $packages; do
    # Those that are being worked on, with `swift package edit`, come first.
    sources=($root/Packages/*/Sources/$m(N) $checkouts/*/Sources/$m(N))
    (( $#sources )) || { print "$m: there are no sources of it"; exit 1 }
    # It takes minutes and hardly ever changes. What stands on something new is made again as well.
    newest=($sources[1]/**/*.swift(om[1]))
    [[ $isOld == 0 && $out/$m.o -nt $newest && $out/$m.o -nt $swiftc ]] && continue
    isOld=1
    special=(); [[ $m == Sync ]] && special=(-Xfrontend -target-cpu -Xfrontend apple-m1 -enable-upcoming-feature InternalImportsByDefault
        -enable-experimental-feature RawLayout -enable-experimental-feature StaticExclusiveOnly -enable-experimental-feature BuiltinModule -enable-experimental-feature Extern)
    $swiftc $flags $special -parse-as-library -suppress-warnings -package-name SwiftFont -module-name $m -emit-module -emit-module-path $out/$m.swiftmodule \
        -emit-object -o $out/$m.o $sources[1]/**/*.swift 2> $out/log || { print "$m: FAILED"; head -20 $out/log; exit 1 }
done
$swiftc $flags -parse-as-library -suppress-warnings -module-name Executors -emit-module -emit-module-path $out/executors/Executors.swiftmodule -emit-object -o $out/executors/Executors.o $tasks/Sources/Executors/*.swift

for m in LoomFoundation LoomFlow LoomLayout LoomLight Loom LoomGPU LoomAgents LoomViews LoomCharts LoomDocuments LoomSystem LoomMedia; do
    # As in Package.swift: views belong to the main actor.
    mode=(); [[ $m == Loom(Views|Charts|Documents|Media) ]] && mode=(-default-isolation MainActor)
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
link=(-framework AudioToolbox -framework CoreAudio -Xlinker -dead_strip -lc++ -Xlinker -dead_strip_dylibs $runtime/libswift_Concurrency.a ${swiftc:A:h:h}/lib/swift/embedded/arm64-apple-macos/libswiftUnicodeDataTables.a $out/executors/*.o)
$swiftc $flags $own $link -module-name LoomTool $root/Sources/LoomTool/*.swift $out/{LoomSystem,CLoomSystem,LoomFoundation,Sync,CSync}.o -o $out/loom
$out/loom > /dev/null
$swiftc $flags $own $link -parse-as-library -module-name Example $root/Tests/Embedded/Main.swift $out/*.o -o $out/example
$out/example /System/Library/Fonts/Supplemental/Arial.ttf
# The sample app, but for the line that opens its window.
art=$root/Examples/BackyardBirds/Sources/BackyardBirds
ln -sfn $art/Art $out/Art
$swiftc $flags $own -default-isolation MainActor $link -Xfrontend -import-module -Xfrontend FontLayout -parse-as-library -module-name BackyardBirds $root/Tests/Embedded/Birds.swift $art/^main.swift(.) $out/*.o -o $out/birds
$out/birds /System/Library/Fonts/Supplemental/Arial.ttf
for p in loom example birds; do print "$p: $(stat -f %z $out/$p) bytes, needs $(otool -L $out/$p | tail -n +2 | awk '{print $1}' | xargs)"; done
