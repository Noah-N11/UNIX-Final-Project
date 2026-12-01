#Queried ChatGPT for the following script
#After reviewing, it seems ok, but it doesn't have any libraries, it might need the other file to be ran first?
#First thoughts: creates its own directory to store results, could be useful, and test seems simple enough?

#!/bin/bash

set -e

# Configuration
BASE_URL="${BASE_URL:-http://localhost:11434}"
MODEL="${MODEL:-llama3.2:1b}"
DURATION="${DURATION:-60s}"

RESULTS_DIR="./results"

mkdir -p "$RESULTS_DIR"

echo "======================================"
echo "       OLLAMA AI LOAD TEST"
echo "======================================"
echo "Endpoint: $BASE_URL"
echo "Model:    $MODEL"
echo "Duration: $DURATION"
echo "======================================"

# Check Ollama connectivity
if ! curl -fsS "$BASE_URL/api/tags" > /dev/null; then
    echo "ERROR: Cannot connect to Ollama at $BASE_URL"
    exit 1
fi

# Run each concurrency level independently
for VUS in 1 5 10
do
    echo ""
    echo "======================================"
    echo "Running test with $VUS concurrent users"
    echo "======================================"

    k6 run \
        --vus "$VUS" \
        --duration "$DURATION" \
        --summary-export "$RESULTS_DIR/summary-${VUS}-users.json" \
        -e BASE_URL="$BASE_URL" \
        -e MODEL="$MODEL" \
        -e VUS="$VUS" \
        -e DURATION="$DURATION" \
        load-test.js

    echo "Completed $VUS user test."
done

echo ""
echo "======================================"
echo "          TESTS COMPLETED"
echo "======================================"
echo "Reports saved in: $RESULTS_DIR"
ls -lh "$RESULTS_DIR"
