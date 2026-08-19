resource "aws_security_group" "this" {
  # checkov:skip=CKV2_AWS_5:False positive. This SG is attached to the load balancer through security_groups; the reference is resolved through a count index.
  count = var.create_security_group ? 1 : 0

  name_prefix = "${var.name}-"
  description = "Security group for the ${var.name} load balancer"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, { Name = "${var.name}-sg" })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "this" {
  for_each = var.create_security_group ? var.ingress_rules : {}

  security_group_id = aws_security_group.this[0].id
  description       = "Allow ${each.key}"

  from_port   = each.value.from_port
  to_port     = each.value.to_port
  ip_protocol = each.value.ip_protocol

  cidr_ipv4                    = each.value.cidr_ipv4
  prefix_list_id               = each.value.prefix_list_id
  referenced_security_group_id = each.value.source_security_group_id

  tags = var.tags
}

# The load balancer only needs to reach its targets inside the VPC
resource "aws_vpc_security_group_egress_rule" "to_vpc" {
  count = var.create_security_group ? 1 : 0

  security_group_id = aws_security_group.this[0].id
  description       = "Allow outbound traffic to targets within the VPC"
  ip_protocol       = "-1"
  cidr_ipv4         = var.vpc_cidr

  tags = var.tags
}
