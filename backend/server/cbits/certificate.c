#include <fcntl.h>
#include <openssl/evp.h>
#include <openssl/pem.h>
#include <openssl/rand.h>
#include <openssl/x509.h>
#include <openssl/x509v3.h>
#include <stdio.h>
#include <string.h>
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
  ok = ok && fflush(file) == 0 && fsync(fileno(file)) == 0;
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

int island_tls_key(const char *key_path) {
  EVP_PKEY *key = EVP_EC_gen("P-256");
  int ok = key != NULL && island_write_pem(key_path, 0600, NULL, key);
  EVP_PKEY_free(key);
  return ok;
}

/* The one form a request for a name takes: no subject, and no attribute but the name. */
static X509_REQ *island_request_for(EVP_PKEY *key, const char *name) {
  X509_REQ *request = X509_REQ_new();
  GENERAL_NAMES *names = GENERAL_NAMES_new();
  GENERAL_NAME *entry = GENERAL_NAME_new();
  ASN1_IA5STRING *text = ASN1_IA5STRING_new();
  STACK_OF(X509_EXTENSION) *extensions = NULL;
  int ok = request != NULL && names != NULL && entry != NULL && text != NULL && ASN1_STRING_set(text, name, -1) == 1;
  if (ok) {
    GENERAL_NAME_set0_value(entry, GEN_DNS, text);
    text = NULL;
    ok = sk_GENERAL_NAME_push(names, entry) > 0;
    if (ok) entry = NULL;
  }
  ok = ok && X509V3_add1_i2d(&extensions, NID_subject_alt_name, names, 0, 0) == 1 &&
       X509_REQ_set_version(request, 0) == 1 && X509_REQ_set_pubkey(request, key) == 1 &&
       X509_REQ_add_extensions(request, extensions) == 1;
  sk_X509_EXTENSION_pop_free(extensions, X509_EXTENSION_free);
  ASN1_IA5STRING_free(text);
  GENERAL_NAME_free(entry);
  GENERAL_NAMES_free(names);
  if (ok) return request;
  X509_REQ_free(request);
  return NULL;
}

int island_request(const char *key_path, const char *name, unsigned char *out, int capacity) {
  FILE *file = fopen(key_path, "r");
  if (file == NULL) return 0;
  EVP_PKEY *key = PEM_read_PrivateKey(file, NULL, NULL, NULL);
  fclose(file);
  X509_REQ *request = key != NULL ? island_request_for(key, name) : NULL;
  int length = 0;
  if (request != NULL && X509_REQ_sign(request, key, EVP_sha256()) > 0) {
    length = i2d_X509_REQ(request, NULL);
    length = length > 0 && length <= capacity ? i2d_X509_REQ(request, &out) : 0;
  }
  X509_REQ_free(request);
  EVP_PKEY_free(key);
  return length;
}

/* Whether these bytes are the request this key would make for this name. The signed part is compared whole with the
   one made here, so nothing in it is left for another parser to read differently. */
int island_requests(const unsigned char *der, int length, const char *name) {
  const unsigned char *cursor = der, *body = der;
  unsigned char *wanted = NULL;
  long inner = 0;
  int tag, class;
  X509_REQ *request = d2i_X509_REQ(NULL, &cursor, length);
  EVP_PKEY *key = request != NULL && cursor == der + length ? X509_REQ_get0_pubkey(request) : NULL;
  X509_REQ *expected = key != NULL ? island_request_for(key, name) : NULL;
  int size = expected != NULL ? i2d_re_X509_REQ_tbs(expected, &wanted) : 0;
  int ok = size > 0 && X509_REQ_verify(request, key) == 1 &&
           (ASN1_get_object(&body, &inner, &tag, &class, length) & 0x80) == 0 && inner >= size &&
           memcmp(body, wanted, size) == 0;
  OPENSSL_free(wanted);
  X509_REQ_free(expected);
  X509_REQ_free(request);
  return ok;
}

static int island_unix(const ASN1_TIME *time, long long *seconds) {
  ASN1_TIME *epoch = ASN1_TIME_set(NULL, 0);
  int days, rest;
  int ok = epoch != NULL && ASN1_TIME_diff(&days, &rest, epoch, time) == 1;
  if (ok) *seconds = days * 86400LL + rest;
  ASN1_TIME_free(epoch);
  return ok;
}

/* Whether a PEM chain starts with a certificate for the request's key and this name, and from when until when. */
int island_leaf(const char *chain, int chain_length, const unsigned char *der, int length, const char *name,
                long long *after, long long *before) {
  BIO *source = BIO_new_mem_buf(chain, chain_length);
  X509 *leaf = source != NULL ? PEM_read_bio_X509(source, NULL, NULL, NULL) : NULL;
  X509_REQ *request = d2i_X509_REQ(NULL, &der, length);
  int ok = leaf != NULL && request != NULL &&
           EVP_PKEY_eq(X509_get0_pubkey(leaf), X509_REQ_get0_pubkey(request)) == 1 &&
           X509_check_host(leaf, name, 0, X509_CHECK_FLAG_NO_WILDCARDS | X509_CHECK_FLAG_NEVER_CHECK_SUBJECT, NULL) == 1 &&
           island_unix(X509_get0_notBefore(leaf), after) && island_unix(X509_get0_notAfter(leaf), before);
  X509_REQ_free(request);
  X509_free(leaf);
  BIO_free(source);
  return ok;
}
