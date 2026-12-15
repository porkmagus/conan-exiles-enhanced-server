#!/bin/bash
# Paired trials: bench/pairs.sh DIR SCENARIO TRIALS BASELINE_IMAGE [CANDIDATE_IMAGE]
# Each image keeps its own world (DIR/baseline, DIR/candidate). The order alternates (AB, BA, AB, ...),
# so neither image always runs first. With one image it is a series of trials of that image.
set -u
DIR=$1 SCENARIO=$2 TRIALS=$3 A=$4 B=${5:-}
here=$(dirname "$0")
for t in $(seq "$TRIALS"); do
  if [ -z "$B" ]; then order="baseline"
  elif [ $((t % 2)) = 1 ]; then order="baseline candidate"
  else order="candidate baseline"; fi
  for label in $order; do
    image=$A; [ "$label" = baseline ] || image=$B
    "$here/run.sh" "$label" "$image" "$DIR/$label" "$SCENARIO" "$t"
  done
done
