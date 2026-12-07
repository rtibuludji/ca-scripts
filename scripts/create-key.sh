#!/bin/bash

#
# @author is. Redi Tibuludji
#
# usage: generate_key <ecdsa|mldsa> <256|384|521|44|65|87> <outfile> [encrypt]
# With "encrypt", openssl prompts for a passphrase and protects the key with AES-256
#
set -e

generate_key() {
    local type="$1" param="$2" out="$3" encrypt="${4:-}" curve
    local -a enc=()
    [ "${encrypt}" = "encrypt" ] && enc=(-aes256)

    case "${type}" in
        ecdsa)
            case "${param}" in
                256) curve=prime256v1 ;;
                384) curve=secp384r1 ;;
                521) curve=secp521r1 ;;
                *) echo "bad ECDSA length: ${param}" >&2; return 1 ;;
            esac
            openssl genpkey -algorithm EC \
                -pkeyopt ec_paramgen_curve:"${curve}" \
                -pkeyopt ec_param_enc:named_curve \
                "${enc[@]}" -out "${out}"
            ;;
        mldsa)
            openssl genpkey -algorithm "ML-DSA-${param}" \
                "${enc[@]}" -out "${out}"
            ;;
        *) echo "bad key type: ${type}" >&2; return 1 ;;
    esac
}