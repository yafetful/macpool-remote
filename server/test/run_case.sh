#!/usr/bin/env bash
# Usage: run_case.sh <hbbr-binary> <case-name> <RELAY_REQUIRE_NET or -unset-> <client args...>
# Starts hbbr on port 19710 (ws 19712) in a temp dir, runs the client, stops hbbr by PID.
set -u
BIN=$1; NAME=$2; NET=$3; shift 3
PORT=19710
TEST_DIR=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d "$TEST_DIR/run-$NAME.XXXX")
cd "$WORK"
if [ "$NET" = "-unset-" ]; then
  env -u RELAY_REQUIRE_NET "$BIN" -p $PORT -k testkey > hbbr.log 2>&1 &
else
  RELAY_REQUIRE_NET="$NET" "$BIN" -p $PORT -k testkey > hbbr.log 2>&1 &
fi
PID=$!
for _ in $(seq 50); do
  ss -ltn | grep -q ":$PORT " && break
  kill -0 $PID 2>/dev/null || break
  sleep 0.1
done
echo "=== case $NAME, RELAY_REQUIRE_NET=$NET, hbbr pid $PID"
ss -ltn | grep -E ":(19710|19712) " | sed 's/^/listen: /'
python3 -I "$TEST_DIR/relay_pair_test.py" --port $PORT "$@"
RC=$?
sleep 0.3
kill $PID 2>/dev/null
wait $PID 2>/dev/null
echo "--- hbbr.log (relevant lines)"
grep -E "RELAY_REQUIRE_NET|Relayrequest|relay request|refused|Relay of|raw|ERROR|Error" hbbr.log
echo "=== client rc=$RC"
exit $RC
