output "listener_arns" {
  description = "Listener ARNs, for services attaching their own rules"
  value       = module.lb.listener_arns
}

output "security_group_id" {
  description = "Security group of the load balancer, to reference from the targets"
  value       = module.lb.security_group_id
}

output "dns_name" {
  description = "DNS name of the load balancer"
  value       = module.lb.dns_name
}

output "target_group_arns" {
  description = "Target groups created by the module"
  value       = module.lb.target_group_arns
}
