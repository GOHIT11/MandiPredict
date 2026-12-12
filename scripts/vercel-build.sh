#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${API_BASE_URL:-}" ]]; then
  echo "API_BASE_URL is required. Set it to the deployed FastAPI service URL in Vercel Project Settings." >&2
  exit 1
fi

FLUTTER_VERSION="${FLUTTER_VERSION:-3.50.3}"
SDK_WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mandi-flutter.XXXXXXXX")"
trap 'rm -rf -- "$SDK_WORK_DIR"' EXIT
SDK_ROOT="${SDK_WORK_DIR}/sdk"
ARCHIVE="${SDK_WORK_DIR}/flutter.tar.xz"

mkdir -p "${SDK_ROOT}"
curl --fail --location --retry 3 \
  "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
  --output "${ARCHIVE}"
# Git inside Flutter expects the extracted SDK to belong to the build user.
tar --no-same-owner -xf "${ARCHIVE}" -C "${SDK_ROOT}" --strip-components=1
rm -- "${ARCHIVE}"

export PATH="${SDK_ROOT}/bin:${PATH}"
flutter config --no-analytics
flutter precache --web
flutter pub get
flutter build web --release --dart-define="API_BASE_URL=${API_BASE_URL%/}"
