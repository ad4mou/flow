#!/bin/zsh
# Generates an image with OpenAI's Images API and saves it as PNG.
#
# Usage: scripts/gen-image.sh "prompt" output.png [size] [quality]
#   size:    1024x1024 (default), 1536x1024, 1024x1536
#   quality: low | medium | high (default: medium)
# Model:  IMAGE_MODEL env var (default: gpt-image-2)
#
# The API key is read from the macOS Keychain (service "openai-api-key") and
# passed to curl on stdin, so it never appears in the process list or in files.
set -euo pipefail

PROMPT="${1:?usage: gen-image.sh \"prompt\" output.png [size] [quality]}"
OUT="${2:?missing output path}"
SIZE="${3:-1024x1024}"
QUALITY="${4:-medium}"
MODEL="${IMAGE_MODEL:-gpt-image-2}"

KEY="$(security find-generic-password -a "$USER" -s openai-api-key -w)"

BODY="$(python3 -c 'import json,sys; print(json.dumps({"model": sys.argv[1], "prompt": sys.argv[2], "size": sys.argv[3], "quality": sys.argv[4], "n": 1}))' \
    "$MODEL" "$PROMPT" "$SIZE" "$QUALITY")"

RESPONSE="$(mktemp)"
trap 'rm -f "$RESPONSE"' EXIT

curl -sS --http1.1 https://api.openai.com/v1/images/generations \
    -K - \
    -H "Content-Type: application/json" \
    -d "$BODY" \
    -o "$RESPONSE" <<< "header = \"Authorization: Bearer $KEY\""

python3 - "$RESPONSE" "$OUT" <<'PY'
import base64, json, sys
response, out = sys.argv[1], sys.argv[2]
data = json.load(open(response))
if "error" in data:
    sys.exit(f"OpenAI error: {data['error'].get('message')}")
open(out, "wb").write(base64.b64decode(data["data"][0]["b64_json"]))
usage = data.get("usage", {})
print(f"Saved {out}" + (f" ({usage.get('total_tokens')} tokens)" if usage else ""))
PY
