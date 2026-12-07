#!/bin/bash

#
# @author is. Redi Tibuludji
#
# Usage: create-ca.sh <CA_NAME> [ecdsa|mldsa KEY_LENGTH]
#        create-ca.sh <CA_NAME> dual [ECDSA_LEN] [MLDSA_SET]
#   ecdsa : 256 | 384 | 521   (P-256 / P-384 / P-521)
#   mldsa : 44  | 65  | 87    (ML-DSA-44 / -65 / -87)
#   dual  : creates two independent CAs, <CA_NAME>-ecdsa and <CA_NAME>-mldsa
#
# With no key arguments, you are asked interactively.
#
set -e


SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
CA_HOME="$(cd "${SOURCE_DIR}/.." && pwd)"

# lower-case and strip dashes: "ML-DSA" -> "mldsa"
normalize_type() {
    local t="${1,,}"
    echo "${t//-/}"
}

validate_key() {
    local type="$1" param="$2"
    case "${type}:${param}" in
        ecdsa:256|ecdsa:384|ecdsa:521)
            ;;
        mldsa:44|mldsa:65|mldsa:87)
            if ! openssl genpkey -algorithm "ML-DSA-${param}" >/dev/null 2>&1
            then
                echo -e "error input: ML-DSA-${param} not supported by $(openssl version) (OpenSSL 3.5+ required)"
                exit 1
            fi
            ;;
        *)
            echo -e "error input: unsupported key type/length [${type} ${param}]"
            echo -e "  ecdsa: 256 | 384 | 521"
            echo -e "  mldsa: 44 | 65 | 87"
            exit 1
            ;;
    esac
}

# Sets globals KEY_TYPE and KEY_PARAM
choose_key() {
    local label="$1" choice

    echo "Key algorithm for ${label}:"
    echo "  1) ECDSA"
    echo "  2) ML-DSA (post-quantum, requires OpenSSL 3.5+)"
    echo "  3) DUAL: seperate ECDSA and ML-DSA CAs"
    read -erp "Choose [1-3] (default 1): " choice

    case "${choice:-1}" in
        1|3)
            echo "ECDSA curve:"
            echo "  1) P-256 (256)"
            echo "  2) P-384 (384)"
            echo "  3) P-521 (521)"
            read -erp "Choose [1-3] (default 2): " choice
            case "${choice_ec:-2}" in
                1) KEY_PARAM=256 ;;
                2) KEY_PARAM=384 ;;
                3) KEY_PARAM=521 ;;
                *) echo -e "error input: invalid curve choice"; exit 1 ;;
            esac
            KEY_TYPE=ecdsa
            KEY_PARAM=${EC_LEN}
            [ "${choice:-1}" = "3" ] && KEY_TYPE=dual
            ;;&
        2|3)
            KEY_TYPE=mldsa
            echo "ML-DSA parameter set:"
            echo "  1) ML-DSA-44 (NIST level 2)"
            echo "  2) ML-DSA-65 (NIST level 3)"
            echo "  3) ML-DSA-87 (NIST level 5)"
            read -erp "Choose [1-3] (default 2): " choice
            case "${choice_ml:-2}" in
                1) KEY_PARAM=44 ;;
                2) KEY_PARAM=65 ;;
                3) KEY_PARAM=87 ;;
                *) echo -e "error input: invalid ML-DSA choice"; exit 1 ;;
            esac
            if [ "${choice}" = "2" ]
            then
                KEY_TYPE=mldsa
                KEY_PARAM="${ML_LEN}"
            fi            
            ;;
        *)
            echo -e "error input: invalid algorithm choice"
            exit 1
            ;;
    esac

    validate_key "${KEY_TYPE}" "${KEY_PARAM}"
}

# ---------------------------------------------------------------------------
# Input checks
# ---------------------------------------------------------------------------

CA_NAME="${1:-}"
if [ -z "${CA_NAME}" ]
then
    echo -e "error input: CA NAME is not set or empty"
    echo -e "usage: $0 <CA_NAME> [ecdsa|mldsa KEY_LENGTH | dual [ECDSA_LEN] [MLDSA_SET]]"
    exit 1
fi

case "${CA_NAME}" in
    */*|.*)
        echo -e "error input: CA NAME must not contain '/' or start with '.'"
        exit 1
        ;;
esac

# ---------------------------------------------------------------------------
# Resolve key selection (before anything is deleted or created)
# ---------------------------------------------------------------------------

EC_LEN="${3:-384}"
ML_LEN="${4:-65}"

if [ -n "${2:-}" ]
then
    KEY_TYPE="$(normalize_type "$2")"
    [ "${KEY_TYPE}" = "hybrid" ] && KEY_TYPE=dual

    if [ "${KEY_TYPE}" = "dual" ]
    then
        EC_LEN="${3:-384}"
        ML_LEN="${4:-65}"
    else
        if [ -z "${3:-}" ]
        then
            echo -e "error input: KEY_TYPE and KEY_LENGTH must be given together"
            exit 1
        fi
        KEY_PARAM="$3"
    fi
else
    if [ ! -t 0 ]
    then
        echo -e "error input: no terminal for interactive choice, pass KEY_TYPE and KEY_LENGTH"
        exit 1
    fi
    choose_key
fi

# ---------------------------------------------------------------------------
# Dual mode: <CA_NAME>/ecdsa and <CA_NAME>/mldsa
# ---------------------------------------------------------------------------

if [ "${KEY_TYPE}" = "dual" ]
then
    validate_key ecdsa "${EC_LEN}"
    validate_key mldsa "${ML_LEN}"

    EXISTING=""
    for t in ecdsa mldsa
    do
        [ -d "${CA_HOME}/${CA_NAME}/${t}" ] && EXISTING="${EXISTING} ${CA_NAME}/${t}"
    done

    if [ -n "${EXISTING}" ] && [ "${CA_FORCE_DELETE:-}" != "Y" ]
    then
        DELETE='n'
        read -erp "Already defined:${EXISTING} - delete all the contents (type Y to confirm)? " DELETE
        if [[ ${DELETE} != 'Y' ]]
        then
            echo -e "Setup Cancel..."
            exit 0
        fi
    fi

    SELF="${SOURCE_DIR}/$(basename "${BASH_SOURCE[0]}")"
    export CA_FORCE_DELETE=Y
    "${SELF}" "${CA_NAME}" ecdsa "${EC_LEN}"
    "${SELF}" "${CA_NAME}" mldsa "${ML_LEN}"
    exit 0
fi

# ---------------------------------------------------------------------------
# Single CA: <CA_NAME>/<type>
# ---------------------------------------------------------------------------

validate_key "${KEY_TYPE}" "${KEY_PARAM}"

CA_ID="${CA_NAME}/${KEY_TYPE}"          # passed to the sub-scripts
CA_DIR="${CA_HOME}/${CA_ID}"

if [ -d "${CA_DIR}" ]
then
    if [ "${CA_FORCE_DELETE:-}" != "Y" ]
    then
        DELETE='n'
        read -erp "CA [${CA_ID}] already define, delete all the contents (type Y to confirm)? " DELETE
        if [[ ${DELETE} != 'Y' ]]
        then
            echo -e "Setup Cancel..."
            exit 0
        fi
    fi
    rm -rf "${CA_DIR:?}"
fi

echo -e "Key : ${KEY_TYPE} ${KEY_PARAM}"

mkdir -p "${CA_DIR}"

echo -e "Setup CA [${CA_ID}] root ..."
    mkdir "${CA_DIR}/root"

    pushd "${CA_DIR}/root" >/dev/null
        echo "... Creating root directories"
        mkdir certs crl newcerts private

        echo "... Setting permission"
        chmod 700 private

        echo "... Creating index file"
        touch index.txt

        echo "... Creating serial file"
        echo 1000 > serial

        echo '... Copying OpenSSL configuration'
        cp "${CA_HOME}/conf/openssl-ca-root-template.cnf" openssl.cnf
        sed -i "s#CA_HOME/root#${CA_DIR}/root#g" openssl.cnf

        # ML-DSA is a pure signature scheme: no external digest
        if [ "${KEY_TYPE}" = "mldsa" ]
        then
            sed -i 's/^\s*default_md\s*=.*/default_md = default/' openssl.cnf
        fi
    popd >/dev/null

    "${CA_HOME}/scripts/create-ca-root-key.sh"  "${CA_ID}" "${KEY_TYPE}" "${KEY_PARAM}"
    "${CA_HOME}/scripts/create-ca-root-cert.sh" "${CA_ID}" "${KEY_TYPE}" "${KEY_PARAM}"


echo -e "Setup CA [${CA_ID}] intermediate ..."
    mkdir "${CA_DIR}/intermediate"

    pushd "${CA_DIR}/intermediate" >/dev/null
        echo '... Creating intermediate directories'
        mkdir certs crl csr newcerts private

        echo '... Setting permission'
        chmod 700 private

        echo '... Creating index file'
        touch index.txt

        echo '... Creating serial file'
        echo 1000 > serial

        echo '... Creating crlnumber file'
        echo 1000 > crlnumber

        echo '... Copying OpenSSL configuration'
        cp "${CA_HOME}/conf/openssl-ca-intermediate-template.cnf" openssl.cnf
        sed -i "s#CA_HOME/intermediate#${CA_DIR}/intermediate#g" openssl.cnf

        if [ "${KEY_TYPE}" = "mldsa" ]
        then
            sed -i 's/^\s*default_md\s*=.*/default_md = default/' openssl.cnf
        fi
    popd >/dev/null

    "${CA_HOME}/scripts/create-ca-intermediate-key.sh"  "${CA_ID}" "${KEY_TYPE}" "${KEY_PARAM}"
    "${CA_HOME}/scripts/create-ca-intermediate-cert.sh" "${CA_ID}" "${KEY_TYPE}" "${KEY_PARAM}"