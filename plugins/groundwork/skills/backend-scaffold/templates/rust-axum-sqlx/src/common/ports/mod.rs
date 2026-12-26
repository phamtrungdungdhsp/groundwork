//! Ports: one trait per outside dependency (mail, secret store, another service, a queue), named by
//! what it does, never by the vendor. Implementations live in `infrastructure/<dep>/`, picked by a
//! `<DEP>_PROVIDER` setting. The service's own database needs no port.
