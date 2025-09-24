output "vpc_id" {
  description = "ID of the VPC"
  value       = module.vpc[0].vpc_id
}

output "public_subnets" {
  description = "List of public subnet IDs"
  value       = module.vpc[0].public_subnets
}

output "private_subnets" {
  description = "List of private subnet IDs"
  value       = module.vpc[0].private_subnets
}

output "nat_gateway_ids" {
  description = "List of NAT Gateway IDs"
  value       = module.vpc[0].natgw_ids
}

output "availability_zones" {
  description = "AZs used by the VPC"
  value       = module.vpc[0].azs
}
