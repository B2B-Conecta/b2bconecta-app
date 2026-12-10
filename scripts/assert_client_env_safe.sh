#!/usr/bin/env bash
# Falla si el .env que Flutter embebe en web, APK, AAB o iOS contiene
# secretos privilegiados o claves que no pertenecen al cliente.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${1:-$ROOT_DIR/.env}"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "ERROR: no existe $ENV_FILE para validar el entorno del cliente." >&2
  exit 1
fi

python3 - "$ENV_FILE" <<'PY'
import base64
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
allowed = {
    "NEXT_PUBLIC_SUPABASE_URL",
    "NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY",
    "NEXT_PUBLIC_SUPABASE_PUBLISHABLE_DEFAULT_KEY",
    "SUPABASE_AUTH_REDIRECT_URL",
    "NEXT_PUBLIC_WEB_PUSH_VAPID_PUBLIC_KEY",
    "META_APP_ID",
    "META_CLIENT_TOKEN",
}
privileged_name_bits = (
    "SERVICE_ROLE",
    "SECRET",
    "PRIVATE",
    "SMTP_PASS",
    "WEBHOOK",
    "PASSWORD",
)

def jwt_role(value: str):
    parts = value.split(".")
    if len(parts) != 3 or not value.startswith("eyJ"):
        return None
    pad = parts[1] + "=" * (-len(parts[1]) % 4)
    try:
        payload = json.loads(base64.urlsafe_b64decode(pad.encode()))
    except Exception:
        return None
    if not isinstance(payload, dict):
        return None
    role = payload.get("role")
    return str(role) if role is not None else None

errors = []
seen = set()
for raw in path.read_text(encoding="utf-8").splitlines():
    line = raw.strip()
    if not line or line.startswith("#") or "=" not in line:
        continue
    key, value = line.split("=", 1)
    key = key.strip()
    value = value.strip().strip('"').strip("'")
    seen.add(key)
    upper = key.upper()
    if key not in allowed:
        errors.append(f"clave no permitida en el cliente: {key}")
        continue
    if any(bit in upper for bit in privileged_name_bits):
        errors.append(f"nombre privilegiado en el cliente: {key}")
    if "\n" in value or "\r" in value:
        errors.append(f"{key} contiene un salto de línea")
    lowered = value.lower()
    if value.startswith("sb_secret_") or "service_role" in lowered:
        errors.append(f"{key} parece una credencial privilegiada")
    if "begin private key" in lowered or "begin rsa private key" in lowered:
        errors.append(f"{key} contiene material de clave privada")
    role = jwt_role(value)
    if role and role != "anon":
        errors.append(f"{key} es un JWT con rol {role}, no una clave publicable")

if "NEXT_PUBLIC_SUPABASE_URL" not in seen or not (
    "NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY" in seen
    or "NEXT_PUBLIC_SUPABASE_PUBLISHABLE_DEFAULT_KEY" in seen
):
    errors.append("faltan la URL o la clave publicable de Supabase")

if errors:
    print("ERROR: el entorno del cliente no es seguro para empaquetar:", file=sys.stderr)
    for item in errors:
        print(f"  - {item}", file=sys.stderr)
    sys.exit(1)

print(f"OK: {path} solo contiene variables públicas del cliente")
PY
