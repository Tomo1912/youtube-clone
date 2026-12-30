#!/usr/bin/env bash
# Deletes everything deploy-eks.sh created.
set -euo pipefail
cd "$(dirname "$0")"

AWS_REGION=${AWS_REGION:-us-east-1}
CLUSTER_NAME=${CLUSTER_NAME:-youtube-clone-cluster}
export TF_VAR_aws_region="$AWS_REGION" TF_VAR_cluster_name="$CLUSTER_NAME"

read -r -p "Delete the cluster, network and images? (yes/no): " confirm
[ "$confirm" = "yes" ] || { echo "Cancelled."; exit 1; }

# The load balancer is created by Kubernetes, not Terraform. It has to go first,
# or it keeps the VPC in use and Terraform cannot delete it.
if aws eks describe-cluster --region "$AWS_REGION" --name "$CLUSTER_NAME" > /dev/null 2>&1; then
  aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"
  kubectl delete -f kubernetes/deployment.yaml --ignore-not-found --timeout=300s
else
  echo "Cluster not found, skipping the Kubernetes cleanup"
fi

terraform -chdir=terraform init
terraform -chdir=terraform destroy -auto-approve
echo "Done. Check the EC2 load balancer list in the AWS console to be sure nothing is left."
