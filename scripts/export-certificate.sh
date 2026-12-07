#!/bin/bash

#
# @author is. Redi Tibuludji
#
# Usage: export-cert.sh <CA_NAME> <ecdsa|mldsa> <CERT_NAME>
#
# Creates <CA_NAME>/<type>/intermediate/certs/<CERT_NAME>.tar containing
#   <CERT_NAME>.cert.pem, <CERT_NAME>.key.pem (still encrypted), ca-chain.cert.pem
# stored flat, so extracting does not recreate the intermediate/ directory tree.
#

# use to exit when the command exits with a non-zero status.
set -e

SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
CA_HOME="$(cd "${SOURCE_DIR}/.." && pwd)"

CA_NAME="${1:-}"
KEY_TYPE="${2:-}"
CERT_NAME="${3:-}"

KEY_TYPE="${KEY_TYPE,,}"
KEY_TYPE="${KEY_TYPE//-/}"

if [ -z "${CA_NAME}" ] || [ -z "${KEY_TYPE}" ] || [ -z "${CERT_NAME}" ]
then
    echo -e "usage: $0 <CA_NAME> <ecdsa|mldsa> <CERT_NAME>"
    exit 1
fi

case "${KEY_TYPE}" in
    ecdsa|mldsa) ;;
    *)
        echo -e "error input: type must be ecdsa or mldsa"
        exit 1
        ;;
esac

case "${CA_NAME}" in
    */*|.*)
        echo -e "error input: CA NAME must not contain '/' or start with '.'"
        exit 1
        ;;
esac

if ! [[ ${CERT_NAME} =~ ^[A-Za-z0-9._-]+$ ]] || [[ ${CERT_NAME} == .* ]]
then
    echo -e "error input: CERT NAME may only contain letters, digits, '.', '_' and '-'"
    exit 1
fi

# These names belong to the CA itself, not to an end-entity certificate
if [ "${CERT_NAME}" = "intermediate" ] || [ "${CERT_NAME}" = "ca-chain" ]
then
    echo -e "error input: CERT NAME [${CERT_NAME}] is reserved"
    exit 1
fi

# --transform below is a GNU tar feature (RHEL/Alma ship GNU tar)
if ! tar --version 2>/dev/null | grep -q 'GNU tar'
then
    echo -e "error: GNU tar is required"
    exit 1
fi

CA_ID="${CA_NAME}/${KEY_TYPE}"
INT_DIR="${CA_HOME}/${CA_ID}/intermediate"
TAR_FILE="${INT_DIR}/certs/${CERT_NAME}.tar"

if [ ! -d "${INT_DIR}" ]
then
    echo -e "error: CA [${CA_ID}] not found"
    exit 1
fi

for f in "certs/${CERT_NAME}.cert.pem" \
         "private/${CERT_NAME}.key.pem" \
         "certs/ca-chain.cert.pem"
do
    if [ ! -f "${INT_DIR}/${f}" ]
    then
        echo -e "Not exported: ${INT_DIR}/${f} not found"
        exit 1
    fi
done

echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"

if [ -f "${TAR_FILE}" ]
then
    replace="n"
    read -erp "${CERT_NAME}.tar already exists. replace Y/n? " replace
    if [[ ${replace} != "Y" ]]
    then
        echo -e "Exported to ${TAR_FILE} (unchanged)"
        exit 0
    fi
fi

# The archive contains a private key: owner-only, and no partial file on failure
umask 077
rm -f "${TAR_FILE}.tmp"
echo "Creating ${TAR_FILE} with private key, certificate ${CERT_NAME} and CA chain..."
if ! tar -cf "${TAR_FILE}.tmp" -C "${INT_DIR}" \
        --transform='s,^[a-z]*/,,' \
        "certs/${CERT_NAME}.cert.pem" \
        "private/${CERT_NAME}.key.pem" \
        "certs/ca-chain.cert.pem"
then
    rm -f "${TAR_FILE}.tmp"
    echo -e "error: export failed"
    exit 1
fi
mv -f "${TAR_FILE}.tmp" "${TAR_FILE}"
chmod 600 "${TAR_FILE}"

echo "Exported to ${TAR_FILE}:"
tar -tvf "${TAR_FILE}"

echo -e "-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-"