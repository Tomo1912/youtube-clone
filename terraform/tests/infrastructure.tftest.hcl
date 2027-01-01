# Runs with `terraform test`. The AWS provider is mocked, so no account is needed
# and nothing is created.

mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b", "us-east-1c"] }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/mock" }
  }
  mock_resource "aws_eks_cluster" {
    defaults = { certificate_authority = [{ data = "bW9jaw==" }] }
  }
}

run "whole_stack_applies" {
  assert {
    condition     = aws_ecr_repository.app.image_tag_mutability == "IMMUTABLE"
    error_message = "Image tags must be immutable, so a commit SHA always means the same image."
  }
  assert {
    condition     = aws_ecr_repository.app.image_scanning_configuration[0].scan_on_push
    error_message = "Images must be scanned when they are pushed."
  }
}

run "subnets_are_in_two_zones_and_do_not_overlap" {
  module {
    source = "./modules/vpc"
  }
  variables {
    cluster_name = "test"
    vpc_cidr     = "10.20.0.0/16"
  }
  assert {
    condition     = length(distinct(aws_subnet.public[*].availability_zone)) == 2
    error_message = "EKS needs subnets in at least two availability zones."
  }
  assert {
    condition     = aws_subnet.public[0].cidr_block == "10.20.0.0/24" && aws_subnet.public[1].cidr_block == "10.20.1.0/24"
    error_message = "Subnets must be separate /24 blocks inside the VPC range."
  }
  assert {
    condition     = alltrue([for s in aws_subnet.public : s.tags["kubernetes.io/role/elb"] == "1"])
    error_message = "Without this tag Kubernetes cannot create a public load balancer."
  }
}

run "nodes_can_only_read_from_ecr" {
  module {
    source = "./modules/iam"
  }
  variables {
    cluster_name = "test"
  }
  assert {
    condition     = endswith(aws_iam_role_policy_attachment.node_group_registry_policy.policy_arn, "AmazonEC2ContainerRegistryReadOnly")
    error_message = "Nodes only pull images, so they must not have write access to ECR."
  }
}
