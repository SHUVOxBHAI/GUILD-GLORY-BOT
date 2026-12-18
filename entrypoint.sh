#!/usr/bin/env bash
# Render entrypoint for the CRIMSON CHEATS panel.
# Keeps app.py byte-identical (the shield pins its own SHA), routes $PORT to
# whatever port the panel actually binds, and puts every writable data file on
# the persistent disk so a redeploy never wipes users / credits / guest accounts.
set -uo pipefail

export PYTHONUNBUFFERED=1
PORT="${PORT:-10000}"
DATA="${DATA_DIR:-/data}"
APP_DIR="/app"

mkdir -p "$DATA/logs" 2>/dev/null || true
if [ ! -w "$DATA" ]; then
  echo "[entrypoint] WARNING: $DATA not writable - no persistent disk attached." >&2
  echo "[entrypoint] users.json / accounts.json will be lost on every deploy." >&2
  DATA="$APP_DIR/.data"
  mkdir -p "$DATA/logs"
fi

# --- persistent state: symlink every writable data file to the disk ----------
for f in users.json accounts.json coupons.json notices.json settings.json \
         tokens.json sessions.json guilds.json history.json; do
  if [ -f "$DATA/$f" ]; then
    ln -sf "$DATA/$f" "$APP_DIR/$f"
  elif [ -f "$APP_DIR/$f" ] && [ ! -L "$APP_DIR/$f" ]; then
    cp -f "$APP_DIR/$f" "$DATA/$f"
    ln -sf "$DATA/$f" "$APP_DIR/$f"
  fi
done

if [ -d "$APP_DIR/logs" ] && [ ! -L "$APP_DIR/logs" ]; then
  cp -rn "$APP_DIR/logs/." "$DATA/logs/" 2>/dev/null || true
  rm -rf "$APP_DIR/logs"
fi
ln -sfn "$DATA/logs" "$APP_DIR/logs"

cd "$APP_DIR" || exit 1

# --- start the panel --------------------------------------------------------
echo "[entrypoint] starting panel (PORT=$PORT, DATA=$DATA)"
python3 -u app.py > "$DATA/logs/app.out" 2>&1 &
APP_PID=$!
echo "[entrypoint] panel pid=$APP_PID"

TARGET=""
for _ in $(seq 1 180); do
  if ! kill -0 "$APP_PID" 2>/dev/null; then
    echo "[entrypoint] panel process exited early. last log lines:" >&2
    tail -n 40 "$DATA/logs/app.out" >&2
    exit 1
  fi
  TARGET="$(python3 /app/portproxy.py --find "$PORT" 2>/dev/null | tr -d '\r\n')"
  [ -n "$TARGET" ] && break
  sleep 1
done

if [ -z "$TARGET" ]; then
  echo "[entrypoint] panel never opened a listening port after 180s. logs:" >&2
  tail -n 60 "$DATA/logs/app.out" >&2
  kill "$APP_PID" 2>/dev/null
  exit 1
fi

echo "[entrypoint] panel listening on 127.0.0.1:$TARGET"

if [ "$TARGET" = "$PORT" ]; then
  echo "[entrypoint] panel already bound \$PORT directly - no forwarder needed"
  wait "$APP_PID"
  exit $?
fi

trap 'kill "$APP_PID" 2>/dev/null' EXIT TERM INT
exec python3 -u /app/portproxy.py "$PORT" "$TARGET"
