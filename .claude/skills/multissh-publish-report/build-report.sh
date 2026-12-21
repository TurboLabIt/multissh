#!/usr/bin/env bash
## Builds the page of the multissh-publish-report skill: /tmp/inventory.csv, as an ops-center's
## inventory.sh wrote it, plus what php.net, endoflife.date and Sury's repository say right now,
## inlined into report.html, the page template sitting next to this script.
##
## Usage: bash build-report.sh /absolute/path/of/the/page.html
##
## This script only GATHERS the facts, untouched: the page itself judges them (green, orange,
## red), see SKILL.md. Each source goes in base64-encoded, so that no value in it, i.e. a
## folder name from /var/www, can break out of the page's markup.

source "/usr/local/turbolab.it/bash-fx/bash-fx.sh"

## repeated from ops-center-template/inventory.sh (INVENTORY_REPORT_FILE): keep in sync
INVENTORY_REPORT_FILE=/tmp/inventory.csv
INVENTORY_REPORT_MAX_AGE_MIN=30

REPORT_PAGE_FILE="$1"
REPORT_TEMPLATE_FILE="$(dirname "$(realpath "${BASH_SOURCE[0]}")")/report.html"


fxTitle "📒 Checking the inventory..."

if [ -z "${REPORT_PAGE_FILE}" ]; then
  fxCatastrophicError "Usage: bash $(basename "${BASH_SOURCE[0]}") /absolute/path/of/the/page.html"
fi

if [ ! -f "${INVENTORY_REPORT_FILE}" ]; then
  fxCatastrophicError "${INVENTORY_REPORT_FILE} not found: run inventory.sh first"
fi

## the report must show the fleet as it is NOW, not as it was the last time someone ran inventory.sh
REPORT_CSV_AGE_SEC=$(( $(date +%s) - $(stat -c %Y "${INVENTORY_REPORT_FILE}") ))
if [ "${REPORT_CSV_AGE_SEC}" -gt $(( INVENTORY_REPORT_MAX_AGE_MIN * 60 )) ]; then
  fxCatastrophicError "${INVENTORY_REPORT_FILE} is $(( REPORT_CSV_AGE_SEC / 60 )) minutes old (max ${INVENTORY_REPORT_MAX_AGE_MIN}): run inventory.sh again"
fi

if [ "$(head -n 1 "${INVENTORY_REPORT_FILE}" | cut -d'|' -f1-2)" != "reference|list_name" ]; then
  fxCatastrophicError "${INVENTORY_REPORT_FILE} doesn't start with the header inventory.sh writes"
fi

if [ -z "$(command -v jq)" ]; then
  fxCatastrophicError "jq is missing: sudo apt install jq -y"
fi

fxOK "${INVENTORY_REPORT_FILE}: $(( $(wc -l < "${INVENTORY_REPORT_FILE}") - 1 )) rows, collected $(( REPORT_CSV_AGE_SEC / 60 )) minutes ago"


REPORT_WORK_DIR=$(mktemp -d /tmp/multissh-publish-report-XXXXXX)
trap 'rm -rf "${REPORT_WORK_DIR}"' EXIT

##
## GET $1 into $2, print the HTTP status code: 000 when the request didn't go through at all
##
function reportDownload()
{
  curl -sS --max-time 60 -o "$2" -w '%{http_code}' "$1"
}


fxTitle "🐘 php.net: the PHP branches still supported..."
REPORT_PHP_URL=https://www.php.net/releases/active.php
if [ "$(reportDownload "${REPORT_PHP_URL}" "${REPORT_WORK_DIR}/php.json")" != 200 ] ||
   ! jq -e 'type == "object" and length > 0' "${REPORT_WORK_DIR}/php.json" > /dev/null 2>&1; then
  fxCatastrophicError "Can't read ${REPORT_PHP_URL}"
fi

fxOK "$(jq -r '[.[][] | .version] | join(", ")' "${REPORT_WORK_DIR}/php.json")"


fxTitle "📅 endoflife.date: the OS releases still supported..."
## ubuntu and debian always: their codenames name Sury's dists. Then any other distro of the
## CSV (5th column, "os"), which only ends up grey if endoflife.date doesn't know it
REPORT_OS_LIST=$( { echo ubuntu; echo debian; tail -n +2 "${INVENTORY_REPORT_FILE}" | cut -d'|' -f5; } | grep -E '^[a-z0-9-]+$' | sort -u)

for REPORT_OS in ${REPORT_OS_LIST}; do

  REPORT_EOL_FILE="${REPORT_WORK_DIR}/eol-${REPORT_OS}.json"
  REPORT_HTTP=$(reportDownload "https://endoflife.date/api/${REPORT_OS}.json" "${REPORT_EOL_FILE}")

  if [ "${REPORT_HTTP}" = 200 ] && jq -e 'type == "array" and length > 0' "${REPORT_EOL_FILE}" > /dev/null 2>&1; then
    fxOK "${REPORT_OS}"
  elif [ "${REPORT_HTTP}" = 404 ] && [ "${REPORT_OS}" != ubuntu ] && [ "${REPORT_OS}" != debian ]; then
    fxWarning "${REPORT_OS}: unknown to endoflife.date"
    rm -f "${REPORT_EOL_FILE}"
  else
    fxCatastrophicError "Can't read endoflife.date about ${REPORT_OS} (HTTP ${REPORT_HTTP})"
  fi
done


fxTitle "📦 Sury: the newest PHP build for each OS release..."
## every Ubuntu and Debian release with any support left, paid included: the dists Sury still
## updates give the newest build of each branch, the frozen ones (bullseye) say where they stopped
REPORT_SURY_DISTS=$(jq -r --arg today "$(date +%F)" '
  .[] | select(.codename != null)
  | select(.eol == false or ([.eol, .extendedSupport] | any(type == "string" and . >= $today)))
  | .codename | split(" ")[0] | ascii_downcase' \
  "${REPORT_WORK_DIR}/eol-ubuntu.json" "${REPORT_WORK_DIR}/eol-debian.json" | sort -u)

REPORT_SURY_FILE="${REPORT_WORK_DIR}/sury.txt"
REPORT_SURY_GZ="${REPORT_WORK_DIR}/sury.gz"
REPORT_SURY_MISSING=
> "${REPORT_SURY_FILE}"

for REPORT_DIST in ${REPORT_SURY_DISTS}; do

  REPORT_HTTP=$(reportDownload "https://packages.sury.org/php/dists/${REPORT_DIST}/main/binary-amd64/Packages.gz" "${REPORT_SURY_GZ}")

  if [ "${REPORT_HTTP}" = 404 ]; then
    fxInfo "${REPORT_DIST}: not served"
    REPORT_SURY_MISSING="${REPORT_SURY_MISSING} ${REPORT_DIST}"
    continue
  fi

  if [ "${REPORT_HTTP}" != 200 ] || ! gunzip -t "${REPORT_SURY_GZ}" 2> /dev/null; then
    fxCatastrophicError "Can't read Sury's ${REPORT_DIST} (HTTP ${REPORT_HTTP})"
  fi

  ## "jammy php8.1-cli 1:8.1.34-20+debsuryorg22.04.1+1": phpX.Y-cli owns /usr/bin/phpX.Y, the very
  ## package inventory-remote.sh asks dpkg about. Epoch and build tag are cut by the page, as there
  gunzip -c "${REPORT_SURY_GZ}" |
    awk -v dist="${REPORT_DIST}" '/^Package: /{p=$2} /^Version: / && p ~ /^php[0-9]+\.[0-9]+-cli$/{print dist, p, $2}' \
    >> "${REPORT_SURY_FILE}"

  fxOK "${REPORT_DIST}: $(grep -c "^${REPORT_DIST} " "${REPORT_SURY_FILE}") PHP branches"
done

if [ ! -s "${REPORT_SURY_FILE}" ]; then
  fxCatastrophicError "Not a single PHP build found on packages.sury.org"
fi


fxTitle "🧱 Building the page..."
jq -n \
  --arg built "$(date '+%F %H:%M %Z')" --arg date "$(date +%F)" \
  --arg csv_time "$(date -r "${INVENTORY_REPORT_FILE}" '+%F %H:%M %Z')" \
  --arg sury_missing "${REPORT_SURY_MISSING}" \
  '{built: $built, date: $date, csv_time: $csv_time, sury_missing: ($sury_missing | split(" ") | map(select(. != "")))}' \
  > "${REPORT_WORK_DIR}/meta.json"

##
## One <script type="text/plain"> per source, i.e. id="data-eol-ubuntu": base64, decoded by the page
##
function reportDataBlock()
{
  echo "<script type=\"text/plain\" id=\"data-$1\">$(base64 -w0 "$2")</script>"
}

{
  reportDataBlock csv "${INVENTORY_REPORT_FILE}"
  reportDataBlock meta "${REPORT_WORK_DIR}/meta.json"
  reportDataBlock php "${REPORT_WORK_DIR}/php.json"
  reportDataBlock sury "${REPORT_SURY_FILE}"
  for REPORT_EOL_FILE in "${REPORT_WORK_DIR}"/eol-*.json; do
    reportDataBlock "$(basename "${REPORT_EOL_FILE}" .json)" "${REPORT_EOL_FILE}"
  done
} > "${REPORT_WORK_DIR}/data.html"

mkdir -p "$(dirname "${REPORT_PAGE_FILE}")"
sed -e "/<!--DATA-->/{r ${REPORT_WORK_DIR}/data.html" -e 'd}' "${REPORT_TEMPLATE_FILE}" > "${REPORT_PAGE_FILE}"

if ! grep -q 'id="data-csv"' "${REPORT_PAGE_FILE}"; then
  fxCatastrophicError "${REPORT_PAGE_FILE} came out without the data"
fi

fxOK "${REPORT_PAGE_FILE}"
