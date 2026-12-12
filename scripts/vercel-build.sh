#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${API_BASE_URL:-}" ]]; then
  echo "API_BASE_URL is required. Set it to the deployed FastAPI service URL in Vercel Project Settings." >&2
  exit 1
fi

FLUTTER_VERSION="${FLUTTER_VERSION:-3.50.3}"
SDK_ROOT="${TMPDIR:-/tmp}/flutter-sdk-${FLUTTER_VERSION}"
ARCHIVE="${TMPDIR:-/tmp}/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"

if [[ ! -x "${SDK_ROOT}/bin/flutter" ]]; then
  mkdir -p "${SDK_ROOT}"
  curl --fail --location --retry 3 \
    "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
    --output "${ARCHIVE}"
  tar -xf "${ARCHIVE}" -C "${SDK_ROOT}" --strip-components=1
fi

export PATH="${SDK_ROOT}/bin:${PATH}"
flutter config --no-analytics
flutter precache --web
flutter pub get
flutter build web --release --dart-define="API_BASE_URL=${API_BASE_URL%/}"
