# YouTube Clone on AWS EKS

[![CI/CD Pipeline](https://github.com/Tomo1912/youtube-clone/actions/workflows/ci-cd.yml/badge.svg)](https://github.com/Tomo1912/youtube-clone/actions/workflows/ci-cd.yml)

A small Node.js app used to practise the full path from a commit to a running service on Kubernetes:
Terraform creates the AWS infrastructure, GitHub Actions tests, scans and builds the image, and the image
built from that commit is deployed to EKS. The app itself is simple on purpose and serves mock video data.

**The cluster is not running.** It is created for a demo and destroyed afterwards to avoid the cost.

## Architecture

```mermaid
flowchart LR
    Dev[git push] --> T[Test and scan code]
    subgraph GitHub Actions
        T --> B[Build, scan and test image] --> P[Push to ECR] --> D[Deploy to EKS]
    end
    P --> ECR[(Amazon ECR)]
    D --> EKS
    ECR --> EKS
    subgraph AWS VPC, 2 availability zones
        LB[Load balancer] --> EKS[EKS: 2-10 pods on 2 nodes]
    end
    User --> LB
```

| Part | What is used |
|---|---|
| App | Node.js 24, Express |
| Infrastructure | Terraform modules for VPC, IAM and EKS, plus an ECR repository |
| Kubernetes | 1.36, managed node group of 2 t3.small instances (limits 1-3), Metrics Server |
| Workload | 2 replicas, liveness and readiness probes, resource limits, HPA on CPU and memory |
| Pipeline | GitHub Actions, Trivy |

## Pipeline

1. **Test and scan code:** unit tests, `terraform fmt` and `validate`, Trivy scan for vulnerable packages and secrets.
2. **Build, scan and test image:** the image is built once, scanned, and deployed to a temporary Kubernetes cluster (kind) on the runner, where the health endpoint is checked.
3. **Push to ECR:** that same image is pushed, tagged with the commit SHA. Tags are immutable.
4. **Deploy to EKS:** the SHA-tagged image is deployed and the pipeline waits for the rollout.

A failed test or deployment, or a critical or high vulnerability that has a fix, stops the pipeline.
Stages 3 and 4 are skipped unless the repository variable `DEPLOY_ENABLED` is `true`, because they need a running cluster.

## Run it locally

```bash
npm ci
npm test
npm start        # http://localhost:3000
```

Or with Docker: `docker compose up --build`

## Deploy to AWS

Requires Terraform, kubectl, Docker, and the AWS CLI configured with an account that can create EKS clusters.

```bash
./deploy-eks.sh    # creates everything and prints the URL
./destroy-eks.sh   # deletes everything
```

It costs about $0.20 per hour in us-east-1: $0.10 for the control plane, and the rest for two nodes,
the load balancer and public IPv4 addresses.

To deploy from GitHub Actions while the cluster is up, add the secrets `AWS_ACCESS_KEY_ID` and
`AWS_SECRET_ACCESS_KEY` and set the variable `DEPLOY_ENABLED` to `true`. Use the same IAM user that created
the cluster, because by default only that user has access to it.

## Proof of deployment

First deployed on 21 January 2026, on Kubernetes 1.29 and an earlier version of this code:

<img width="1920" height="1011" alt="Screenshot 2026-01-21 at 14 03 07" src="https://github.com/user-attachments/assets/f2d91e04-0636-4c10-8bb2-6dd8d3b254f9" />

<img width="1169" height="164" alt="Screenshot 2026-01-21 at 14 03 27" src="https://github.com/user-attachments/assets/35ea95a9-a11d-484e-9ca2-beb5e1de36a7" />

## Known limits

These are choices made to keep a short-lived demo cheap and simple. For production I would change them:

- Only pods scale automatically. Changing the number of nodes by load needs Cluster Autoscaler or Karpenter.
- Nodes are in public subnets, which avoids the cost of a NAT gateway. They belong in private subnets.
- The Kubernetes API endpoint is public. It should be private or limited to known IP addresses.
- Traffic is plain HTTP. HTTPS needs a domain and a certificate.
- The pipeline uses long-lived AWS keys. GitHub OIDC with a short-lived role is safer.
- Terraform state is local. A team needs a remote backend with locking.

## License

MIT
