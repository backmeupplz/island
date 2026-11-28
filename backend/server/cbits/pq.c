#include <openssl/core_names.h>
#include <openssl/evp.h>
#include <openssl/params.h>
#include <stddef.h>

#define ISLAND_EK 1184
#define ISLAND_DK 2400
#define ISLAND_CT 1088
#define ISLAND_SS 32

int island_mlkem_keypair(unsigned char *ek, unsigned char *dk) {
  EVP_PKEY *key = EVP_PKEY_Q_keygen(NULL, NULL, "ML-KEM-768");
  if (key == NULL) return 0;
  size_t ek_length = ISLAND_EK, dk_length = ISLAND_DK;
  int ok = EVP_PKEY_get_raw_public_key(key, ek, &ek_length) == 1 && ek_length == ISLAND_EK &&
           EVP_PKEY_get_raw_private_key(key, dk, &dk_length) == 1 && dk_length == ISLAND_DK;
  EVP_PKEY_free(key);
  return ok;
}

int island_mlkem_encapsulate(const unsigned char *ek, unsigned char *ct, unsigned char *ss) {
  EVP_PKEY *key = EVP_PKEY_new_raw_public_key_ex(NULL, "ML-KEM-768", NULL, ek, ISLAND_EK);
  if (key == NULL) return 0;
  EVP_PKEY_CTX *context = EVP_PKEY_CTX_new_from_pkey(NULL, key, NULL);
  size_t ct_length = ISLAND_CT, ss_length = ISLAND_SS;
  int ok = context != NULL && EVP_PKEY_encapsulate_init(context, NULL) == 1 &&
           EVP_PKEY_encapsulate(context, ct, &ct_length, ss, &ss_length) == 1 &&
           ct_length == ISLAND_CT && ss_length == ISLAND_SS;
  EVP_PKEY_CTX_free(context);
  EVP_PKEY_free(key);
  return ok;
}

int island_mlkem_decapsulate(const unsigned char *dk, const unsigned char *ct, unsigned char *ss) {
  EVP_PKEY *key = EVP_PKEY_new_raw_private_key_ex(NULL, "ML-KEM-768", NULL, dk, ISLAND_DK);
  if (key == NULL) return 0;
  EVP_PKEY_CTX *context = EVP_PKEY_CTX_new_from_pkey(NULL, key, NULL);
  size_t ss_length = ISLAND_SS;
  int ok = context != NULL && EVP_PKEY_decapsulate_init(context, NULL) == 1 &&
           EVP_PKEY_decapsulate(context, ss, &ss_length, ct, ISLAND_CT) == 1 && ss_length == ISLAND_SS;
  EVP_PKEY_CTX_free(context);
  EVP_PKEY_free(key);
  return ok;
}

#define ISLAND_ED_PUBLIC 32
#define ISLAND_ED_PRIVATE 32
#define ISLAND_ED_SIGNATURE 64
#define ISLAND_DSA_PUBLIC 1952
#define ISLAND_DSA_PRIVATE 4032
#define ISLAND_DSA_SIGNATURE 3309

static int island_keypair(const char *type, unsigned char *public_key, size_t public_length,
                          unsigned char *private_key, size_t private_length) {
  EVP_PKEY *key = EVP_PKEY_Q_keygen(NULL, NULL, type);
  if (key == NULL) return 0;
  size_t got_public = public_length, got_private = private_length;
  int ok = EVP_PKEY_get_raw_public_key(key, public_key, &got_public) == 1 && got_public == public_length &&
           EVP_PKEY_get_raw_private_key(key, private_key, &got_private) == 1 && got_private == private_length;
  EVP_PKEY_free(key);
  return ok;
}

static int island_sign(const char *type, const unsigned char *private_key, size_t private_length,
                       const unsigned char *message, size_t message_length,
                       unsigned char *signature, size_t signature_length) {
  EVP_PKEY *key = EVP_PKEY_new_raw_private_key_ex(NULL, type, NULL, private_key, private_length);
  if (key == NULL) return 0;
  EVP_MD_CTX *context = EVP_MD_CTX_new();
  size_t got = signature_length;
  int ok = context != NULL && EVP_DigestSignInit_ex(context, NULL, NULL, NULL, NULL, key, NULL) == 1 &&
           EVP_DigestSign(context, signature, &got, message, message_length) == 1 && got == signature_length;
  EVP_MD_CTX_free(context);
  EVP_PKEY_free(key);
  return ok;
}

static int island_verify(const char *type, const unsigned char *public_key, size_t public_length,
                         const unsigned char *message, size_t message_length,
                         const unsigned char *signature, size_t signature_length) {
  EVP_PKEY *key = EVP_PKEY_new_raw_public_key_ex(NULL, type, NULL, public_key, public_length);
  if (key == NULL) return 0;
  EVP_MD_CTX *context = EVP_MD_CTX_new();
  int ok = context != NULL && EVP_DigestVerifyInit_ex(context, NULL, NULL, NULL, NULL, key, NULL) == 1 &&
           EVP_DigestVerify(context, signature, signature_length, message, message_length) == 1;
  EVP_MD_CTX_free(context);
  EVP_PKEY_free(key);
  return ok;
}

int island_lock_keypair(unsigned char *ed_public, unsigned char *ed_private,
                        unsigned char *dsa_public, unsigned char *dsa_private) {
  return island_keypair("ED25519", ed_public, ISLAND_ED_PUBLIC, ed_private, ISLAND_ED_PRIVATE) &&
         island_keypair("ML-DSA-65", dsa_public, ISLAND_DSA_PUBLIC, dsa_private, ISLAND_DSA_PRIVATE);
}

int island_lock_sign(const unsigned char *ed_private, const unsigned char *dsa_private,
                     const unsigned char *message, size_t message_length,
                     unsigned char *ed_signature, unsigned char *dsa_signature) {
  return island_sign("ED25519", ed_private, ISLAND_ED_PRIVATE, message, message_length, ed_signature, ISLAND_ED_SIGNATURE) &&
         island_sign("ML-DSA-65", dsa_private, ISLAND_DSA_PRIVATE, message, message_length, dsa_signature, ISLAND_DSA_SIGNATURE);
}

int island_lock_verify(const unsigned char *ed_public, const unsigned char *dsa_public,
                       const unsigned char *message, size_t message_length,
                       const unsigned char *ed_signature, const unsigned char *dsa_signature) {
  return island_verify("ED25519", ed_public, ISLAND_ED_PUBLIC, message, message_length, ed_signature, ISLAND_ED_SIGNATURE) &&
         island_verify("ML-DSA-65", dsa_public, ISLAND_DSA_PUBLIC, message, message_length, dsa_signature, ISLAND_DSA_SIGNATURE);
}

static int island_raw(EVP_PKEY *key, unsigned char *public_key, size_t public_length,
                      unsigned char *private_key, size_t private_length) {
  size_t got_public = public_length, got_private = private_length;
  return key != NULL &&
         EVP_PKEY_get_raw_public_key(key, public_key, &got_public) == 1 && got_public == public_length &&
         EVP_PKEY_get_raw_private_key(key, private_key, &got_private) == 1 && got_private == private_length;
}

int island_lock_from_seeds(const unsigned char *seeds,
                           unsigned char *ed_public, unsigned char *ed_private,
                           unsigned char *dsa_public, unsigned char *dsa_private) {
  EVP_PKEY *ed = EVP_PKEY_new_raw_private_key_ex(NULL, "ED25519", NULL, seeds, ISLAND_ED_PRIVATE);
  EVP_PKEY *dsa = NULL;
  EVP_PKEY_CTX *context = EVP_PKEY_CTX_new_from_name(NULL, "ML-DSA-65", NULL);
  OSSL_PARAM params[2];
  params[0] = OSSL_PARAM_construct_octet_string(OSSL_PKEY_PARAM_ML_DSA_SEED, (void *)(seeds + ISLAND_ED_PRIVATE), 32);
  params[1] = OSSL_PARAM_construct_end();
  int ok = context != NULL && EVP_PKEY_fromdata_init(context) == 1 &&
           EVP_PKEY_fromdata(context, &dsa, EVP_PKEY_KEYPAIR, params) == 1 &&
           island_raw(ed, ed_public, ISLAND_ED_PUBLIC, ed_private, ISLAND_ED_PRIVATE) &&
           island_raw(dsa, dsa_public, ISLAND_DSA_PUBLIC, dsa_private, ISLAND_DSA_PRIVATE);
  EVP_PKEY_CTX_free(context);
  EVP_PKEY_free(dsa);
  EVP_PKEY_free(ed);
  return ok;
}
