#!/bin/sh
# Builds the deployment package, and refuses to build one that carries a value
# this platform cannot run.
#
# Measured 28 December 2026: PBKDF2 at 210,000 rounds worked under Node and failed
# on Workers; the deploy had to correct it twice. A constant with an environment
# ceiling is not left to memory - the package stops here.
set -e
cd "$(dirname "$0")"
OUT=/downloads/resus-rota-server.zip
for f in worker.js worker_test.mjs schema.sql wrangler.toml PACKAGE.md smoke_d1.sh isolation_test.sh; do
  if [ ! -f "$f" ]; then echo "missing $f"; exit 1; fi
done
if grep -n "210000\|210,000" worker.js worker_test.mjs 2>/dev/null; then
  echo "REFUSED: 210000 rounds is the value Workers could not run. The ceiling is in PACKAGE.md."
  exit 1
fi
# The worker's name must not be one that already exists in the account. The name
# is printed so it is read before every deploy; the account's list is checked by
# whoever deploys, and PACKAGE.md says so first.
echo "worker name: $(grep '^name = ' wrangler.toml | head -1 | cut -d'"' -f2)"
echo "database:    $(grep '^database_name = ' wrangler.toml | cut -d'"' -f2)"
rm -f "$OUT"
zip -q "$OUT" schema.sql wrangler.toml worker.js PACKAGE.md worker_test.mjs isolation_test.sh smoke_d1.sh
ls -la "$OUT"
