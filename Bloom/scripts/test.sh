#!/bin/zsh
# Runs the unit tests with the Command Line Tools' copy of swift-testing (no Xcode needed).
# Optimised and one test at a time: about a minute and 600 MB. (Side by side, the tests that play whole
# songs need more memory than a small Mac has.)
cd "${0:A:h}/.."
FW=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
LIB=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
swift test -c release -Xswiftc -enable-testing --no-parallel --scratch-path "${BLOOM_BUILD:-$HOME/Library/Caches/BloomBuildTests}" \
  -Xswiftc -F$FW -Xlinker -F$FW -Xlinker -rpath -Xlinker $FW -Xlinker -rpath -Xlinker $LIB "$@"
