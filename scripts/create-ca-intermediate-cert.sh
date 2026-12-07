#!/bin/bash

#
# https://jamielinux.com/docs/openssl-certificate-authority/create-the-intermediate-pair.html
#
# Usage: create-ca-intermediate-cert.sh <CA_ID> <ecdsa|mldsa> <KEY_LENGTH>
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

CA_DIR="${CA_HOME}/${CA_ID}"

for f in root/openssl.cnf root/private/ca.key.pem root/certs/ca.cert.pem \
         intermediate/openssl.cnf intermediate/private/intermediate.key.pem
do
    if [ ! -f "${CA_DIR}/${f}" ]
    then
        echo -e "error: ${CA_DIR}/${f} not found, run the earlier setup steps first"
        exit 1
    fi
done

# ML-DSA signs the message directly: both configs must say default_md = default
if [ "${KEY_TYPE}" = "mldsa" ]
then
    for c in root/openssl.cnf intermediate/openssl.cnf
    do
        if ! grep -Eq '^\s*default_md\s*=\s*default\s*$' "${CA_DIR}/${c}"
        then
            echo -e "error: ML-DSA needs 'default_md = default' in ${CA_DIR}/${c}"
            exit 1
        fi
    done
fi

if [ -f "${CA_DIR}/intermediate/certs/intermediate.cert.pem" ]
then
    replace="n"
    read -erp "Intermediate CA certificate already exists. replace Y/n? " replace
    if [[ ${replace} == "Y" ]]
    then
        rm -f "${CA_DIR}/intermediate/certs/intermediate.cert.pem" \
              "${CA_DIR}/intermediate/certs/ca-chain.cert.pem"
    else
        echo -e "Cancel."
        exit 0
    fi
fi

echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"
days=3650
read -erp "Intermediate CA validity days (default 3650)? " days
days="${days:-3650}"
if ! [[ ${days} =~ ^[0-9]+$ ]] || [ "${days}" -lt 1 ]
then
    echo -e "error input: validity days must be a positive number"
    exit 1
fi

# -checkend exits 0 only if the cert will NOT expire within the given seconds
if ! openssl x509 -in "${CA_DIR}/root/certs/ca.cert.pem" -noout \
        -checkend $(( days * 86400 )) >/dev/null
then
    echo -e "error: root CA expires within ${days} days, choose a shorter validity"
    exit 1
fi

pushd "${CA_DIR}" >/dev/null
    echo "...Creating Intermediate CA CSR (${KEY_TYPE} ${KEY_PARAM}) - you will be asked for the intermediate key password, then a few data related to CA intermediate"
    echo "   Country, State and Organization must be the SAME as the root (policy_strict)"
    rm -f intermediate/csr/intermediate.csr.pem
    if ! openssl req -config intermediate/openssl.cnf -new \
            -key intermediate/private/intermediate.key.pem \
            -out intermediate/csr/intermediate.csr.pem
    then
        rm -f intermediate/csr/intermediate.csr.pem
        echo -e "error: CSR creation failed"
        exit 1
    fi

    # No -md: the digest comes from default_md in root/openssl.cnf
    echo "...Signing intermediate CA certificate by root CA - you will be asked for password for root CA private key ..."
    if ! openssl ca -config root/openssl.cnf -extensions v3_intermediate_ca \
            -days "${days}" -notext \
            -in intermediate/csr/intermediate.csr.pem \
            -out intermediate/certs/intermediate.cert.pem
    then
        rm -f intermediate/certs/intermediate.cert.pem
        echo -e "error: signing failed"
        exit 1
    fi

    echo "... Setting permissions"
    chmod 444 intermediate/certs/intermediate.cert.pem

    echo "... Verifying certificate"
    openssl x509 -noout -text \
        -in intermediate/certs/intermediate.cert.pem
    openssl verify -CAfile root/certs/ca.cert.pem \
        intermediate/certs/intermediate.cert.pem

    echo "... Creating CA chain"
    cat root/certs/ca.cert.pem \
        intermediate/certs/intermediate.cert.pem > intermediate/certs/ca-chain.cert.pem

    echo "... Setting permissions"
    chmod 444 intermediate/certs/ca-chain.cert.pem
popd >/dev/null
echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"
