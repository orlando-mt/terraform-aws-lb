variable "region" {
  description = "AWS region"
  type        = string
}

variable "name" {
  description = "Name of the load balancer"
  type        = string
}

variable "load_balancer_type" {
  description = "application or network"
  type        = string
  default     = "application"
}

variable "internal" {
  description = "Create an internal load balancer"
  type        = bool
  default     = true
}

variable "vpc_id" {
  description = "VPC of the load balancer"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR of the VPC"
  type        = string
}

variable "subnet_ids" {
  description = "Subnets in at least two availability zones"
  type        = list(string)
}

variable "listeners" {
  description = "Listeners on the load balancer"
  type = map(object({
    port                        = number
    protocol                    = optional(string, "HTTPS")
    certificate_arn             = optional(string)
    ssl_policy                  = optional(string, "ELBSecurityPolicy-TLS13-1-2-2021-06")
    additional_certificate_arns = optional(list(string), [])
    default_action_type         = optional(string, "forward")
    target_group_key            = optional(string)
    fixed_response_content_type = optional(string, "application/json")
    fixed_response_body         = optional(string, "{\"message\":\"Not found\"}")
    fixed_response_status_code  = optional(string, "404")
  }))
}

variable "target_groups" {
  description = "Target groups owned by the load balancer"
  type = map(object({
    name                             = optional(string)
    port                             = optional(number, 8080)
    protocol                         = optional(string, "HTTP")
    target_type                      = optional(string, "ip")
    protocol_version                 = optional(string, "HTTP1")
    health_check_protocol            = optional(string)
    health_check_path                = optional(string, "/health")
    health_check_port                = optional(string, "traffic-port")
    health_check_matcher             = optional(string, "200")
    health_check_interval            = optional(number, 30)
    health_check_timeout             = optional(number, 5)
    health_check_healthy_threshold   = optional(number, 2)
    health_check_unhealthy_threshold = optional(number, 3)
    deregistration_delay             = optional(number, 30)
    slow_start                       = optional(number, 0)
    preserve_client_ip               = optional(bool)
    proxy_protocol_v2                = optional(bool, false)
    connection_termination           = optional(bool, false)
    stickiness_enabled               = optional(bool, false)
    stickiness_type                  = optional(string, "lb_cookie")
    stickiness_duration              = optional(number, 86400)
    stickiness_cookie_name           = optional(string)
    tags                             = optional(map(string), {})
  }))
  default = {}
}

variable "listener_rules" {
  description = "Rules attached to the listeners"
  type = map(object({
    listener_key                = string
    priority                    = number
    action_type                 = optional(string, "forward")
    target_group_key            = optional(string)
    path_patterns               = optional(list(string), [])
    host_headers                = optional(list(string), [])
    source_ips                  = optional(list(string), [])
    http_header_name            = optional(string)
    http_header_values          = optional(list(string), [])
    redirect_host               = optional(string, "#{host}")
    redirect_path               = optional(string, "/#{path}")
    redirect_port               = optional(string, "#{port}")
    redirect_protocol           = optional(string, "#{protocol}")
    redirect_query              = optional(string, "#{query}")
    redirect_status_code        = optional(string, "HTTP_301")
    fixed_response_content_type = optional(string, "application/json")
    fixed_response_body         = optional(string)
    fixed_response_status_code  = optional(string, "404")
  }))
  default = {}
}

variable "ingress_rules" {
  description = "Inbound rules for the load balancer security group"
  type = map(object({
    from_port                = number
    to_port                  = number
    ip_protocol              = optional(string, "tcp")
    cidr_ipv4                = optional(string)
    prefix_list_id           = optional(string)
    source_security_group_id = optional(string)
  }))
  default = {}
}

variable "access_logs_bucket" {
  description = "Bucket receiving access logs"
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
