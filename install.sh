#!/bin/bash

#
# @author is. Redi Tibuludji
#
# installation scripts to destination installation directory ${CA_HOME}
#

# use to exit when the command exits with a non-zero status.
set -e

SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"

# source (relative to SOURCE_DIR) : destination (relative to CA_HOME)
CONF_MAP=(
    "conf/openssl-ca-root-template.cnf:conf/openssl-ca-root-template.cnf"
    "conf/openssl-ca-intermediate-template.cnf:conf/openssl-ca-intermediate-template.cnf"
)

# installed executable (755) and sourced-only (644), all from SOURCE_DIR/scripts
EXEC_SCRIPTS=(
    create-ca.sh
    create-ca-root-key.sh
    create-ca-root-cert.sh
    create-ca-intermediate-key.sh
    create-ca-intermediate-cert.sh
    create-certificate.sh
    export-certificate.sh
)
LIB_SCRIPTS=(
    create-key.sh
)

# ---------------------------------------------------------------------------
# Preflight: check everything BEFORE anything is deleted or created
# ---------------------------------------------------------------------------

if ! command -v openssl >/dev/null 2>&1
then
    echo -e "error: openssl not found in PATH"
    exit 1
fi

missing=0
for pair in "${CONF_MAP[@]}"
do
    if [ ! -f "${SOURCE_DIR}/${pair%%:*}" ]
    then
        echo -e "error: missing ${SOURCE_DIR}/${pair%%:*}"
        missing=1
    fi
done
for s in "${EXEC_SCRIPTS[@]}" "${LIB_SCRIPTS[@]}"
do
    if [ ! -f "${SOURCE_DIR}/scripts/${s}" ]
    then
        echo -e "error: missing ${SOURCE_DIR}/scripts/${s}"
        missing=1
    fi
done
[ "${missing}" -eq 0 ] || exit 1

# ---------------------------------------------------------------------------
# Destination directory
# ---------------------------------------------------------------------------

read -erp "please enter the directory for install the CA: " CA_HOME
if [ -z "${CA_HOME}" ]
then
    echo -e "error input: destination directory is empty"
    exit 1
fi

CA_HOME="${CA_HOME/#\~/${HOME}}"            # read does not expand ~
CA_HOME="$(realpath -m -- "${CA_HOME}")"    # absolute, no trailing slash, no ..

# The directory may be deleted below, so refuse anything that looks like a system or home directory
case "${CA_HOME}" in
    /|/bin|/boot|/dev|/etc|/home|/lib|/lib64|/opt|/proc|/root|/run|/sbin|/srv|/sys|/tmp|/usr|/var|"${HOME}")
        echo -e "error input: refusing to use [${CA_HOME}] as the CA directory"
        exit 1
        ;;
esac

# Never delete the directory this installer runs from
case "${SOURCE_DIR}/" in
    "${CA_HOME}/"*)
        echo -e "error input: the CA directory must not be, or contain, the installer directory ${SOURCE_DIR}"
        exit 1
        ;;
esac

if [ -d "${CA_HOME}" ]
then
    ANSWER="n"
    echo -e "directory [${CA_HOME}] already exists."
    echo -e "  Y = delete EVERYTHING in it (all CAs and their private keys), then install fresh"
    echo -e "  u = update scripts and conf only, keep the existing CAs"
    read -erp "Choose [Y/u/n] (default n): " ANSWER
    case "${ANSWER}" in
        Y)
            rm -rf "${CA_HOME:?}"
            ;;
        u)
            ;;
        *)
            echo -e "Cancel."
            exit 0
            ;;
    esac
fi

mkdir -p "${CA_HOME}/scripts" "${CA_HOME}/conf"

# ---------------------------------------------------------------------------
# Install
# ---------------------------------------------------------------------------

for pair in "${CONF_MAP[@]}"
do
    cp -f "${SOURCE_DIR}/${pair%%:*}" "${CA_HOME}/${pair#*:}"
done

for s in "${EXEC_SCRIPTS[@]}"
do
    install -m 755 "${SOURCE_DIR}/scripts/${s}" "${CA_HOME}/scripts/${s}"
done

for s in "${LIB_SCRIPTS[@]}"
do
    install -m 644 "${SOURCE_DIR}/scripts/${s}" "${CA_HOME}/scripts/${s}"
done

echo -e "Installed to ${CA_HOME}"

# ---------------------------------------------------------------------------
# Optional default CA
# ---------------------------------------------------------------------------

DEFAULT="n"
read -erp "Create a default CA now (type Y to confirm)? " DEFAULT
if [[ ${DEFAULT} == "Y" ]]
then
    DEFAULT_CA_NAME="default"
    read -erp "CA name (default: default): " DEFAULT_CA_NAME
    DEFAULT_CA_NAME="${DEFAULT_CA_NAME:-default}"

    if openssl genpkey -algorithm ML-DSA-65 >/dev/null 2>&1
    then
        "${CA_HOME}/scripts/create-ca.sh" "${DEFAULT_CA_NAME}" dual 384 65
    else
        echo -e "ML-DSA is not supported by $(openssl version) (OpenSSL 3.5+ required)."
        FALLBACK="n"
        read -erp "Create the ECDSA P-384 CA only (type Y to confirm)? " FALLBACK
        if [[ ${FALLBACK} == "Y" ]]
        then
            "${CA_HOME}/scripts/create-ca.sh" "${DEFAULT_CA_NAME}" ecdsa 384
        fi
    fi
fi