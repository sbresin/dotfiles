{ config, ... }:
{
  # Compatibility for prebuilt tools whose OpenSSL defaults to this cafile path.
  environment.etc."ssl/cert.pem".source = config.security.pki.caBundle;

  # Point tools with vendored CA bundles at the system store, which honours
  # security.pki distrust rules (e.g. the 2026-10 eMudhra compromise).
  environment.variables =
    let
      b = config.security.pki.caBundle;
    in
    {
      NIX_SSL_CERT_FILE = b;
      AWS_CA_BUNDLE = b;
      GRPC_DEFAULT_SSL_ROOTS_FILE_PATH = b;
    };
}
