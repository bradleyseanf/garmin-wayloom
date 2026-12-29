#!/usr/bin/env bash
set -euo pipefail
umask 077
# Garmin IQ files are inspected with libarchive, as on the signing Mac.
if ! command -v bsdtar >/dev/null; then
  sudo apt-get update -q
  sudo apt-get install -y --no-install-recommends libarchive-tools
fi
sdk="$RUNNER_TEMP/ciq"
archive="$RUNNER_TEMP/sdk.zip"
url=https://developer.garmin.com/downloads/connect-iq/sdks/connectiq-sdk-lin-9.3.1-2026-12-07-7ab200325.zip
curl --fail --silent --show-error --location --retry 3 --proto '=https' "$url" -o "$archive"
echo "3547bb543c276a1bdf9a5c28638ebec83cb473cd92174994c2e08297882488f4  $archive" | sha256sum --check
unzip -q "$archive" -d "$sdk"
export PATH="$sdk/bin:$PATH"
chmod +x "$sdk/bin/monkeyc"
python3 -B scripts/watch_test.py
python3 scripts/profiles.py "$HOME/.Garmin/ConnectIQ/Devices"
export GARMIN_KEY="$RUNNER_TEMP/ci.der"
trap 'rm -f "$GARMIN_KEY"' EXIT
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:4096 2>/dev/null |
  openssl pkcs8 -topk8 -inform PEM -outform DER -nocrypt -out "$GARMIN_KEY"
scripts/build.sh compile-tests
scripts/build.sh release
# Compile every declared profile with an ephemeral key. Discard the IQ
# files because these minimal CI targets are never distribution builds.
scripts/build.sh package
# Verify Garmin's actual public-key encoding using the disposable development key.
for package in bin/*.iq; do
  python3 -B scripts/store_ci.py verify-dev-key "$GARMIN_KEY" "$package"
done
mkdir -p dist
cp bin/*mm.prg dist/ 2>/dev/null || exit 1
rm -f dist/tests-* dist/debug-*
(cd dist && sha256sum *.prg > SHA256SUMS)
