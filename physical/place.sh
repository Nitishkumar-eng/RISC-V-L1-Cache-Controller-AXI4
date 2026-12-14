#!/bin/bash
set -euo pipefail
image=openroad/orfs@sha256:f9aecc32b6c4557b4744998ac249704057c9962327a0437b569736573cb001a3
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD:/project" -w /project "$image" \
    /OpenROAD-flow-scripts/tools/install/OpenROAD/bin/openroad -exit -no_init -threads 2 physical/place.tcl \
    | tee build/cache/place.log
test -s build/cache/l1.def
grep 'slack (' build/cache/place.log
