#!/bin/bash
# JEV (Desktop-Target-Erkennung) für pi-cua auf TypeSafe direkt umstellen.
# Hintergrund: pi-cua zeigt fest auf den Vercel-AI-Gateway (AI_GATEWAY_API_KEY -> 401)
# bzw. Cloudflare Workers AI (402, wenn AI-Gateway-Guthaben leer). TYPESAFE_API_KEY
# funktioniert direkt an api.typesafe.ai. Die Quote in cua.json liefert den Key.
set -euo pipefail

for J in "$HOME/.pi/agent/npm/node_modules/@edlsh/cua-core/dist/jev.js" \
         "$HOME/AI Agent runs/pi/cua/.pi/npm/node_modules/@edlsh/cua-core/dist/jev.js"; do
  [ -f "$J" ] || continue
  python3 - "$J" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); t = p.read_text(); o = t
t = t.replace('export const JEV_MODEL = "typesafe-ai/jev";', 'export const JEV_MODEL = "jev-latest";')
t = t.replace('const JEV_URL = "https://ai-gateway.vercel.sh/typesafe/v1/systemone";', 'const JEV_URL = "https://api.typesafe.ai/v1/systemone";')
if t != o:
    p.write_text(t); print("gepatcht:", p)
else:
    print("ok:", p)
PY
done

mkdir -p "$HOME/.pi/agent"
cat > "$HOME/.pi/agent/cua.json" <<'JSON'
{
  "jevApiKey": "!printf %s \"$TYPESAFE_API_KEY\""
}
JSON
echo "cua.json geschrieben (jevApiKey aus TYPESAFE_API_KEY)."
echo "Danach: ./stop.sh && ./start.sh  (pi_listen schickt '/desktop jev on' automatisch)."
