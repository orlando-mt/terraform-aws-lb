locals {
  is_alb = var.load_balancer_type == "application"
  is_nlb = var.load_balancer_type == "network"

  # Extra certificates, flattened so each one is an independent resource
  listener_certificates = merge([
    for listener_key, listener in var.listeners : {
      for cert in listener.additional_certificate_arns :
      "${listener_key}-${basename(cert)}" => {
        listener_key    = listener_key
        certificate_arn = cert
      }
    }
  ]...)
}

resource "aws_lb" "this" {
  name               = var.name
  load_balancer_type = var.load_balancer_type
  internal           = var.internal

  subnets         = var.subnet_ids
  security_groups = concat(var.create_security_group ? [aws_security_group.this[0].id] : [], var.additional_security_group_ids)

  enable_deletion_protection = var.enable_deletion_protection

  # A network load balancer bills cross-zone traffic, so the choice is left
  # open; an application load balancer always balances across zones.
  enable_cross_zone_load_balancing = local.is_nlb ? var.enable_cross_zone_load_balancing : true

  # Application load balancer only. Rejecting malformed headers is what
  # closes request smuggling against the backends.
  enable_http2               = local.is_alb ? var.enable_http2 : null
  idle_timeout               = local.is_alb ? var.idle_timeout : null
  drop_invalid_header_fields = local.is_alb ? true : null
  desync_mitigation_mode     = local.is_alb ? var.desync_mitigation_mode : null
  preserve_host_header       = local.is_alb ? var.preserve_host_header : null

  dynamic "access_logs" {
    for_each = var.access_logs_bucket != null ? [1] : []
    content {
      enabled = true
      bucket  = var.access_logs_bucket
      prefix  = var.access_logs_prefix
    }
  }

  tags = merge(var.tags, { Name = var.name })
}

# ---------------------------------------------------------------------------
# Target groups.
#
# Groups declared here belong to the load balancer's own configuration. A
# service that owns its own lifecycle — an ECS service, for instance — is
# better off creating its target group next to itself and attaching a rule to
# a listener this module exposes.
# ---------------------------------------------------------------------------

resource "aws_lb_target_group" "this" {
  for_each = var.target_groups

  name        = coalesce(each.value.name, "${var.name}-${each.key}")
  port        = each.value.port
  protocol    = each.value.protocol
  target_type = each.value.target_type
  vpc_id      = var.vpc_id

  protocol_version     = local.is_alb && each.value.target_type != "lambda" ? each.value.protocol_version : null
  deregistration_delay = each.value.deregistration_delay
  slow_start           = local.is_alb ? each.value.slow_start : null

  # Network load balancer only: keep the client address visible to the
  # target, and terminate connections when a target is deregistered instead
  # of letting them linger.
  preserve_client_ip     = local.is_nlb ? each.value.preserve_client_ip : null
  proxy_protocol_v2      = local.is_nlb ? each.value.proxy_protocol_v2 : null
  connection_termination = local.is_nlb ? each.value.connection_termination : null

  dynamic "stickiness" {
    for_each = each.value.stickiness_enabled ? [1] : []
    content {
      enabled = true
      # An application load balancer tracks sessions with a cookie; a network
      # one can only pin by source address.
      type            = local.is_alb ? each.value.stickiness_type : "source_ip"
      cookie_duration = local.is_alb ? each.value.stickiness_duration : null
      cookie_name     = local.is_alb && each.value.stickiness_type == "app_cookie" ? each.value.stickiness_cookie_name : null
    }
  }

  health_check {
    enabled  = true
    protocol = each.value.target_type == "lambda" ? null : coalesce(each.value.health_check_protocol, local.is_alb ? each.value.protocol : "TCP")
    port     = each.value.health_check_port
    interval = each.value.health_check_interval

    # A TCP health check has no path or matcher, and its timeout is fixed
    path    = local.uses_http_health_check[each.key] ? each.value.health_check_path : null
    matcher = local.uses_http_health_check[each.key] ? each.value.health_check_matcher : null
    timeout = each.value.health_check_timeout

    healthy_threshold   = each.value.health_check_healthy_threshold
    unhealthy_threshold = each.value.health_check_unhealthy_threshold
  }

  tags = merge(var.tags, each.value.tags, { Name = coalesce(each.value.name, "${var.name}-${each.key}") })

  lifecycle {
    create_before_destroy = true
  }
}

locals {
  uses_http_health_check = {
    for k, tg in var.target_groups : k => tg.target_type != "lambda" && contains(
      ["HTTP", "HTTPS"],
      coalesce(tg.health_check_protocol, local.is_alb ? tg.protocol : "TCP")
    )
  }
}

# ---------------------------------------------------------------------------
# Listeners.
#
# An application load balancer serves HTTPS only: there is no plaintext
# listener redirecting to it, because a redirect still accepts the connection
# and still exposes the first request. A network load balancer takes TCP, TLS
# and UDP listeners as the workload requires.
# ---------------------------------------------------------------------------

resource "aws_lb_listener" "this" {
  # checkov:skip=CKV_AWS_103:The listener ssl_policy defaults to ELBSecurityPolicy-TLS13-1-3-2021-06, which negotiates TLS 1.3 only. Checkov cannot resolve optional() defaults inside an object variable.
  for_each = var.listeners

  load_balancer_arn = aws_lb.this.arn
  port              = each.value.port
  protocol          = each.value.protocol

  ssl_policy      = contains(["HTTPS", "TLS"], each.value.protocol) ? each.value.ssl_policy : null
  certificate_arn = contains(["HTTPS", "TLS"], each.value.protocol) ? each.value.certificate_arn : null

  default_action {
    type = each.value.default_action_type

    target_group_arn = each.value.default_action_type == "forward" ? aws_lb_target_group.this[each.value.target_group_key].arn : null

    dynamic "fixed_response" {
      for_each = each.value.default_action_type == "fixed-response" ? [1] : []
      content {
        content_type = each.value.fixed_response_content_type
        message_body = each.value.fixed_response_body
        status_code  = each.value.fixed_response_status_code
      }
    }
  }

  tags = var.tags
}

resource "aws_lb_listener_certificate" "this" {
  for_each = local.listener_certificates

  listener_arn    = aws_lb_listener.this[each.value.listener_key].arn
  certificate_arn = each.value.certificate_arn
}

# ---------------------------------------------------------------------------
# Listener rules. Application load balancers only: a network load balancer
# routes by listener port, with no rules of its own.
# ---------------------------------------------------------------------------

resource "aws_lb_listener_rule" "this" {
  for_each = local.is_alb ? var.listener_rules : {}

  listener_arn = aws_lb_listener.this[each.value.listener_key].arn
  priority     = each.value.priority

  action {
    type = each.value.action_type

    target_group_arn = each.value.action_type == "forward" ? aws_lb_target_group.this[each.value.target_group_key].arn : null

    dynamic "redirect" {
      for_each = each.value.action_type == "redirect" ? [1] : []
      content {
        host        = each.value.redirect_host
        path        = each.value.redirect_path
        port        = each.value.redirect_port
        protocol    = each.value.redirect_protocol
        query       = each.value.redirect_query
        status_code = each.value.redirect_status_code
      }
    }

    dynamic "fixed_response" {
      for_each = each.value.action_type == "fixed-response" ? [1] : []
      content {
        content_type = each.value.fixed_response_content_type
        message_body = each.value.fixed_response_body
        status_code  = each.value.fixed_response_status_code
      }
    }
  }

  dynamic "condition" {
    for_each = length(each.value.path_patterns) > 0 ? [1] : []
    content {
      path_pattern {
        values = each.value.path_patterns
      }
    }
  }

  dynamic "condition" {
    for_each = length(each.value.host_headers) > 0 ? [1] : []
    content {
      host_header {
        values = each.value.host_headers
      }
    }
  }

  # Matching a header is how a load balancer verifies a request arrived
  # through CloudFront rather than directly.
  dynamic "condition" {
    for_each = each.value.http_header_name != null ? [1] : []
    content {
      http_header {
        http_header_name = each.value.http_header_name
        values           = each.value.http_header_values
      }
    }
  }

  dynamic "condition" {
    for_each = length(each.value.source_ips) > 0 ? [1] : []
    content {
      source_ip {
        values = each.value.source_ips
      }
    }
  }

  tags = var.tags
}
