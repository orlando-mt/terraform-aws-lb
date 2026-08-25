variable "name" {
  description = "Name of the load balancer. Target group names derive from it"
  type        = string
}

variable "load_balancer_type" {
  description = <<-EOT
    Type of load balancer:
      - application: HTTP routing by path, host and header, with WAF and
        fixed responses. The default for web traffic and APIs.
      - network: layer 4 for TCP, TLS and UDP. Use it for protocols an
        application load balancer cannot parse, for static addresses, or as
        the target of an API Gateway VPC Link.
  EOT
  type        = string
  default     = "application"

  validation {
    condition     = contains(["application", "network"], var.load_balancer_type)
    error_message = "load_balancer_type must be application or network."
  }
}

variable "internal" {
  description = "Create an internal load balancer with no public addresses. Keep true when traffic arrives through CloudFront VPC origins or a private network"
  type        = bool
  default     = true
}

variable "vpc_id" {
  description = "VPC of the load balancer and its target groups"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR of the VPC, used to scope the security group egress toward the targets"
  type        = string

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be a valid CIDR block."
  }
}

variable "subnet_ids" {
  description = "Subnets for the load balancer, in at least two availability zones"
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "A load balancer requires subnets in at least two availability zones."
  }
}

# --- Listeners -------------------------------------------------------------

variable "listeners" {
  description = <<-EOT
    Listeners, keyed by a short name. Each entry supports:
      - port (required).
      - protocol (optional, HTTPS): HTTPS for an application load balancer;
        TCP, TLS, UDP or TCP_UDP for a network one.
      - certificate_arn / ssl_policy: required for HTTPS and TLS, and the
        certificate must be issued in the load balancer's own region. The
        default policy negotiates TLS 1.3 only; use
        ELBSecurityPolicy-TLS13-1-2-2021-06 to keep 1.2 available for older
        clients.
      - additional_certificate_arns: extra certificates on the same listener,
        for serving several domains.
      - default_action_type (optional): forward or, on an application load
        balancer, fixed-response for requests matching no rule.
      - target_group_key: required when forwarding.

    An application load balancer accepts HTTPS listeners only. A plaintext
    listener redirecting to HTTPS still accepts the connection and still
    exposes the first request, so the module does not create one; put the
    redirect at the CDN instead.
  EOT
  type = map(object({
    port     = number
    protocol = optional(string, "HTTPS")

    certificate_arn             = optional(string)
    ssl_policy                  = optional(string, "ELBSecurityPolicy-TLS13-1-3-2021-06")
    additional_certificate_arns = optional(list(string), [])

    default_action_type = optional(string, "forward")
    target_group_key    = optional(string)

    fixed_response_content_type = optional(string, "application/json")
    fixed_response_body         = optional(string, "{\"message\":\"Not found\"}")
    fixed_response_status_code  = optional(string, "404")
  }))

  validation {
    condition     = length(var.listeners) > 0
    error_message = "At least one listener is required."
  }

  validation {
    condition = var.load_balancer_type != "application" || alltrue([
      for l in var.listeners : l.protocol == "HTTPS"
    ])
    error_message = "An application load balancer accepts HTTPS listeners only. Put any HTTP to HTTPS redirect at the CDN."
  }

  validation {
    condition = var.load_balancer_type != "network" || alltrue([
      for l in var.listeners : contains(["TCP", "TLS", "UDP", "TCP_UDP"], l.protocol)
    ])
    error_message = "A network load balancer accepts TCP, TLS, UDP or TCP_UDP listeners."
  }

  validation {
    condition = alltrue([
      for l in var.listeners :
      !contains(["HTTPS", "TLS"], l.protocol) || l.certificate_arn != null
    ])
    error_message = "certificate_arn is required for HTTPS and TLS listeners."
  }

  validation {
    condition = alltrue([
      for l in var.listeners : l.default_action_type != "forward" || l.target_group_key != null
    ])
    error_message = "target_group_key is required when default_action_type is forward."
  }

  validation {
    condition = var.load_balancer_type != "network" || alltrue([
      for l in var.listeners : l.default_action_type == "forward"
    ])
    error_message = "A network load balancer can only forward: fixed responses and redirects are application load balancer features."
  }
}

# --- Target groups ---------------------------------------------------------

variable "target_groups" {
  description = <<-EOT
    Target groups owned by this load balancer, keyed by a short name. Each
    entry supports:
      - port / protocol: HTTP or HTTPS for an application load balancer;
        TCP, TLS, UDP or TCP_UDP for a network one.
      - target_type (optional, ip): ip for Fargate and awsvpc tasks,
        instance for EC2, lambda for a function (application only).
      - health_check_protocol (optional): defaults to the target group
        protocol on an application load balancer and to TCP on a network one.
        A TCP check has no path or matcher.
      - deregistration_delay (optional, 30): drain time. The AWS default of
        300 makes deployments needlessly slow.
      - preserve_client_ip / proxy_protocol_v2 / connection_termination:
        network load balancer only.
      - stickiness_enabled and, on an application load balancer,
        stickiness_type, duration and cookie name.
  EOT
  type = map(object({
    name             = optional(string)
    port             = optional(number, 8080)
    protocol         = optional(string, "HTTP")
    target_type      = optional(string, "ip")
    protocol_version = optional(string, "HTTP1")

    health_check_protocol            = optional(string)
    health_check_path                = optional(string, "/health")
    health_check_port                = optional(string, "traffic-port")
    health_check_matcher             = optional(string, "200")
    health_check_interval            = optional(number, 30)
    health_check_timeout             = optional(number, 5)
    health_check_healthy_threshold   = optional(number, 2)
    health_check_unhealthy_threshold = optional(number, 3)

    deregistration_delay = optional(number, 30)
    slow_start           = optional(number, 0)

    preserve_client_ip     = optional(bool)
    proxy_protocol_v2      = optional(bool, false)
    connection_termination = optional(bool, false)

    stickiness_enabled     = optional(bool, false)
    stickiness_type        = optional(string, "lb_cookie")
    stickiness_duration    = optional(number, 86400)
    stickiness_cookie_name = optional(string)

    tags = optional(map(string), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for tg in var.target_groups : contains(["ip", "instance", "lambda", "alb"], tg.target_type)
    ])
    error_message = "target_type must be ip, instance, lambda or alb."
  }

  validation {
    condition = var.load_balancer_type != "application" || alltrue([
      for tg in var.target_groups : contains(["HTTP", "HTTPS"], tg.protocol)
    ])
    error_message = "An application load balancer takes HTTP or HTTPS target groups."
  }

  validation {
    condition = var.load_balancer_type != "network" || alltrue([
      for tg in var.target_groups : contains(["TCP", "TLS", "UDP", "TCP_UDP"], tg.protocol)
    ])
    error_message = "A network load balancer takes TCP, TLS, UDP or TCP_UDP target groups."
  }

  validation {
    condition = alltrue([
      for tg in var.target_groups :
      tg.health_check_protocol == null ? true : contains(["HTTP", "HTTPS", "TCP"], tg.health_check_protocol)
    ])
    error_message = "health_check_protocol must be HTTP, HTTPS or TCP."
  }
}

# --- Listener rules --------------------------------------------------------

variable "listener_rules" {
  description = <<-EOT
    Rules attached to a listener, keyed by a short name and evaluated by
    ascending priority. Application load balancers only: a network load
    balancer routes by listener port and has no rules.

    Each entry supports listener_key, priority, action_type (forward,
    redirect or fixed-response), target_group_key, and at least one
    condition: path_patterns, host_headers, source_ips, or an
    http_header_name with http_header_values.
  EOT
  type = map(object({
    listener_key     = string
    priority         = number
    action_type      = optional(string, "forward")
    target_group_key = optional(string)

    path_patterns      = optional(list(string), [])
    host_headers       = optional(list(string), [])
    source_ips         = optional(list(string), [])
    http_header_name   = optional(string)
    http_header_values = optional(list(string), [])

    redirect_host        = optional(string, "#{host}")
    redirect_path        = optional(string, "/#{path}")
    redirect_port        = optional(string, "#{port}")
    redirect_protocol    = optional(string, "#{protocol}")
    redirect_query       = optional(string, "#{query}")
    redirect_status_code = optional(string, "HTTP_301")

    fixed_response_content_type = optional(string, "application/json")
    fixed_response_body         = optional(string)
    fixed_response_status_code  = optional(string, "404")
  }))
  default = {}

  validation {
    condition     = var.load_balancer_type == "application" || length(var.listener_rules) == 0
    error_message = "listener_rules apply to application load balancers only; a network load balancer routes by listener port."
  }

  validation {
    condition = alltrue([
      for r in var.listener_rules : contains(["forward", "redirect", "fixed-response"], r.action_type)
    ])
    error_message = "action_type must be forward, redirect or fixed-response."
  }

  validation {
    condition = alltrue([
      for r in var.listener_rules : r.action_type != "forward" || r.target_group_key != null
    ])
    error_message = "target_group_key is required for rules with action_type forward."
  }

  validation {
    condition = alltrue([
      for r in var.listener_rules :
      length(r.path_patterns) + length(r.host_headers) + length(r.source_ips) > 0 || r.http_header_name != null
    ])
    error_message = "Every rule needs at least one condition."
  }

  validation {
    condition = alltrue([
      for listener_key in distinct([for r in var.listener_rules : r.listener_key]) :
      length([for r in var.listener_rules : r.priority if r.listener_key == listener_key]) ==
      length(distinct([for r in var.listener_rules : r.priority if r.listener_key == listener_key]))
    ])
    error_message = "Listener rule priorities must be unique within each listener."
  }
}

# --- Security group --------------------------------------------------------

variable "create_security_group" {
  description = "Create a security group for the load balancer. Network load balancers support security groups, but only when set at creation"
  type        = bool
  default     = true
}

variable "additional_security_group_ids" {
  description = "Extra security groups attached to the load balancer"
  type        = list(string)
  default     = []
}

variable "ingress_rules" {
  description = <<-EOT
    Inbound rules for the load balancer security group, keyed by a short
    name. Each entry sets from_port, to_port, ip_protocol and exactly one
    source: cidr_ipv4, prefix_list_id or source_security_group_id.

    Use the com.amazonaws.global.cloudfront.origin-facing prefix list to
    accept only CloudFront on an internet-facing load balancer; AWS keeps it
    current, unlike a hand-maintained address list.
  EOT
  type = map(object({
    from_port                = number
    to_port                  = number
    ip_protocol              = optional(string, "tcp")
    cidr_ipv4                = optional(string)
    prefix_list_id           = optional(string)
    source_security_group_id = optional(string)
  }))
  default = {}

  validation {
    condition = alltrue([
      for r in var.ingress_rules :
      length(compact([r.cidr_ipv4, r.prefix_list_id, r.source_security_group_id])) == 1
    ])
    error_message = "Each ingress rule needs exactly one source: cidr_ipv4, prefix_list_id or source_security_group_id."
  }
}

# --- Behaviour and logging -------------------------------------------------

variable "enable_deletion_protection" {
  description = "Prevent the load balancer from being deleted"
  type        = bool
  default     = true
}

variable "enable_cross_zone_load_balancing" {
  description = "Network load balancer only: balance across zones. Traffic crossing zones is billed, but without it a zone with fewer targets receives the same share of requests"
  type        = bool
  default     = true
}

variable "enable_http2" {
  description = "Application load balancer only: enable HTTP/2 between clients and the load balancer"
  type        = bool
  default     = true
}

variable "idle_timeout" {
  description = "Application load balancer only: seconds an idle connection is kept open. Raise it for long polling or streaming responses"
  type        = number
  default     = 60
}

variable "desync_mitigation_mode" {
  description = "Application load balancer only: how ambiguous requests are handled — defensive, strictest or monitor"
  type        = string
  default     = "defensive"

  validation {
    condition     = contains(["defensive", "strictest", "monitor"], var.desync_mitigation_mode)
    error_message = "desync_mitigation_mode must be defensive, strictest or monitor."
  }
}

variable "preserve_host_header" {
  description = "Application load balancer only: forward the Host header exactly as the client sent it"
  type        = bool
  default     = false
}

variable "access_logs_bucket" {
  description = "S3 bucket receiving access logs. The bucket policy must allow the ELB log delivery service"
  type        = string
  default     = null
}

variable "access_logs_prefix" {
  description = "Prefix for the access logs"
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags applied to all resources"
  type        = map(string)
  default     = {}
}
