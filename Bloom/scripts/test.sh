#!/bin/zsh
# Runs the unit tests with the Command Line Tools' copy of swift-testing (no Xcode needed).
cd "${0:A:h}/.."
FW=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
LIB=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
swift test --scratch-path "${BLOOM_BUILD:-$HOME/Library/Caches/BloomBuild}" \
  -Xswiftc -F$FW -Xlinker -F$FW -Xlinker -rpath -Xlinker $FW -Xlinker -rpath -Xlinker $LIB "$@"
