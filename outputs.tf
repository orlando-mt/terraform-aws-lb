output "arn" {
  description = "ARN of the load balancer"
  value       = aws_lb.this.arn
}

output "arn_suffix" {
  description = "ARN suffix, needed for CloudWatch metrics and request-based autoscaling"
  value       = aws_lb.this.arn_suffix
}

output "dns_name" {
  description = "DNS name of the load balancer"
  value       = aws_lb.this.dns_name
}

output "zone_id" {
  description = "Hosted zone ID for Route53 alias records"
  value       = aws_lb.this.zone_id
}

output "load_balancer_type" {
  description = "Type created: application or network"
  value       = var.load_balancer_type
}

output "listener_arns" {
  description = "Map of listener keys to ARNs. Services attach their own rules to these"
  value       = { for k, v in aws_lb_listener.this : k => v.arn }
}

output "security_group_id" {
  description = "Security group of the load balancer. Reference it from the targets' inbound rules"
  value       = var.create_security_group ? aws_security_group.this[0].id : null
}

output "target_group_arns" {
  description = "Map of target group keys to ARNs"
  value       = { for k, v in aws_lb_target_group.this : k => v.arn }
}

output "target_group_arn_suffixes" {
  description = "Map of target group keys to ARN suffixes, for CloudWatch metrics"
  value       = { for k, v in aws_lb_target_group.this : k => v.arn_suffix }
}

output "target_group_names" {
  description = "Map of target group keys to names"
  value       = { for k, v in aws_lb_target_group.this : k => v.name }
}
