#!/bin/sh
# Mac 없이 핵심 계산을 시험한다. Docker가 필요하다.
cd "$(dirname "$0")/.." && docker run --rm -v "$PWD":/src -v dogearth-build:/build -w /src/DogEarthCore swift:6.2-noble swift test --scratch-path /build "$@"
