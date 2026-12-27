#!/bin/sh
# Крок збірки: у Release не має бути нот і записів з чужих книжок. Запускає Xcode (фаза «Check store content»).
# Перевірка закрита за замовчуванням: якщо збірку не видно, вона теж падає.
set -eu
[ "${CONFIGURATION}" = "Debug" ] && exit 0

APP="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
if ! ls "${APP}/ExamplePieces.json" >/dev/null 2>&1; then
  echo "error: не вдалося перевірити вміст ${APP}: ExamplePieces.json не знайдено."
  exit 1
fi
FOUND=$(find "${APP}" \( -iname 'Starter*' -o -iname '*.mp3' -o -iname '*.m4a' -o -iname '*.wav' -o -iname '*.aif*' -o -iname '*.pdf' \) -print)
if [ -n "${FOUND}" ]; then
  echo "error: у збірці для App Store є стартові ноти або записи: ${FOUND}"
  exit 1
fi
