#!/bin/bash

#
# https://jamielinux.com/docs/openssl-certificate-authority/create-the-root-pair.html
#

# Usage: create-ca-root-key.sh <CA_ID> <ecdsa|mldsa> <KEY_LENGTH>
#   CA_ID is <CA_NAME>/<type>, as passed by create-ca.sh
#
SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
CA_HOME="$(cd "${SOURCE_DIR}/.." && pwd)"

source "${SOURCE_DIR}/create-key.sh"

CA_ID="${1:-}"
KEY_TYPE="${2:-}"
KEY_PARAM="${3:-}"

if [ -z "${CA_ID}" ] || [ -z "${KEY_TYPE}" ] || [ -z "${KEY_PARAM}" ]
then
    echo -e "usage: $0 <CA_ID> <ecdsa|mldsa> <KEY_LENGTH>"
    exit 1
fi

case "${KEY_TYPE}:${KEY_PARAM}" in
    ecdsa:256|ecdsa:384|ecdsa:521|mldsa:44|mldsa:65|mldsa:87) ;;
    *)
        echo -e "error input: unsupported key type/length [${KEY_TYPE} ${KEY_PARAM}]"
        exit 1
        ;;
esac

ROOT_DIR="${CA_HOME}/${CA_ID}/root"
KEY_FILE="${ROOT_DIR}/private/ca.key.pem"

if [ ! -d "${ROOT_DIR}/private" ]
then
    echo -e "error: ${ROOT_DIR}/private does not exist, run create-ca.sh first"
    exit 1
fi

if [ -f "${KEY_FILE}" ]
then
    replace="n"
    read -erp "Root CA private key already exists. replace Y/n? " replace
    if [[ ${replace} == "Y" ]]
    then
        rm -f "${KEY_FILE}"
    else
        echo -e "Cancel."
        exit 0
    fi
fi

echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"
pushd "${ROOT_DIR}" >/dev/null
    echo "... Creating Root CA private key ca.key.pem (${KEY_TYPE} ${KEY_PARAM}) - you will be asked for password for new key"
    if ! generate_key "${KEY_TYPE}" "${KEY_PARAM}" private/ca.key.pem encrypt
    then
        rm -f private/ca.key.pem        # no partial key left behind
        echo -e "error: key generation failed"
        exit 1
    fi

    echo "... Setting permissions"
    chmod 400 private/ca.key.pem
popd >/dev/null
echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"