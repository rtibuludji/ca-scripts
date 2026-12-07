#!/bin/bash

#
# @author is. Redi Tibuludji
#
# Usage: create-cert.sh <CA_NAME> <ecdsa|mldsa> <CERT_NAME> [CERT_TYPE] [KEY_LENGTH]
#   CERT_TYPE  : server_cert (default) | usr_cert | any section of intermediate/openssl.cnf
#   KEY_LENGTH : ecdsa -> 256 | 384 | 521 (default 384)
#                mldsa -> 44  | 65  | 87  (default 65)
#
# The certificate is issued by <CA_NAME>/<type>/intermediate, and the leaf key
# uses the same algorithm as that CA tree.
#
set -e

SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
CA_HOME="$(cd "${SOURCE_DIR}/.." && pwd)"

source "${SOURCE_DIR}/create-key.sh"

CA_NAME="${1:-}"
KEY_TYPE="${2:-}"
CERT_NAME="${3:-}"
CERT_TYPE="${4:-server_cert}"
KEY_PARAM="${5:-}"

KEY_TYPE="${KEY_TYPE,,}"
KEY_TYPE="${KEY_TYPE//-/}"

if [ -z "${CA_NAME}" ] || [ -z "${KEY_TYPE}" ] || [ -z "${CERT_NAME}" ]
then
    echo -e "usage: $0 <CA_NAME> <ecdsa|mldsa> <CERT_NAME> [CERT_TYPE] [KEY_LENGTH]"
    exit 1
fi

case "${KEY_TYPE}" in
    ecdsa) KEY_PARAM="${KEY_PARAM:-384}" ;;
    mldsa) KEY_PARAM="${KEY_PARAM:-65}" ;;
esac

case "${KEY_TYPE}:${KEY_PARAM}" in
    ecdsa:256|ecdsa:384|ecdsa:521|mldsa:44|mldsa:65|mldsa:87) ;;
    *)
        echo -e "error input: unsupported key type/length [${KEY_TYPE} ${KEY_PARAM}]"
        echo -e "  ecdsa: 256 | 384 | 521"
        echo -e "  mldsa: 44 | 65 | 87"
        exit 1
        ;;
esac

case "${CA_NAME}" in
    */*|.*)
        echo -e "error input: CA NAME must not contain '/' or start with '.'"
        exit 1
        ;;
esac

# CERT_NAME becomes part of file names
if ! [[ ${CERT_NAME} =~ ^[A-Za-z0-9._-]+$ ]] || [[ ${CERT_NAME} == .* ]]
then
    echo -e "error input: CERT NAME may only contain letters, digits, '.', '_' and '-'"
    exit 1
fi

if ! [[ ${CERT_TYPE} =~ ^[A-Za-z0-9_]+$ ]]
then
    echo -e "error input: invalid CERT TYPE [${CERT_TYPE}]"
    exit 1
fi

CA_ID="${CA_NAME}/${KEY_TYPE}"
CA_DIR="${CA_HOME}/${CA_ID}"

for f in intermediate/openssl.cnf \
         intermediate/private/intermediate.key.pem \
         intermediate/certs/intermediate.cert.pem \
         intermediate/certs/ca-chain.cert.pem
do
    if [ ! -f "${CA_DIR}/${f}" ]
    then
        echo -e "error: ${CA_DIR}/${f} not found - does CA [${CA_ID}] exist and is it complete?"
        exit 1
    fi
done

# The extension section must exist in the intermediate config
if ! grep -Eq "^\[[[:space:]]*${CERT_TYPE}[[:space:]]*\]" "${CA_DIR}/intermediate/openssl.cnf"
then
    echo -e "error: section [ ${CERT_TYPE} ] not found in ${CA_DIR}/intermediate/openssl.cnf"
    exit 1
fi

# ML-DSA signs the message directly: the config must say default_md = default
if [ "${KEY_TYPE}" = "mldsa" ] && \
   ! grep -Eq '^\s*default_md\s*=\s*default\s*$' "${CA_DIR}/intermediate/openssl.cnf"
then
    echo -e "error: ML-DSA needs 'default_md = default' in ${CA_DIR}/intermediate/openssl.cnf"
    exit 1
fi

echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"
days=375
read -erp "Cert validity days (default 375)? " days
days="${days:-375}"
if ! [[ ${days} =~ ^[0-9]+$ ]] || [ "${days}" -lt 1 ]
then
    echo -e "error input: validity days must be a positive number"
    exit 1
fi

# -checkend exits 0 only if the cert will NOT expire within the given seconds
if ! openssl x509 -in "${CA_DIR}/intermediate/certs/intermediate.cert.pem" -noout \
        -checkend $(( days * 86400 )) >/dev/null
then
    echo -e "error: the intermediate CA expires within ${days} days, choose a shorter validity"
    exit 1
fi

pushd "${CA_DIR}" >/dev/null

    if [ ! -f "intermediate/private/${CERT_NAME}.key.pem" ]
    then
        echo -e "... Creating private key (${KEY_TYPE} ${KEY_PARAM}) - you will be asked to provide password for new key"
        if ! generate_key "${KEY_TYPE}" "${KEY_PARAM}" \
                "intermediate/private/${CERT_NAME}.key.pem" encrypt
        then
            rm -f "intermediate/private/${CERT_NAME}.key.pem"
            echo -e "error: key generation failed"
            exit 1
        fi
        echo -e "... Setting permissions"
        chmod 400 "intermediate/private/${CERT_NAME}.key.pem"
    fi

    if [ ! -f "intermediate/csr/${CERT_NAME}.csr.pem" ]
    then
        echo -e "... Generating certificate signing request - you will be asked for few data related to certificate"
        # No -sha256: the digest comes from default_md in intermediate/openssl.cnf
        if ! openssl req -config "intermediate/openssl.cnf" \
                -key "intermediate/private/${CERT_NAME}.key.pem" \
                -new -out "intermediate/csr/${CERT_NAME}.csr.pem"
        then
            rm -f "intermediate/csr/${CERT_NAME}.csr.pem"
            echo -e "error: CSR creation failed"
            exit 1
        fi
    fi

    if [ ! -f "intermediate/certs/${CERT_NAME}.cert.pem" ]
    then
        echo -e "... Signing CSR by intermediate CA [${CA_ID}] - you will be asked for password to intermediate CA private key"
        # No -md here either
        if ! openssl ca -config "intermediate/openssl.cnf" \
                -extensions "${CERT_TYPE}" -days "${days}" -notext \
                -in "intermediate/csr/${CERT_NAME}.csr.pem" \
                -out "intermediate/certs/${CERT_NAME}.cert.pem"
        then
            rm -f "intermediate/certs/${CERT_NAME}.cert.pem"
            echo -e "error: signing failed"
            exit 1
        fi
        echo -e "... Setting permissions"
        chmod 444 "intermediate/certs/${CERT_NAME}.cert.pem"
    fi

    echo -e "... Verifying certificate..."
    openssl x509 -noout -text \
        -in "intermediate/certs/${CERT_NAME}.cert.pem"
    openssl verify -CAfile "intermediate/certs/ca-chain.cert.pem" \
        "intermediate/certs/${CERT_NAME}.cert.pem"

popd >/dev/null

echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"