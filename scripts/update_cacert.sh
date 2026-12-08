#!/bin/bash
# update_cacert.sh - Fetch curl's Mozilla CA bundle into resources/certs/cacert.pem
# and verify its SHA-256 against curl.se's published digest.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${ROOT_DIR}/resources/certs"
PEM_URL="https://curl.se/ca/cacert.pem"
SHA_URL="https://curl.se/ca/cacert.pem.sha256"

mkdir -p "${OUT_DIR}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

curl -fsSL -o "${TMP_DIR}/cacert.pem" "${PEM_URL}"
curl -fsSL -o "${TMP_DIR}/cacert.pem.sha256" "${SHA_URL}"

EXPECTED="$(awk '{print $1}' "${TMP_DIR}/cacert.pem.sha256")"
ACTUAL="$(shasum -a 256 "${TMP_DIR}/cacert.pem" | awk '{print $1}')"

if [ -z "${EXPECTED}" ] || [ "${EXPECTED}" != "${ACTUAL}" ]; then
	echo "[-] SHA-256 mismatch: expected=${EXPECTED} actual=${ACTUAL}" >&2
	exit 1
fi

if ! grep -q "ISRG Root X1" "${TMP_DIR}/cacert.pem"; then
	echo "[-] Bundle missing ISRG Root X1" >&2
	exit 1
fi

CERT_COUNT="$(grep -c "BEGIN CERTIFICATE" "${TMP_DIR}/cacert.pem")"
if [ "${CERT_COUNT}" -lt 50 ]; then
	echo "[-] Suspiciously small CA bundle (${CERT_COUNT} certs)" >&2
	exit 1
fi

mv -f "${TMP_DIR}/cacert.pem" "${OUT_DIR}/cacert.pem"
printf "%s  cacert.pem\n" "${ACTUAL}" > "${OUT_DIR}/cacert.pem.sha256"

echo "[+] Updated ${OUT_DIR}/cacert.pem (${CERT_COUNT} roots, sha256=${ACTUAL})"
