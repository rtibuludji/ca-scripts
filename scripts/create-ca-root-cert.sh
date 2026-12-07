#!/bin/bash

#
# https://jamielinux.com/docs/openssl-certificate-authority/create-the-root-pair.html
#

# Usage: create-ca-root-cert.sh <CA_ID> <ecdsa|mldsa> <KEY_LENGTH>
#   CA_ID is <CA_NAME>/<type>, as passed by create-ca.sh
#
set -e
SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
CA_HOME="$(cd "${SOURCE_DIR}/.." && pwd)"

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
CERT_FILE="${ROOT_DIR}/certs/ca.cert.pem"

if [ ! -f "${KEY_FILE}" ]
then
    echo -e "error: ${KEY_FILE} not found, run create-ca-root-key.sh first"
    exit 1
fi

if [ ! -f "${ROOT_DIR}/openssl.cnf" ]
then
    echo -e "error: ${ROOT_DIR}/openssl.cnf not found, run create-ca.sh first"
    exit 1
fi

# ML-DSA signs the message directly. A fixed digest such as sha256 in the
# config would make 'openssl req' fail or sign incorrectly, so refuse early.
if [ "${KEY_TYPE}" = "mldsa" ] && \
   ! grep -Eq '^\s*default_md\s*=\s*default\s*$' "${ROOT_DIR}/openssl.cnf"
then
    echo -e "error: ML-DSA needs 'default_md = default' in ${ROOT_DIR}/openssl.cnf"
    exit 1
fi

if [ -f "${CERT_FILE}" ]
then
    replace="n"
    read -erp "Root CA certificate already exists. replace Y/n? " replace
    if [[ ${replace} == "Y" ]]
    then
        rm -f "${CERT_FILE}"
    else
        echo -e "Cancel."
        exit 0
    fi
fi

echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"
days=7300
read -erp "Root CA validity days (default 7300)? " days
days="${days:-7300}"
if ! [[ ${days} =~ ^[0-9]+$ ]] || [ "${days}" -lt 1 ]
then
    echo -e "error input: validity days must be a positive number"
    exit 1
fi

pushd "${ROOT_DIR}" >/dev/null
    echo "... Creating root CA certificate (${KEY_TYPE} ${KEY_PARAM}) - you will be asked for the key password, then a few data related to CA"

    # No -sha256 here: the digest comes from default_md in openssl.cnf
    # (sha256/384/512 for ECDSA, "default" for ML-DSA), set by create-ca.sh.
    if ! openssl req -config openssl.cnf \
            -key private/ca.key.pem \
            -new -x509 -days "${days}" -extensions v3_ca \
            -out certs/ca.cert.pem
    then
        rm -f certs/ca.cert.pem        # no partial certificate left behind
        echo -e "error: certificate creation failed"
        exit 1
    fi

    echo '... Setting permissions'
    chmod 444 certs/ca.cert.pem

    echo "... Verifying certificate"
    openssl x509 -noout -text -in certs/ca.cert.pem
popd >/dev/null
echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"