#!/bin/bash

set -u

CITY="${1:-}"
if [ -z "$CITY" ]; then
    echo "Usage: $0 <city>" >&2
    exit 1
fi

# Кодируем город для URL (пробелы -> +, кириллица -> percent-encoding)
CITY_ENC=$(python3 -c 'import sys,urllib.parse; print(urllib.parse.quote_plus(sys.argv[1]))' "$CITY")

OUTPUT="/var/www/html/index.html"
TMP_JSON=$(mktemp)
trap 'rm -f "$TMP_JSON"' EXIT

# --- Получение JSON от wttr.in (с фолбэком на wttr.is) ---
fetch_weather() {
    local url="$1"
    curl -fsS --max-time 15 "$url" -o "$TMP_JSON" \
        && jq -e '.current_condition[0]' "$TMP_JSON" >/dev/null 2>&1
}

if ! fetch_weather "https://wttr.in/${CITY_ENC}?format=j1"; then
    # Фолбэк-домен, рекомендованный проектом wttr.in
    if ! fetch_weather "https://wttr.is/${CITY_ENC}?format=j1"; then
        echo "ERROR: cannot fetch weather for '$CITY'" >&2
        exit 2
    fi
fi

# --- Извлечение полей через jq ---
TEMP_C=$(jq -r '.current_condition[0].temp_C'        "$TMP_JSON")
HUMIDITY=$(jq -r '.current_condition[0].humidity'    "$TMP_JSON")
DESC=$(jq -r '.current_condition[0].weatherDesc[0].value // ""' "$TMP_JSON")
FEELS=$(jq -r '.current_condition[0].FeelsLikeC'     "$TMP_JSON")
OBS_TIME=$(jq -r '.current_condition[0].observation_time' "$TMP_JSON")
# Локация, как её вернул сервис
LOC_NAME=$(jq -r '.nearest_area[0].areaName[0].value // empty' "$TMP_JSON")
LOC_COUNTRY=$(jq -r '.nearest_area[0].country[0].value // empty' "$TMP_JSON")

NOW=$(date '+%Y-%m-%d %H:%M:%S %Z')

# --- Формирование HTML ---
cat > "$OUTPUT" <<HTML
<!DOCTYPE html>
<html lang="ru">
<head>
    <meta charset="UTF-8">
    <title>Погода: ${CITY}</title>
    <meta http-equiv="refresh" content="60">
    <style>
        body { font-family: sans-serif; background:#f4f6f8; margin:0;
               display:flex; align-items:center; justify-content:center;
               min-height:100vh; }
        .card { background:#fff; border-radius:12px; padding:2em 3em;
                box-shadow:0 4px 16px rgba(0,0,0,.1); text-align:center; }
        h1 { margin:0 0 .2em; }
        .temp { font-size:4em; font-weight:bold; color:#2a6fdb; }
        .hum  { font-size:1.6em; color:#555; }
        .meta { margin-top:1em; color:#888; font-size:.9em; }
        .desc { font-size:1.2em; color:#333; margin-top:.4em; }
    </style>
</head>
<body>
    <div class="card">
        <h1>${CITY}${LOC_COUNTRY:+ ($LOC_COUNTRY)}</h1>
        <div class="desc">${DESC}</div>
        <div class="temp">${TEMP_C}°C</div>
        <div class="hum">Влажность: ${HUMIDITY}%</div>
        <div class="desc">Ощущается как: ${FEELS}°C</div>
        <div class="meta">
            Наблюдение: ${OBS_TIME}<br>
            Обновлено: ${NOW}
        </div>
    </div>
</body>
</html>
HTML

# Права, чтобы nginx мог читать файл
chmod 644 "$OUTPUT"

