# Changelog

## [1.0.1] - 2026-08-25

### Fixed
- Validation of `health_check_protocol` no longer fails when the field is
  left unset. HCL evaluates both operands of `||`, so `contains()` was
  called with a null value.

## [1.0.0] - 2026-08-19

### Added
- Initial release: application or network load balancer from one module
- Listeners as a map: HTTPS for application load balancers, TCP, TLS, UDP
  or TCP_UDP for network ones, with additional certificates per listener
- Target groups with health checks, stickiness, and the network-specific
  client IP preservation, proxy protocol and connection termination
- Listener rules matching paths, hosts, headers or source addresses, with
  forward, redirect and fixed-response actions
- Security group with rules accepting CIDRs, prefix lists or security
  groups, and egress scoped to the VPC
- TLS 1.3 only listener policy by default
- Internal by default, invalid header dropping, desync mitigation,
  deletion protection and optional access logs
- Validations rejecting combinations the chosen type does not support
