use russh::keys::{HashAlg, PublicKey};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum HostKeyVerdict {
    Trusted,
    FirstUse,
    Changed { expected: String, observed: String },
}

pub fn fingerprint_of(public_key: &PublicKey) -> String {
    public_key.fingerprint(HashAlg::Sha256).to_string()
}

pub fn verify_host_key(expected: Option<&str>, observed: &str) -> HostKeyVerdict {
    let observed = observed.trim();
    let expected = expected.map(str::trim).filter(|value| !value.is_empty());
    match expected {
        None => HostKeyVerdict::FirstUse,
        Some(expected) if expected == observed => HostKeyVerdict::Trusted,
        Some(expected) => HostKeyVerdict::Changed {
            expected: expected.to_owned(),
            observed: observed.to_owned(),
        },
    }
}

pub fn host_key_allows_authentication(expected: Option<&str>, observed: &str) -> bool {
    matches!(verify_host_key(expected, observed), HostKeyVerdict::Trusted)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unknown_host_key_is_tofu() {
        assert_eq!(verify_host_key(None, "SHA256:abc"), HostKeyVerdict::FirstUse);
        assert_eq!(
            verify_host_key(Some(""), "SHA256:abc"),
            HostKeyVerdict::FirstUse
        );
    }

    #[test]
    fn matching_fingerprint_is_trusted() {
        assert_eq!(
            verify_host_key(Some(" SHA256:abc "), "SHA256:abc"),
            HostKeyVerdict::Trusted
        );
    }

    #[test]
    fn only_trusted_host_keys_allow_authentication() {
        assert!(!host_key_allows_authentication(None, "SHA256:abc"));
        assert!(!host_key_allows_authentication(Some(""), "SHA256:abc"));
        assert!(!host_key_allows_authentication(Some("SHA256:old"), "SHA256:abc"));
        assert!(host_key_allows_authentication(Some("SHA256:abc"), "SHA256:abc"));
    }

    #[test]
    fn fingerprint_change_is_blocked() {
        assert_eq!(
            verify_host_key(Some("SHA256:abc"), "SHA256:def"),
            HostKeyVerdict::Changed {
                expected: "SHA256:abc".to_owned(),
                observed: "SHA256:def".to_owned(),
            }
        );
    }
}
