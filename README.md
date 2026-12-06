# OpenSSL CA Scripts

Bash helpers for creating a small OpenSSL root CA, intermediate CA, and leaf
certificates. The layout and configuration are based on
[Jamie Nguyen's OpenSSL CA guide](https://jamielinux.com/docs/openssl-certificate-authority/).

> **Important:** This repository is a basic demonstration, not a production CA.
> OpenSSL itself describes `openssl ca` as a sample application; it has no
> database locking and is not designed for concurrent or high-volume issuance.
> Review the limitations below before using these scripts with real identities
> or services.

## Current Algorithm Support

The scripts currently generate RSA keys only: 4096-bit root and intermediate
keys, and 2048-bit leaf keys. They also explicitly request SHA-256 in the
certificate and CSR workflows. There is no algorithm-selection option, and
these scripts do not currently support post-quantum cryptography (PQC).

PQC migration should focus on **ML-DSA** for certificate and CSR signatures.
**ML-KEM** is a key-encapsulation mechanism, not a signing algorithm, so it
cannot replace a CA signing key. OpenSSL added ML-DSA and ML-KEM support in
OpenSSL 3.5, but upgrading OpenSSL alone will not make this repository PQC-ready:
the scripts, signature options, key-usage extensions, and relying-party
compatibility all need to be tested. The development environment used for this
review has OpenSSL 3.3.2 and does not expose either algorithm.

See [PQC migration recommendations](#pqc-migration-recommendations) for a
practical rework outline.

## Requirements

- Bash
- OpenSSL (the current RSA-based flow uses `openssl req`, `openssl ca`, and
	`openssl verify`)
- `tar` for certificate export

Check which OpenSSL build is used by your shell with `openssl version -a`.
Algorithm availability can vary by OpenSSL version, providers, and build
configuration.

## Install

Run the installer from a checkout of this repository:

```bash
chmod +x install.sh
./install.sh
```

Enter a **new, dedicated directory** when prompted, for example
`$HOME/.local/ca-scripts`. The installer asks whether to create a CA named
`default`; answer `n` if you want to create a named CA in the next step.

Take care with an existing destination: answering `Y` to the installer's
cleanup prompt recursively removes that directory before installing. Do not
point it at a directory containing files you need.

Optionally add the installed scripts to your current shell's `PATH`:

```bash
export CA_HOME="$HOME/.local/ca-scripts"
export PATH="$CA_HOME/scripts:$PATH"
```

Set `CA_HOME` to the installation directory you chose. Add those lines to your
shell profile if you want them in future sessions.

## Create a CA

Create a root and intermediate CA named `development`:

```bash
setup-ca.sh development
```

The scripts prompt for private-key passphrases, certificate validity, and
distinguished-name fields. Store the passphrases securely. The CA directory is
created beneath the install directory:

```text
$CA_HOME/development/
	root/
		certs/ca.cert.pem
		private/ca.key.pem
	intermediate/
		certs/intermediate.cert.pem
		certs/ca-chain.cert.pem
		private/intermediate.key.pem
```

The private directories are restricted by the scripts, but filesystem
permissions are not a substitute for protected backups or secure key custody.

## Issue and Export a Certificate

Issue a leaf certificate using the `server_cert` profile:

```bash
create-certificate.sh development app01 server_cert
```

The third argument is an OpenSSL extension-section name. The included profiles
are `server_cert` and `usr_cert`; omitting the argument defaults to
`server_cert`. The script prompts for validity and CSR subject fields.

To package the certificate, private key, and CA chain:

```bash
export-certificate.sh development app01
```

The resulting archive is
`$CA_HOME/development/intermediate/certs/app01.tar`. It contains a private key;
handle and transfer it as secret material. A tar archive is not encryption.

## Command Reference

| Script | Arguments | Purpose |
| --- | --- | --- |
| `setup-ca.sh` | `CA_NAME` | Create the root/intermediate directory trees and certificates. |
| `create-ca-root-key.sh` | `CA_NAME` | Generate the root RSA private key. |
| `create-ca-root-cert.sh` | `CA_NAME` | Generate the self-signed root certificate. |
| `create-ca-intermediate-key.sh` | `CA_NAME` | Generate the intermediate RSA private key. |
| `create-ca-intermediate-cert.sh` | `CA_NAME` | Create and have the root sign the intermediate certificate. |
| `create-certificate.sh` | `CA_NAME CERT_NAME [CERT_TYPE]` | Generate a leaf RSA key, CSR, and signed certificate. |
| `export-certificate.sh` | `CA_NAME CERT_NAME` | Create a tar archive containing the leaf key and certificate chain. |

## Review Findings and Limitations

- **Overwrite prompts fail:** four scripts use `replace = "n"`, which Bash
	treats as a command rather than an assignment. The overwrite path in the root
	and intermediate key/certificate scripts will fail when the target file
	already exists.
- **Intermediate validity prompt is ignored:**
	`create-ca-intermediate-cert.sh` asks for a number of days but issues the
	certificate with a hard-coded 3650-day lifetime.
- **No Subject Alternative Name (SAN) handling:** the included server profile
	has no SAN, and the CA configuration does not copy CSR extensions. Modern TLS
	clients generally require SANs; do not assume the generated server
	certificate will be accepted for a hostname.
- **Destructive setup choices:** `setup-ca.sh` deletes an existing CA directory
	after a `Y` response. Back up the entire CA directory before recreating it.
- **CA database concurrency:** OpenSSL `ca` does not lock its text database.
	Concurrent issuance against the same CA can corrupt state or produce
	unpredictable results.
- **RSA-only implementation:** key generation and signature-digest options are
	hard-coded. The scripts do not provide algorithm negotiation or PQC support.

These are review findings, not fixes applied by this README update. Test the
workflow in a disposable directory before relying on it.

## PQC Migration Recommendations

1. **Keep key generation configurable.** Replace `genrsa` with a common key
	 generation helper based on `openssl genpkey`, and define an explicit,
	 allow-listed algorithm per root, intermediate, and leaf key. Preserve a
	 deliberate private-key encryption and format policy.
2. **Separate key type from signature policy.** Certificate subject keys and
	 issuer signing keys are distinct choices. Make signing options conditional
	 on the issuer algorithm: ML-DSA signs messages directly and should not be
	 forced through the existing `-md sha256` path. Verify the exact `openssl
	 req` and `openssl ca` behavior against the target OpenSSL release before
	 enabling it.
3. **Make extensions algorithm-aware.** Review `keyUsage` for each profile.
	 Signing keys need `digitalSignature`; key-encipherment usage is not
	 appropriate for an ML-DSA key. Add an explicit SAN workflow and keep CSR
	 extension copying disabled unless each requested extension is safely
	 validated and constrained by the CA.
4. **Test interoperability, not just key generation.** Generate and verify a
	 complete root/intermediate/leaf chain with the intended OpenSSL providers,
	 then test it with every target TLS stack, operating system, device, and
	 certificate-management tool. PQC algorithm availability does not guarantee
	 X.509 or TLS ecosystem acceptance.
5. **Treat ML-KEM separately.** Evaluate ML-KEM for key establishment in
	 protocols that support it; it does not sign CSRs or certificates. A hybrid
	 migration may be needed while clients and servers transition.
6. **Use a CA service for production.** Before production use, replace the
	 ad-hoc shell workflow and OpenSSL's sample CA database with a maintained CA
	 system that supports auditability, access control, revocation, protected key
	 storage, backups, and concurrency controls.

Primary references: [OpenSSL ML-DSA documentation](https://docs.openssl.org/3.5/man7/EVP_PKEY-ML-DSA/),
[OpenSSL ML-KEM documentation](https://docs.openssl.org/3.5/man7/EVP_PKEY-ML-KEM/),
[OpenSSL `ca` command warnings](https://docs.openssl.org/3.5/man1/openssl-ca/),
[NIST FIPS 204 (ML-DSA)](https://csrc.nist.gov/pubs/fips/204/final), and
[NIST FIPS 203 (ML-KEM)](https://csrc.nist.gov/pubs/fips/203/final).

