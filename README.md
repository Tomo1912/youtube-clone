# YouTube Clone on AWS EKS

[![CI/CD Pipeline](https://github.com/Tomo1912/youtube-clone/actions/workflows/ci-cd.yml/badge.svg)](https://github.com/Tomo1912/youtube-clone/actions/workflows/ci-cd.yml)

A small Node.js app used to practise the full path from a commit to a running service on Kubernetes.
GitHub Actions tests, scans and publishes the image, deploys it to a temporary Kubernetes cluster, and checks that
updates do not drop requests and that the app scales under load. Terraform creates the AWS infrastructure for running
it on EKS. The app itself is simple on purpose and serves mock video data.

**There is no permanent cluster.** The pipeline creates one on the runner and throws it away, which costs nothing.
The EKS cluster was created for a demo and destroyed afterwards.

## Architecture

```mermaid
flowchart LR
    Dev[git push] --> T
    subgraph ci [GitHub Actions, on every push to main]
        T[Test and scan code] --> B[Build and scan image] --> P[Publish image] --> D[Deploy and load test on kind]
    end
    P --> G[(GitHub Container Registry)]
    G --> D
    G -. started by hand .-> ECR[(Amazon ECR)]
    subgraph aws [AWS VPC, 2 availability zones]
        LB[Load balancer] --> EKS[EKS: 2-10 pods on 2 nodes]
    end
    ECR -.-> EKS
```

| Part | What is used |
|---|---|
| App | Node.js 24, Express |
| Pipeline | GitHub Actions, Trivy, kind, GitHub Container Registry |
| Workload | 2-10 replicas (HPA on CPU and memory), health probes, resource limits, disruption budget, non-root container |
| Infrastructure | Terraform modules for VPC, IAM and EKS, plus an ECR repository |
| EKS | Kubernetes 1.36, managed node group of 2 t3.small instances (limits 1-3), Metrics Server |

## Pipeline

1. **Test and scan code:** unit tests, `terraform validate`, Terraform tests with a mocked AWS provider, and a Trivy scan for vulnerable packages and secrets.
2. **Build and scan image:** the image is built once, scanned, and started on Kubernetes to check its health endpoint.
3. **Publish image:** that same image goes to GitHub Container Registry, tagged with the commit SHA.
4. **Deploy to Kubernetes and load test:** the published image is deployed by digest to a new cluster with two worker nodes, and tested.

Any failed test, or a critical or high vulnerability that has a fix, stops the pipeline. Pull requests run stages 1 and 2.

### What the load test checks

| Test | How | Result on 1 January 2027 |
|---|---|---|
| Rolling update | All pods are replaced while four clients keep sending requests. One failed request fails the test. | 16,911 requests, 0 failed |
| Autoscaling | 40 clients send requests until the autoscaler has added at least two pods. | 2 to 4 pods in 40 seconds |

Results of each run are in its summary on the Actions page. The test is in [`scripts/test-deployment.sh`](scripts/test-deployment.sh).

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

While the cluster is up, the **Deploy to AWS EKS** workflow can deploy to it. It is started by hand on the Actions page
and needs the secrets `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`. Use the same IAM user that created the cluster,
because by default only that user has access to it.

## Proof of deployment on EKS

Deployed on 21 January 2026, on Kubernetes 1.29 and an earlier version of this code. The current version has been tested
on kind, but not yet on EKS.

<img width="1920" height="1011" alt="Screenshot 2026-01-21 at 14 03 07" src="https://github.com/user-attachments/assets/f2d91e04-0636-4c10-8bb2-6dd8d3b254f9" />

<img width="1169" height="164" alt="Screenshot 2026-01-21 at 14 03 27" src="https://github.com/user-attachments/assets/35ea95a9-a11d-484e-9ca2-beb5e1de36a7" />

## Known limits

These are choices made to keep a short-lived demo cheap and simple. For production I would change them:

- Only pods scale automatically. Changing the number of nodes by load needs Cluster Autoscaler or Karpenter.
- Nodes are in public subnets, which avoids the cost of a NAT gateway. They belong in private subnets.
- The Kubernetes API endpoint is public. It should be private or limited to known IP addresses.
- Traffic is plain HTTP. HTTPS needs a domain and a certificate.
- The AWS workflow uses long-lived keys. GitHub OIDC with a short-lived role is safer.
- Terraform state is local. A team needs a remote backend with locking.

## License

MIT
