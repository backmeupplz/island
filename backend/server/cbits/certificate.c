#include <fcntl.h>
#include <openssl/evp.h>
#include <openssl/pem.h>
#include <openssl/rand.h>
#include <openssl/x509.h>
#include <stdio.h>
#include <unistd.h>

static int island_write_pem(const char *path, int mode, X509 *certificate, EVP_PKEY *key) {
  int descriptor = open(path, O_WRONLY | O_CREAT | O_TRUNC, mode);
  if (descriptor < 0) return 0;
  FILE *file = fdopen(descriptor, "w");
  if (file == NULL) {
    close(descriptor);
    return 0;
  }
  int ok = certificate != NULL ? PEM_write_X509(file, certificate) == 1
                               : PEM_write_PrivateKey(file, key, NULL, NULL, 0, NULL, NULL) == 1;
  return fclose(file) == 0 && ok;
}

int island_self_signed(const char *certificate_path, const char *key_path, unsigned char *fingerprint) {
  EVP_PKEY *key = EVP_EC_gen("P-256");
  X509 *certificate = X509_new();
  unsigned char serial[8];
  unsigned int length = 32;
  int ok = key != NULL && certificate != NULL && RAND_bytes(serial, sizeof serial) == 1;
  if (ok) {
    serial[0] &= 0x7f;
    BIGNUM *number = BN_bin2bn(serial, sizeof serial, NULL);
    X509_NAME *name = X509_get_subject_name(certificate);
    ok = number != NULL && BN_to_ASN1_INTEGER(number, X509_get_serialNumber(certificate)) != NULL &&
         X509_set_version(certificate, 2) == 1 &&
         X509_gmtime_adj(X509_getm_notBefore(certificate), 0) != NULL &&
         X509_gmtime_adj(X509_getm_notAfter(certificate), 3650L * 24 * 3600) != NULL &&
         X509_NAME_add_entry_by_txt(name, "CN", MBSTRING_ASC, (const unsigned char *)"island", -1, -1, 0) == 1 &&
         X509_set_issuer_name(certificate, name) == 1 && X509_set_pubkey(certificate, key) == 1 &&
         X509_sign(certificate, key, EVP_sha256()) > 0 &&
         X509_digest(certificate, EVP_sha256(), fingerprint, &length) == 1 && length == 32 &&
         island_write_pem(key_path, 0600, NULL, key) && island_write_pem(certificate_path, 0644, certificate, NULL);
    BN_free(number);
  }
  X509_free(certificate);
  EVP_PKEY_free(key);
  return ok;
}

int island_fingerprint(const char *certificate_path, unsigned char *fingerprint) {
  FILE *file = fopen(certificate_path, "r");
  if (file == NULL) return 0;
  X509 *certificate = PEM_read_X509(file, NULL, NULL, NULL);
  fclose(file);
  unsigned int length = 32;
  int ok = certificate != NULL && X509_digest(certificate, EVP_sha256(), fingerprint, &length) == 1 && length == 32;
  X509_free(certificate);
  return ok;
}
