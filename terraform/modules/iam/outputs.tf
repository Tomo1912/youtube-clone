output "cluster_role_arn" {
  description = "EKS Cluster IAM Role ARN"
  value       = aws_iam_role.cluster.arn
}

output "cluster_role_name" {
  description = "EKS Cluster IAM Role Name"
  value       = aws_iam_role.cluster.name
}

output "node_group_role_arn" {
  description = "EKS Node Group IAM Role ARN"
  value       = aws_iam_role.node_group.arn
}

output "node_group_role_name" {
  description = "EKS Node Group IAM Role Name"
  value       = aws_iam_role.node_group.name
}
