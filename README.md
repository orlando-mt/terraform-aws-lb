# terraform-aws-lb

Terraform module to create an Application or Network Load Balancer with listeners, target groups and routing rules.

## Design

**One module for both types.** An ALB and an NLB are the same shape — a load balancer, listeners, target groups, health checks and a security group — differing in which arguments apply. `load_balancer_type` selects the type and validations reject the combinations it does not support, rather than letting the apply fail several minutes in. Splitting them would duplicate the security group, logging and health check handling twice over.

### Which type to use

| | Application (`application`) | Network (`network`) |
|---|---|---|
| **Layer** | 7: parses HTTP, routes by path, host and header | 4: forwards TCP, TLS and UDP without inspecting it |
| **Rules** | Path, host, header and source address conditions | None — routing is by listener port |
| **Responses** | Can answer directly with a fixed response or redirect | Forward only |
| **WAF** | Attaches directly | Not supported |
| **Client address** | Passed in `X-Forwarded-For` | Preserved at the packet level with `preserve_client_ip` |
| **Static addresses** | No | Yes, one per zone |
| **Use it for** | Web traffic and APIs | Protocols an ALB cannot parse, static addresses, an API Gateway VPC Link target, very high throughput |

**HTTPS only on application load balancers.** The module refuses to create a plaintext listener: a redirect still accepts the connection, still exposes the first request in the clear, and depends on the client following it. Refusing the connection is simpler and stricter, and the redirect belongs at the CDN.

**Internal by default.** With CloudFront VPC origins the load balancer stays private and never needs a public address. Where it must face the internet, restrict it to the CloudFront managed prefix list rather than opening it to the world.

**Target groups can live here or with the service.** Groups declared in this module belong to the load balancer's own configuration — a stable backend, a Lambda, something the platform team owns. A service that manages its own lifecycle is better off creating its target group next to itself and attaching a rule to one of the `listener_arns` this module exposes; that is what [terraform-aws-ecs-service](https://github.com/orlando-mt/terraform-aws-ecs-service) does, so the target group is created and destroyed with the service.

## Features

- Application or network load balancer, with listeners as a map: HTTPS for one, TCP/TLS/UDP/TCP_UDP for the other, plus additional certificates per listener
- **TLS 1.3 only by default**, with 1.2 available as an opt-out for older clients
- Target groups with health checks, stickiness and a **30 second deregistration delay** instead of the AWS default of 300, which makes deployments needlessly slow
- Network-specific settings: `preserve_client_ip`, proxy protocol v2 and connection termination, plus TCP health checks that correctly omit path and matcher
- Listener rules matching paths, hosts, headers or source addresses, with forward, redirect and fixed-response actions and per-listener priority uniqueness
- **Unmatched requests get a fixed response** rather than being forwarded to a backend
- Security group rules accepting CIDRs, **prefix lists** or security groups, with egress scoped to the VPC
- `drop_invalid_header_fields` always on, desync mitigation, HTTP/2, deletion protection and optional access logs

## Usage

### Application load balancer

```hcl
module "alb" {
  source = "github.com/orlando-mt/terraform-aws-lb?ref=v1.0.0"

  name     = "my-platform-alb"
  internal = true

  vpc_id     = module.vpc.vpc_id
  vpc_cidr   = module.vpc.vpc_cidr_block
  subnet_ids = module.vpc.private_subnet_ids_by_service["apps"]

  listeners = {
    https = {
      port                = 443
      certificate_arn     = module.acm.certificate_arns["internal"]
      default_action_type = "fixed-response"
    }
  }

  target_groups = {
    api = {
      port              = 8080
      health_check_path = "/health"
    }
  }

  listener_rules = {
    api = {
      listener_key     = "https"
      priority         = 100
      target_group_key = "api"
      path_patterns    = ["/api/*"]
    }
  }

  ingress_rules = {
    vpc = {
      from_port = 443
      to_port   = 443
      cidr_ipv4 = module.vpc.vpc_cidr_block
    }
  }
}
```

### Network load balancer

```hcl
module "nlb" {
  source = "github.com/orlando-mt/terraform-aws-lb?ref=v1.0.0"

  name               = "my-platform-nlb"
  load_balancer_type = "network"

  vpc_id     = module.vpc.vpc_id
  vpc_cidr   = module.vpc.vpc_cidr_block
  subnet_ids = module.vpc.private_subnet_ids_by_service["apps"]

  listeners = {
    tcp = {
      port             = 443
      protocol         = "TCP"
      target_group_key = "api"
    }
  }

  target_groups = {
    api = {
      port     = 8080
      protocol = "TCP"

      # A TCP check only proves the port is open; an HTTP check proves the
      # application is actually serving
      health_check_protocol = "HTTP"
      health_check_path     = "/health"

      preserve_client_ip = true
    }
  }
}
```

### Letting services attach their own rules

```hcl
module "api_service" {
  source = "github.com/orlando-mt/terraform-aws-ecs-service?ref=v1.0.0"

  # ... service configuration ...

  listener_arn                = module.alb.listener_arns["https"]
  listener_rule_priority      = 200
  listener_rule_path_patterns = ["/orders/*"]
  ingress_security_group_ids  = [module.alb.security_group_id]
}
```

Priorities are shared across everything attached to a listener, so keep a range per owner — low numbers for platform rules, a block per service — and the two modules will not collide.

## Notes

- **The certificate lives in the load balancer's region**, unlike CloudFront which reads only from us-east-1.
- **TLS 1.3 only is the default policy.** It drops the older handshake entirely, which is both faster and stricter. Two things to check before keeping it: clients that cannot negotiate 1.3 — old SDKs, some Java 8 builds, embedded devices — will fail to connect at all rather than fall back; and if CloudFront sits in front, this only works because CloudFront gained TLS 1.3 for origin connections in late 2025. Set `ssl_policy = "ELBSecurityPolicy-TLS13-1-2-2021-06"` to keep 1.2 available.
- **Both sides need a rule.** This module allows traffic *into* the load balancer; each target's security group must separately allow traffic *from* it. Use the `security_group_id` output in the target's ingress rules.
- **A network load balancer's security group can only be set at creation.** Deciding later to attach one means replacing the load balancer.
- **`preserve_client_ip` changes what the target sees.** With it on, packets arrive with the client address rather than the load balancer's, so the target's security group must allow the client range, not the load balancer.
- **Cross-zone traffic is billed on network load balancers.** Leaving it enabled is usually right — without it, a zone with fewer targets still receives an equal share of connections — but it is a real line on the bill.
- **Access logs need a bucket policy** granting the ELB log delivery service write access, which is why the bucket is an input rather than something the module creates.
- **Raise `idle_timeout`** for long polling, server-sent events or slow uploads; the 60 second default cuts connections that are still in use.

## Examples

- [Complete](./examples/complete)

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.9.0 |
| aws | >= 5.0 |

## Resources

| Name | Type |
|------|------|
| aws_lb.this | resource |
| aws_lb_listener.this | resource |
| aws_lb_listener_certificate.this | resource |
| aws_lb_target_group.this | resource |
| aws_lb_listener_rule.this | resource |
| aws_security_group.this | resource |
| aws_vpc_security_group_ingress_rule / egress_rule | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| name | Name of the load balancer | `string` | n/a | yes |
| vpc_id / vpc_cidr / subnet_ids | Networking | `string` / `list(string)` | n/a | yes |
| listeners | Listeners keyed by name | `map(object)` | n/a | yes |
| load_balancer_type | application or network | `string` | `"application"` | no |
| internal | Internal load balancer | `bool` | `true` | no |
| target_groups | Target groups | `map(object)` | `{}` | no |
| listener_rules | Listener rules (application only) | `map(object)` | `{}` | no |
| create_security_group | Create the SG | `bool` | `true` | no |
| additional_security_group_ids | Extra SGs | `list(string)` | `[]` | no |
| ingress_rules | Inbound rules for the SG | `map(object)` | `{}` | no |
| enable_deletion_protection | Protect from deletion | `bool` | `true` | no |
| enable_cross_zone_load_balancing | Cross-zone (network) | `bool` | `true` | no |
| enable_http2 | HTTP/2 (application) | `bool` | `true` | no |
| idle_timeout | Idle seconds (application) | `number` | `60` | no |
| desync_mitigation_mode | defensive, strictest, monitor | `string` | `"defensive"` | no |
| preserve_host_header | Forward the client Host header | `bool` | `false` | no |
| access_logs_bucket / access_logs_prefix | Access logs | `string` | `null` | no |
| tags | Tags for all resources | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| arn / arn_suffix | Load balancer identity |
| dns_name / zone_id | For Route53 alias records |
| load_balancer_type | Type created |
| listener_arns | Listeners, for externally owned rules |
| security_group_id | Load balancer security group |
| target_group_arns / _arn_suffixes / _names | Target groups |
<!-- END_TF_DOCS -->

## License

MIT. See [LICENSE](./LICENSE).
