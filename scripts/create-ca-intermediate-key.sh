#!/bin/bash

#
# https://jamielinux.com/docs/openssl-certificate-authority/create-the-intermediate-pair.html
#

# Usage: create-ca-intermediate-key.sh <CA_ID> <ecdsa|mldsa> <KEY_LENGTH>
#   CA_ID is <CA_NAME>/<type>, as passed by create-ca.sh
#
set -e

SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
CA_HOME="$(cd "${SOURCE_DIR}/.." && pwd)"

source "${SOURCE_DIR}/lib-keygen.sh"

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

INT_DIR="${CA_HOME}/${CA_ID}/intermediate"
KEY_FILE="${INT_DIR}/private/intermediate.key.pem"

if [ ! -d "${INT_DIR}/private" ]
then
    echo -e "error: ${INT_DIR}/private does not exist, run create-ca.sh first"
    exit 1
fi

if [ -f "${KEY_FILE}" ]
then
    replace="n"
    read -erp "Intermediate CA private key already exists. replace Y/n? " replace
    if [[ ${replace} == "Y" ]]
    then
        rm -f "${KEY_FILE}"
    else
        echo -e "Cancel."
        exit 0
    fi
fi

echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"
pushd "${INT_DIR}" >/dev/null
    echo "... Creating Intermediate CA private key intermediate.key.pem (${KEY_TYPE} ${KEY_PARAM}) - you will be asked for password for new key"
    if ! generate_key "${KEY_TYPE}" "${KEY_PARAM}" private/intermediate.key.pem encrypt
    then
        rm -f private/intermediate.key.pem      # no partial key left behind
        echo -e "error: key generation failed"
        exit 1
    fi

    echo "... Setting permissions"
    chmod 400 private/intermediate.key.pem
popd >/dev/null
echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"