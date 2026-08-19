region = "us-east-1"
name   = "example-alb"

# application for HTTP routing; network for TCP, TLS or UDP workloads
load_balancer_type = "application"

# Internal: no public addresses. Traffic arrives through a CloudFront VPC
# origin, so the load balancer never faces the internet.
internal = true

vpc_id     = "vpc-00000000000000000"
vpc_cidr   = "10.20.0.0/16"
subnet_ids = ["subnet-00000000000000001", "subnet-00000000000000002"]

# HTTPS only: there is no port 80 listener, so plaintext connections are
# refused rather than redirected. The certificate lives in this region.
listeners = {
  https = {
    port            = 443
    protocol        = "HTTPS"
    certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/00000000-0000-0000-0000-000000000000"

    # TLS 1.3 only. Swap for ELBSecurityPolicy-TLS13-1-2-2021-06 if clients
    # that cannot negotiate 1.3 still need to connect.
    ssl_policy = "ELBSecurityPolicy-TLS13-1-3-2021-06"

    # Requests matching no rule are answered here instead of reaching a
    # backend
    default_action_type = "fixed-response"
  }
}

target_groups = {
  api = {
    port              = 8080
    health_check_path = "/health"
  }

  # Long-lived connections: slower drain and session affinity
  websocket = {
    port                 = 8081
    health_check_path    = "/ws/health"
    deregistration_delay = 120
    stickiness_enabled   = true
  }
}

listener_rules = {
  api = {
    listener_key     = "https"
    priority         = 100
    target_group_key = "api"
    path_patterns    = ["/api/*"]
  }

  websocket = {
    listener_key     = "https"
    priority         = 110
    target_group_key = "websocket"
    path_patterns    = ["/ws/*"]
  }
}

# For an internal load balancer, allow the VPC. For an internet-facing one
# fronted by CloudFront, use the managed prefix list instead of a CIDR.
ingress_rules = {
  vpc = {
    from_port = 443
    to_port   = 443
    cidr_ipv4 = "10.20.0.0/16"
  }

  # cloudfront = {
  #   from_port      = 443
  #   to_port        = 443
  #   prefix_list_id = "pl-3b927c52" # com.amazonaws.global.cloudfront.origin-facing
  # }
}

# --- Network load balancer -------------------------------------------------
#
# The same module builds an NLB — for example as the target of an API Gateway
# VPC Link, or for a protocol an ALB cannot parse.
#
# load_balancer_type = "network"
#
# listeners = {
#   tcp = {
#     port             = 443
#     protocol         = "TCP"
#     target_group_key = "api"
#   }
# }
#
# target_groups = {
#   api = {
#     port     = 8080
#     protocol = "TCP"
#     # A TCP health check has no path; switch to HTTP to check the app itself
#     health_check_protocol = "HTTP"
#     health_check_path     = "/health"
#     preserve_client_ip    = true
#   }
# }
#
# listener_rules = {}  # a network load balancer routes by port

# The bucket policy must allow the ELB log delivery service
# access_logs_bucket = "example-lb-logs-123456789012"
# access_logs_prefix = "example-lb"

tags = {
  Project   = "example"
  ManagedBy = "terraform"
}
