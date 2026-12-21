#!/usr/bin/env bash
set -euo pipefail

if [[ "${DEMO_MODE:-false}" != true ]]; then
  : "${API_URL:?Set API_URL to the public HTTPS backend URL ending in /api/v1}"
  if [[ "$API_URL" != https://* ]]; then
    echo "API_URL must use HTTPS for the Render web app." >&2
    exit 1
  fi
fi

flutter_dir="${PWD}/.flutter-sdk"
if [[ ! -x "${flutter_dir}/bin/flutter" ]]; then
  git clone --depth 1 --branch 3.47.4 https://github.com/flutter/flutter.git "$flutter_dir"
fi
export PATH="${flutter_dir}/bin:${PATH}"
flutter pub get
if [[ "${DEMO_MODE:-false}" == true ]]; then
  flutter build web --release --no-wasm-dry-run \
    --dart-define="DEMO_MODE=true" \
    --dart-define="CARTO_BASEMAP_API_KEY=${CARTO_BASEMAP_API_KEY:-}"
else
  flutter build web --release --no-wasm-dry-run \
    --dart-define="API_URL=${API_URL}" \
    --dart-define="CARTO_BASEMAP_API_KEY=${CARTO_BASEMAP_API_KEY:-}"
fi
