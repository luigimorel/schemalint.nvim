#!/usr/bin/env sh
set -eu

cd "$(dirname "$0")"

if ! command -v npm >/dev/null 2>&1; then
  echo "schemalint.nvim: npm is required to install the schemalint CLI." >&2
  exit 1
fi

npm install --omit=dev

if [ ! -x "node_modules/.bin/schemalint" ]; then
  echo "schemalint.nvim: npm install completed, but schemalint CLI was not found." >&2
  exit 1
fi

echo "schemalint.nvim: schemalint CLI installed."
