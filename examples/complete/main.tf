provider "aws" {
  region = var.region
}

module "lb" {
  source = "../../"

  name               = var.name
  load_balancer_type = var.load_balancer_type
  internal           = var.internal

  vpc_id     = var.vpc_id
  vpc_cidr   = var.vpc_cidr
  subnet_ids = var.subnet_ids

  listeners      = var.listeners
  target_groups  = var.target_groups
  listener_rules = var.listener_rules

  ingress_rules = var.ingress_rules

  access_logs_bucket = var.access_logs_bucket
  access_logs_prefix = var.access_logs_prefix

  tags = var.tags
}
