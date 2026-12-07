# OpenSSL CA Scripts

Bash helpers for creating an OpenSSL root CA, intermediate CA, and leaf
certificates. The scripts support ECDSA and ML-DSA (post-quantum digital
signatures). The CA layout and configuration are based on
[Jamie Nguyen's OpenSSL CA guide](https://jamielinux.com/docs/openssl-certificate-authority/).

> **Important:** This repository is a basic demonstration, not a production CA.
> OpenSSL describes `openssl ca` as a sample application; it has no database
> locking and is not designed for concurrent or high-volume issuance. Review
> the limitations below before using these scripts with real identities or
> services.

## Requirements

- Bash
- OpenSSL
- GNU `tar` for certificate export

ML-DSA requires OpenSSL 3.5 or later with ML-DSA support enabled. Check the
version and available build details with:

```bash
openssl version -a
```

ECDSA uses the P-256, P-384, or P-521 curves. ML-DSA supports parameter sets
44, 65, or 87 (ML-DSA-44, ML-DSA-65, or ML-DSA-87). ML-DSA is a signature
algorithm; ML-KEM is a key-encapsulation mechanism and cannot sign certificates.

## Install

Run the installer from a checkout of this repository:

```bash
chmod +x install.sh
./install.sh
```

Enter a **new, dedicated directory** when prompted, for example
`$HOME/.local/ca-scripts`. The installer can create a default CA; answer `n` if
you want to create one yourself using the examples below.

Optionally add the installed scripts to your current shell's `PATH`:

```bash
export CA_HOME="$HOME/.local/ca-scripts"
export PATH="$CA_HOME/scripts:$PATH"
```

Set `CA_HOME` to the installation directory you chose. Add those lines to your
shell profile if you want them in future sessions.

## Create a CA

Create a root and intermediate CA using ML-DSA-65:

```bash
create-ca.sh development mldsa 65
```

This requires OpenSSL 3.5 or later with ML-DSA support. For an ECDSA P-384 CA,
use:

```bash
create-ca.sh development ecdsa 384
```

The script prompts for private-key passphrases, certificate validity, and
distinguished-name fields. Store the passphrases securely. The CA is created
under `$CA_HOME/development/mldsa/` or `$CA_HOME/development/ecdsa/`,
respectively, with root and intermediate CA files under that directory.

To create both algorithm types, each as an independent CA:

```bash
create-ca.sh development dual 384 65
```

This creates `$CA_HOME/development/ecdsa/` and
`$CA_HOME/development/mldsa/`. They have separate keys and certificate chains;
`dual` does not create a hybrid key or certificate. You issue certificates
from either CA by selecting its algorithm in the next command.

The private directories are restricted by the scripts, but filesystem
permissions are not a substitute for protected backups or secure key custody.

## Create and Use a Certificate

Issue a server certificate named `app01` from the ML-DSA CA:

```bash
create-certificate.sh development mldsa app01 server_cert 65
```

For the ECDSA CA, issue an ECDSA P-384 certificate instead:

```bash
create-certificate.sh development ecdsa app01 server_cert 384
```

The arguments are `CA_NAME`, `ecdsa|mldsa`, `CERT_NAME`, optional certificate
profile, and optional key size/parameter set. The certificate key defaults to
ECDSA P-384 or ML-DSA-65 when the final argument is omitted. The included
profiles are `server_cert` and `usr_cert`; the default profile is `server_cert`.
You can also use another extension section defined in that CA's
`intermediate/openssl.cnf`.

The script prompts for key passphrase, certificate validity, and CSR subject
fields, then signs and verifies the certificate. The resulting files are in:

```text
$CA_HOME/development/mldsa/intermediate/
	certs/app01.cert.pem
	private/app01.key.pem
	csr/app01.csr.pem
```

To export the certificate, encrypted private key, and CA chain in a tar archive:

```bash
export-certificate.sh development mldsa app01
```

The archive is
`$CA_HOME/development/mldsa/intermediate/certs/app01.tar`. It contains a
private key; handle and transfer it as secret material. A tar archive is not
encryption. Replace `mldsa` with `ecdsa` when exporting from the ECDSA CA.

## Install a Certificate in Nginx

This example uses ECDSA for broader TLS compatibility. Issue and export a
certificate on the CA host:

```bash
create-certificate.sh development ecdsa app01 server_cert 384
export-certificate.sh development ecdsa app01
```

Securely transfer `app01.tar` and the intermediate certificate
(`$CA_HOME/development/ecdsa/intermediate/certs/intermediate.cert.pem`) to the
Nginx host. The archive contains `app01.cert.pem`, the encrypted
`app01.key.pem`, and `ca-chain.cert.pem`. On the Nginx host, create a protected
directory, extract the archive, and add the intermediate certificate:

```bash
sudo install -d -o root -g root -m 700 /etc/nginx/tls/app01
sudo tar -xpf /path/to/app01.tar -C /etc/nginx/tls/app01
sudo install -o root -g root -m 644 /path/to/intermediate.cert.pem \
  /etc/nginx/tls/app01/intermediate.cert.pem
sudo sh -c 'cat /etc/nginx/tls/app01/app01.cert.pem \
  /etc/nginx/tls/app01/intermediate.cert.pem \
  > /etc/nginx/tls/app01/fullchain.pem'
sudo chown root:root /etc/nginx/tls/app01/fullchain.pem
sudo chmod 644 /etc/nginx/tls/app01/fullchain.pem
sudo chmod 600 /etc/nginx/tls/app01/app01.key.pem
```

Nginx's `ssl_certificate` file must contain the leaf certificate followed by
the intermediate certificate. Do not use the exported `ca-chain.cert.pem`
directly for this: it contains the root first, followed by the intermediate.
Keep the root CA certificate in client trust stores instead.

Add these directives to the HTTPS `server` block in your Nginx configuration:

```nginx
listen 443 ssl;
server_name app.example.com;
ssl_certificate /etc/nginx/tls/app01/fullchain.pem;
ssl_certificate_key /etc/nginx/tls/app01/app01.key.pem;
ssl_password_file /etc/nginx/tls/app01/key-password;
```

The private key created by these scripts is encrypted. Provision
`/etc/nginx/tls/app01/key-password` through a secret-management process; it
must contain the key passphrase and be protected so only root can read it.
Never commit it to source control. After updating the configuration, validate
and reload Nginx:

```bash
sudo nginx -t
sudo systemctl reload nginx
```

The included `server_cert` profile does not add a Subject Alternative Name
(SAN), so Nginx may load the certificate but clients generally will not accept
it for hostname verification. Add SAN support before using this for a real
hostname. For ML-DSA certificates, verify that both the Nginx/OpenSSL build and
the clients support ML-DSA certificates in TLS before deployment.

## Command Reference

| Script | Arguments | Purpose |
| --- | --- | --- |
| `create-ca.sh` | `CA_NAME [ecdsa KEY_LENGTH \| mldsa MLDSA_SET \| dual [ECDSA_LEN] [MLDSA_SET]]` | Create the root and intermediate CA trees. Defaults for dual mode are ECDSA P-384 and ML-DSA-65. |
| `create-certificate.sh` | `CA_NAME ecdsa\|mldsa CERT_NAME [CERT_TYPE] [KEY_LENGTH]` | Generate a leaf key and CSR, then issue and verify the certificate using the selected CA. |
| `export-certificate.sh` | `CA_NAME ecdsa\|mldsa CERT_NAME` | Create a tar archive containing the leaf key and certificate chain. |

Supported ECDSA curve sizes are `256`, `384`, and `521`. Supported ML-DSA
parameter sets are `44`, `65`, and `87`.

## Limitations

- **No Subject Alternative Name (SAN) handling:** the included server profile
  has no SAN, and CSR extensions are not copied. Modern TLS clients generally
  require SANs; do not assume the generated server certificate will be accepted
  for a hostname.
- **CA database concurrency:** OpenSSL `ca` does not lock its text database.
  Concurrent issuance against the same CA can corrupt state or produce
  unpredictable results.
- **Interoperability:** ML-DSA certificate and TLS support varies among clients,
  servers, operating systems, and certificate-management tools. Test the full
  chain with the systems that will use it.
- **Destructive CA recreation:** `create-ca.sh` asks before deleting an existing
  CA tree. Back up the entire CA directory before confirming.
- **Not production-ready:** this workflow does not provide the auditability,
  access control, revocation operations, protected key storage, backups, or
  concurrency controls expected of a production CA.

Test the workflow in a disposable directory before relying on it.
