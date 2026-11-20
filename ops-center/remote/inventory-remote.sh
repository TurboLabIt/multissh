#!/usr/bin/env bash
## https://github.com/TurboLabIt/bash-fx
if [ -z "$(command -v curl)" ]; then sudo apt update && sudo apt install curl -y; fi
source <(curl -s https://raw.githubusercontent.com/TurboLabIt/bash-fx/main/bash-fx.sh)
## bash-fx is ready


## The report is left here for local/inventory-post-exec.sh to scp back: the two
## scripts run on different machines, so this path is repeated there and must match
INVENTORY_REMOTE_DIR=/var/log/turbolab.it/
INVENTORY_REMOTE_FILE="${INVENTORY_REMOTE_DIR}ops-center-inventory.csv"

mkdir -p "${INVENTORY_REMOTE_DIR}"
> "${INVENTORY_REMOTE_FILE}"


##
## Append one field to the report. The LAST field of the row must pass a non-empty
## third argument: without it the row ends with a separator, i.e. one field more
## than the header has.
##
function addToReport()
{
  local PARAM_NAME="$1"
  local PARAM_VALUE="$2"
  local NO_PIPE="$3"

  echo "${PARAM_NAME}: ${PARAM_VALUE}"
  echo -n "${PARAM_VALUE}" >> "${INVENTORY_REMOTE_FILE}"

  if [ -z "${NO_PIPE}" ]; then
    echo -n "|" >> "${INVENTORY_REMOTE_FILE}"
  fi
}


##
## Y when the path is there, N when it isn't
##
function reportFlag()
{
  local PARAM_NAME="$1"
  local NO_PIPE="$3"

  if [ -e "$2" ]; then
    addToReport "${PARAM_NAME}" 'Y' "${NO_PIPE}"
  else
    addToReport "${PARAM_NAME}" 'N' "${NO_PIPE}"
  fi
}


fxTitle "📒 Collecting..."

## report date
addToReport 'coll_date' "$(date +%F)"

## hostname
addToReport 'hostname' "$(hostname)"

## Linux distribution name and version
addToReport 'os' "$(. /etc/os-release 2>/dev/null && echo "${ID}")"
addToReport 'os_version' "$(. /etc/os-release 2>/dev/null && echo "${VERSION_ID}")"

## Kernel release, i.e. "6.8.0-87-generic", kept whole: on Ubuntu and Debian the number
## in the middle is the update, the only part which tells two hosts on "6.8.0" apart.
## It's the RUNNING kernel: a newer one, installed but not booted yet, doesn't show up
addToReport 'kernel' "$(uname -r)"

## SSH version
addToReport 'ssh_version' "$(ssh -V 2>&1 | sed 's/ .*//')"

## nginx version. "nginx -v" reports on stderr, so 2>&1 or there'd be nothing to read
INVENTORY_NGINX_VERSION=$(nginx -v 2>&1 | grep -oE '[0-9]+(\.[0-9]+)+' | head -1)
addToReport 'nginx_version' "${INVENTORY_NGINX_VERSION}"

## MySQL/MariaDB. mysqld is the SERVER, which is the interesting one and is what root
## finds in /usr/sbin; the client only gets asked when there is no server on the host.
## MariaDB's client says "Ver 15.1 Distrib 10.11.6-MariaDB": 15.1 is the client protocol
## and would be a lie in this column, so of the two it's the LAST one which counts. The
## packaging tail ("-0ubuntu0.22.04.1") goes, "-MariaDB" stays: it says what this really is
INVENTORY_MYSQL_RAW=$(mysqld --version 2>/dev/null || mysql --version 2>/dev/null)
INVENTORY_MYSQL_VERSION=$(echo "${INVENTORY_MYSQL_RAW}" | grep -oE '(Distrib|Ver) [0-9][^ ,]*' | tail -1 | sed -E 's/^(Distrib|Ver) //; s/^([0-9.]+(-MariaDB)?).*/\1/')
addToReport 'mysql_version' "${INVENTORY_MYSQL_VERSION}"

## PHP versions, i.e. "8.1.34-14, 8.4.28-2": the version of the package which owns each
## CLI binary (php8.1, php8.4), revision after the dash included. That revision is a patch
## level the binary itself knows nothing about: sury's 8.1.34-1 and 8.1.34-14 both say
## "8.1.34". The epoch ("1:7.4.33-37") goes, and so does everything from the first "+",
## i.e. sury's build tag ("+ubuntu22.04.1+deb.sury.org+1", "+debsuryorg22.04.1+php+1").
## Ubuntu's own builds have no "+" and stay whole ("8.1.2-1ubuntu2.27"). On a host with
## no PHP the glob stays as it is, dpkg owns no such path, and the column stays empty.
## "sed -z" joins the lines: it swaps the newlines for ", " instead of splitting on a
## comma, so a value carrying one of its own can't turn into two entries
INVENTORY_PHP_VERSIONS=$(
  dpkg-query -S /usr/bin/php[0-9]* 2>/dev/null | cut -d: -f1 |
    xargs -r dpkg-query -W -f='${Version}\n' 2>/dev/null |
    sed -E 's/^[0-9]+://; s/\+.*//' | sort -uV | sed -z 's/\n/, /g; s/, $//'
)
addToReport 'php_versions' "${INVENTORY_PHP_VERSIONS}"

## which TurboLabIt stack is on board
reportFlag 'zzfirewall' /usr/local/turbolab.it/zzfirewall/

## webstackup counts as installed only when it's both cloned AND configured
if [ -d /usr/local/turbolab.it/webstackup/ ] && [ -f /etc/turbolab.it/webstackup.conf ]; then
  addToReport 'webstackup' 'Y'
else
  addToReport 'webstackup' 'N'
fi

## What's being served, i.e. "html, my-app, private_generics": the first level of
## /var/www, folders only. -xtype d so that a site symlinked in from elsewhere still
## counts as one. The last field of the row: no trailing separator
INVENTORY_WWW_DIRS=$(find /var/www/ -mindepth 1 -maxdepth 1 -xtype d -printf '%f\n' 2>/dev/null | sort | sed -z 's/\n/, /g; s/, $//')
addToReport '/var/www' "${INVENTORY_WWW_DIRS}" no-pipe

echo ""
fxOK "${INVENTORY_REMOTE_FILE}"
