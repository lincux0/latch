use std::sync::OnceLock;

use dashmap::mapref::entry::Entry;
use dashmap::DashMap;

use super::actor::SessionHandle;

pub type HostId = String;

#[derive(Default)]
pub struct SessionRegistry {
    sessions: DashMap<HostId, SessionHandle>,
}

impl SessionRegistry {
    /// Atomically returns the existing handle or creates exactly one new one.
    pub fn get_or_create<F>(&self, host_id: &str, create: F) -> SessionHandle
    where
        F: FnOnce() -> SessionHandle,
    {
        if let Some(existing) = self.sessions.get(host_id) {
            return existing.value().clone();
        }
        match self.sessions.entry(host_id.to_owned()) {
            Entry::Occupied(existing) => existing.get().clone(),
            Entry::Vacant(vacant) => {
                let handle = create();
                vacant.insert(handle.clone());
                handle
            }
        }
    }

    pub fn get(&self, host_id: &str) -> Option<SessionHandle> {
        self.sessions
            .get(host_id)
            .map(|existing| existing.value().clone())
    }

    /// Removes the exact handle currently registered for `host_id`; a session
    /// created concurrently after this returns is left untouched.
    pub fn remove(&self, host_id: &str) -> Option<SessionHandle> {
        self.sessions.remove(host_id).map(|(_, handle)| handle)
    }
}

pub fn global_registry() -> &'static SessionRegistry {
    static REGISTRY: OnceLock<SessionRegistry> = OnceLock::new();
    REGISTRY.get_or_init(SessionRegistry::default)
}

#[cfg(test)]
mod tests {
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::sync::Arc;

    use super::*;

    #[test]
    fn concurrent_get_or_create_deduplicates_sessions() {
        let registry = Arc::new(SessionRegistry::default());
        let creations = Arc::new(AtomicUsize::new(0));

        std::thread::scope(|scope| {
            for _ in 0..16 {
                let registry = Arc::clone(&registry);
                let creations = Arc::clone(&creations);
                scope.spawn(move || {
                    for _ in 0..100 {
                        let handle = registry.get_or_create("host-1", || {
                            creations.fetch_add(1, Ordering::SeqCst);
                            SessionHandle::dummy()
                        });
                        assert!(registry.get("host-1").is_some());
                        drop(handle);
                    }
                });
            }
        });

        assert_eq!(creations.load(Ordering::SeqCst), 1);
        assert!(registry.get("host-1").is_some());
    }

    #[test]
    fn different_hosts_get_independent_handles() {
        let registry = SessionRegistry::default();
        let first = registry.get_or_create("host-1", SessionHandle::dummy);
        let second = registry.get_or_create("host-2", SessionHandle::dummy);
        assert_ne!(first.id(), second.id());
    }

    #[test]
    fn remove_drops_only_the_registered_handle() {
        let registry = SessionRegistry::default();
        let old = registry.get_or_create("host-1", SessionHandle::dummy);
        let removed = registry.remove("host-1").expect("registered handle");
        assert_eq!(removed.id(), old.id());
        let replacement = registry.get_or_create("host-1", SessionHandle::dummy);
        assert_ne!(replacement.id(), old.id());
        assert!(registry.remove("missing").is_none());
    }
}
