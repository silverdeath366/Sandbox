output "vpc_id" {
  description = "ID of the VPC"
  value       = aws_vpc.main.id
}

output "vpc_cidr_block" {
  description = "CIDR block of the VPC"
  value       = aws_vpc.main.cidr_block
}

output "public_subnet_id" {
  description = "ID of the first public subnet (for backwards compatibility)"
  value       = aws_subnet.public[0].id
}

output "public_subnet_ids" {
  description = "IDs of all public subnets"
  value       = aws_subnet.public[*].id
}

output "private_subnet_id" {
  description = "ID of the first private subnet (for backwards compatibility)"
  value       = aws_subnet.private[0].id
}

output "private_subnet_ids" {
  description = "IDs of all private subnets"
  value       = aws_subnet.private[*].id
}

output "public_subnet_cidr" {
  description = "CIDR block of the first public subnet (for backwards compatibility)"
  value       = aws_subnet.public[0].cidr_block
}

output "private_subnet_cidr" {
  description = "CIDR block of the first private subnet (for backwards compatibility)"
  value       = aws_subnet.private[0].cidr_block
}

output "nat_gateway_id" {
  description = "ID of the NAT Gateway"
  value       = aws_nat_gateway.main.id
}

output "nat_gateway_public_ip" {
  description = "Public IP of the NAT Gateway"
  value       = aws_eip.nat.public_ip
}

