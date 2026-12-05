# ECS-PROJECT

Build, containerise and deploy an application with Docker, Terraform and Amazon ECS, served over HTTPS on a custom domain and deployed automatically with GitHub Actions.

**Live at:** `https://aws.zainabf.co.uk`

## Contents

- [ECS-PROJECT](#ecs-project)
  - [Contents](#contents)
  - [Architecture](#architecture)
  - [Project structure](#project-structure)
  - [Demo](#demo)
  - [Deploying it yourself](#deploying-it-yourself)
  - [Tearing it down](#tearing-it-down)
  - [How I built it](#how-i-built-it)
    - [1. Git setup](#1-git-setup)
    - [2. Running the app locally](#2-running-the-app-locally)
    - [3. Containerising with Docker](#3-containerising-with-docker)
      - [Verifying the app works](#verifying-the-app-works)
      - [Pinning the base image with a SHA](#pinning-the-base-image-with-a-sha)
    - [4. Pushing the image to ECR](#4-pushing-the-image-to-ecr)
    - [5. AWS infrastructure (manual)](#5-aws-infrastructure-manual)
    - [6. AWS infrastructure (Terraform)](#6-aws-infrastructure-terraform)
    - [7. CI/CD with GitHub Actions](#7-cicd-with-github-actions)
  - [Troubleshooting](#troubleshooting)

## Architecture

![Architecture diagram](Images/diagram1.png)

## Project structure

```
ECS-PROJECT/
├── .github/workflows/
│   ├── app.yml            # Build Docker image and push to ECR
│   ├── tfplan.yml         # Preview infrastructure changes
│   ├── tfapply.yml        # Create or update infrastructure
│   └── tfdestroy.yml      # Tear down infrastructure
├── app/                   # Application source code
├── terraform/
│   ├── bootstrap/         # One-time setup: S3 state bucket, ECR repo, OIDC roles
│   ├── modules/
│   │   ├── acm/           # SSL certificate
│   │   ├── alb/           # Load balancer and listeners
│   │   ├── dns/           # Route 53 record
│   │   ├── ecs/           # Cluster, task definition and service
│   │   └── networking/    # VPC, subnets, gateways, route tables
│   └── main.tf            # Calls each module
└── dockerfile             # Builds the app's image
```

## Demo

The app running on the custom domain over HTTPS, with the password-protected manager page:

<p align="center">
  <img src="Images/pipeline/cicdiapp.png" alt="App on custom domain" width="49%">
  <img src="Images/passwordapp.png" alt="Password page" width="49%">
</p>

![alt text](Images/quiz.png)
## Deploying it yourself

1. **Set up DNS.** Create a Route 53 hosted zone for the subdomain and add its NS records in Cloudflare.
2. **Run the bootstrap once, by hand.** This creates the S3 state bucket, the ECR repo and the OIDC roles GitHub uses to log in to AWS.
   ```bash
   cd terraform/bootstrap
   terraform init
   terraform apply
   ```
3. **Add the app password as a GitHub secret** called `MANAGER_PASSWORD`.
4. **Push to `main`.** The pipeline builds the image, pushes it to ECR and runs Terraform.
5. **Check it works.** Visit `https://aws.zainabf.co.uk`, and `/manager` to test the password.

## Tearing it down

1. **Main project:** run the `tfdestroy` workflow, or `terraform destroy` from the `terraform` folder.
2. **Bootstrap (optional):** `terraform destroy` from `terraform/bootstrap`. The state bucket costs very little, so it can be left for next time.

## How I built it

### 1. Git setup

- Ran `git init`, set my name and email with `git config --global`, and created an SSH key for GitHub.
- Added, committed and pushed to `main`.

![Git push](Images/Git/image.png)

### 2. Running the app locally

The app is [Razzia](https://github.com/Ralex91/Razzia), an open-source quiz platform written in JavaScript/TypeScript (Node.js 24, pnpm 10.16+).

**Getting the code:**

```bash
git clone https://github.com/Ralex91/Razzia.git app
rm -rf app/.git          # disconnect it from the original repo
```

I also added a `/health` route for health checks:

```powershell
Set-Content -Path app\packages\web\public\health -Value '{"status":"ok"}' -NoNewline
```

**Running it locally without Docker:**

1. Installed pnpm with `npm install -g pnpm`, and installed Node.js 24.
2. Checked the versions:

   ![Node versions](Images/LocalApp/nodejs.png)

3. Copied `.env.example` to `.env` and set `MANAGER_PASSWORD=<password>` (no spaces or quotes).
4. Ran `pnpm install`, `pnpm build`, then `pnpm start`, keeping that window open.
5. As the host, went to `http://localhost:3000/manager` and entered the password to set up a game:

   ![Game running locally](Images/LocalApp/GAME.png)

6. As a player, went to `http://localhost:3000` and entered the PIN from the host to join.

### 3. Containerising with Docker

The dockerfile uses:

- **A multi-stage build** (2 stages) to keep the final image small.
- **`node:24-alpine`** as the base image, which is much smaller than `slim`, so it costs less to store.
- **A pinned image digest (SHA)** instead of a tag (see below).
- **A non-root user.**
- **No secrets.** The password comes from the `.env` file at run time.

```bash
docker run -d --name razzia --env-file app/.env -p 80:3000 -p 3001:3001 razzia:v2
```

**Multi-stage build vs normal build:** the size has reduced.

![Multi-stage vs normal build](Images/LocalApp/multistage.png)

**Alpine vs Slim base image:** v4 is Slim and v5 is Alpine, which is much smaller.

![Alpine vs slim](Images/LocalApp/alpine.png)

#### Verifying the app works

**Docker container running:**

![Container running](Images/LocalApp/container.png)

**Running in Docker Desktop:**

![Docker Desktop](Images/LocalApp/dockerdesktop.png)

**App working, and lets me log in with the password:**

![App login](Images/LocalApp/app.png)

**Health check with `curl http://localhost:80/health`:**

![Health check in terminal](Images/LocalApp/health.png)

**`/health` in the browser at `http://localhost:80/health`:**

![Health check in browser](Images/LocalApp/health2.png)

#### Pinning the base image with a SHA

Using the image's digest (SHA) instead of a tag means every build uses exactly the same base image, so nothing breaks because of an unexpected update. I found it with:

```bash
docker buildx imagetools inspect node:24-alpine
```

![Finding the image digest](Images/commitsha.png)

Then used that digest for the base image in the dockerfile.

### 4. Pushing the image to ECR

1. Created a private ECR repository called `razzia`.
2. Logged in, tagged and pushed the image using the push commands from the ECR console:
   ```bash
   aws ecr get-login-password --region eu-west-2 | docker login --username AWS --password-stdin <account-id>.dkr.ecr.eu-west-2.amazonaws.com
   docker tag razzia:v3 <account-id>.dkr.ecr.eu-west-2.amazonaws.com/razzia:v3
   docker push <account-id>.dkr.ecr.eu-west-2.amazonaws.com/razzia:v3
   ```
3. Verified with `aws ecr describe-repositories`.

| <p align="center">
  <img src="Images/ecr/ecr.png" alt="Image in ECR" width="49%">
  <img src="Images/ecr/image.png" alt="describe-repositories" width="49%">
</p>

### 5. AWS infrastructure (manual)

Before automating anything, I built it by hand in the console to understand each part.

**Networking:**

| Resource | Purpose |
|---|---|
| Internet gateway | Gives the VPC access to the internet |
| 2 public subnets | The load balancer needs subnets in two Availability Zones |
| 1 private subnet | Holds the ECS tasks. It must share an AZ with a public subnet so the load balancer can reach it |
| NAT gateway | Lets the private app reach the internet for updates, without being reachable from it |
| Load balancer security group | Allows HTTP and HTTPS in from the internet |
| ECS security group | Allows port 3000 in from the load balancer only |

**Deploying the app:**

1. **Load balancer:** `razzia-app-load-balancer`, internet-facing, in both public subnets, with a new target group on port 3000.
2. **ECR repository:** the private `razzia` repo from the previous step.
3. **ECS cluster:** a Fargate cluster called `razzia-cluster`, so there are no servers to manage.
4. **Task definition:** `razzia-task-definition`, the blueprint for the container.

**Adding the app password:**

- Created a secret in AWS Secrets Manager called `razzia-app-password`, storing the password as `MANAGER_PASSWORD`.

![Secret in Secrets Manager](Images/ecr/secret.png)

- Created a task execution role with `AmazonECSTaskExecutionRolePolicy` (lets ECS pull the image from ECR and write logs to CloudWatch), plus a small extra policy allowing `secretsmanager:GetSecretValue` on this secret only.
- In the task definition, added the `MANAGER_PASSWORD` variable with value type `ValueFrom`, set to the secret's ARN ending in `:MANAGER_PASSWORD::`.

![Role for the task definition](Images/ecr/ren.png)

![Secret in task definition](Images/ecr/ssm.png)

**Adding the image from the ECR repo:**

![Image from ECR](Images/ecr/12.png)

**Port mappings for the task definition:**

![Port mappings](Images/ecr/port.png)

**Creating the service and linking the load balancer:** created a service in the cluster, using the existing load balancer, the 80:HTTP listener and the port 3000 target group.

```
Visitor → listener (80) → target group (3000) → ECS task (3000)
```

**HTTPS and custom domain:**

- Created a Route 53 hosted zone for `aws.zainabf.co.uk`, with an alias A record pointing at the load balancer.

![Route 53 record](Images/ecr/route53.png)

- Added the hosted zone's four name servers to Cloudflare, so the subdomain points to AWS.

![Cloudflare NS records](Images/ecr/cloudflare.png)

**Adding an HTTPS listener:**

- Added an HTTPS (443) listener forwarding to the same target group, and requested a new ACM certificate for it.

![Requesting the SSL certificate](Images/ecr/sslcert.png)

- Used DNS validation, let ACM create the validation record in Route 53, waited for **Issued**, then attached the certificate to the listener.
- Allowed port 443 in the load balancer's security group, and changed the HTTP (80) listener to redirect to HTTPS.

![HTTP redirect to HTTPS](Images/ecr/http.png)

**App working on `https://aws.zainabf.co.uk`:**

![App over HTTPS](Images/ecr/httpsapp.png)

```
Visitor → HTTPS listener (443, ACM certificate) → target group (3000) → ECS task (3000)
Visitor → HTTP listener (80) → redirect to HTTPS
```

**Load balancer resource map:**

![Load balancer resource map](Images/ecr/resourcemap.png)

### 6. AWS infrastructure (Terraform)

I then rebuilt everything above in Terraform, split into modules (networking, ALB, ACM, DNS, ECS).

**Terraform plan:**

![Terraform plan](Images/terraform/plan.png)

**S3 backend:** the `bootstrap` folder runs on its own, before the main project. It creates the S3 bucket that stores Terraform's state, and writes `backend.hcl` so the main project knows where to find it.

![S3 backend](Images/terraform/s3backend.png)

**Steps to deployment:**

1. **Make sure the Route 53 hosted zone exists**, with its NS records added in Cloudflare.

   ![NS records](Images/terraform/ns.png)

2. **Create the remote state bucket** (first time only):
   ```bash
   cd terraform/bootstrap
   terraform init
   terraform apply
   ```
3. **Connect the main project to the S3 backend** (after this, a plain `terraform init` is enough):
   ```bash
   cd ..
   terraform init -backend-config=backend.hcl -migrate-state
   ```
4. **Deploy:**
   ```bash
   terraform plan
   terraform apply
   ```
5. **Push the app image to ECR** using the push commands from the ECR console (Docker needs to be running).
6. **Check the app works** on `https://aws.zainabf.co.uk`:

| | |
|:---:|:---:|
| ![App](Images/terraform/app.png) | ![App](Images/terraform/app2.png) |

**Works!**

![Logged in](Images/terraform/app3.png)

**If the password is wrong or not configured correctly:**

![Wrong password](Images/terraform/app5.png)

### 7. CI/CD with GitHub Actions

Terraform creates the cluster, service, load balancer, IAM roles and first task definition. After that, new versions of the app arrive through the pipeline.

**Workflows** (in `.github/workflows/`):

- `app.yml` builds the image and pushes it to ECR.
- `tfplan.yml`, `tfapply.yml` and `tfdestroy.yml` run Terraform.

**Logging in to AWS without stored keys (OIDC):** the bootstrap's `oidc.tf` creates two IAM roles, one for pushing to ECR and one for running Terraform. GitHub gets a short-lived token, swaps it for temporary AWS credentials, and those expire when the workflow ends.

```
GitHub workflow → OIDC token → AWS STS → assume IAM role → temporary credentials
```

Each workflow needs this permission to request the token:

```yml
permissions:
  id-token: write
  contents: read
```

Then it assumes the role created by the bootstrap:

```yml
- name: Configure AWS Credentials
  uses: aws-actions/configure-aws-credentials@v4
  with:
    role-to-assume: arn:aws:iam::<account-id>:role/github-actions-role
    aws-region: eu-west-1

- name: Login to ECR
  uses: aws-actions/amazon-ecr-login@v2
```

**Pipeline runs:**

 <p align="center">
  <img src="Images/1.png" alt="Pipeline" width="49%">
  <img src="Images/2.png" alt="Pipeline" width="49%">
</p>

<p align="center">
  <img src="Images/3.png" alt="Pipeline" width="49%">
  <img src="Images/4.png" alt="Pipeline" width="49%">
</p>

<p align="center">
  <img src="Images/applypipeline.png" alt="Pipeline" width="49%">
  <img src="Images/apppipeline.png" alt="Pipeline" width="49%">
</p>


## Troubleshooting

**1. OIDC login failing**

- **Error:** `Not authorized to perform sts:AssumeRoleWithWebIdentity`
- **Cause:** the role's trust policy expected the token's `sub` value to be `repo:zainabx78/ECS-PROJECT:ref:refs/heads/main`. GitHub actually sends a version with the account and repo IDs added: `repo:zainabx78@183125446/ECS-PROJECT@1447584041:ref:refs/heads/main`.
- **How I found it:** added a temporary debug step that decoded the token and printed its contents.
- **Fix:** updated the `sub` condition in both trust policies to match, then re-applied the bootstrap. The numeric IDs are actually safer, because names can be reused but IDs can't.

**2. Docker push returning 403 Forbidden**

- **Cause:** before uploading, Docker checks whether the image already exists. That check needs `ecr:BatchGetImage`, which my push policy didn't have. A 403 means the login worked but a permission was missing.
- **Fix:** added `ecr:BatchGetImage` to the policy in `oidc.tf`, still limited to my repo only.

**3. Terraform's `app_password` variable not set**

- **Cause:** the password lives in `terraform.tfvars`, which is in `.gitignore`, so GitHub never sees it.
- **Fix:** stored it as a GitHub secret and passed it to Terraform. Terraform automatically reads any variable starting with `TF_VAR_`:
  ```yml
  env:
    TF_VAR_app_password: ${{ secrets.MANAGER_PASSWORD }}
  ```
- **Trade-offs:** the password now lives in three places (GitHub, local tfvars, Secrets Manager), and it's written to the Terraform state, so the state bucket must stay private and encrypted.
- **Possible improvement:** create the secret once by hand and have Terraform only reference it, so Secrets Manager is the single place it lives.

**4. Image tagged `latest` not found**

- **Cause:** Terraform looked for `latest`, but the pipeline tags images with the commit SHA.
- **Fix:** added an `image_tag` variable, used it in the task definition, and passed the SHA in from the pipeline. The build-and-push step must run before Terraform so the image exists.
  ```yml
  env:
    TF_VAR_image_tag: ${{ github.sha }}
  ```

**5. ECS subnets given as a single value instead of a list**

- **Error:** `Inappropriate value for attribute "subnets": set of string required, but have string.`
- **Cause:** the ECS service's `subnets` setting always expects a list, even with only one subnet. I passed a single subnet ID.
- **Fix:** wrapped the value in square brackets to make it a list of one:
  ```hcl
  subnets = [var.private-subnet.id]
  ```

**6. Load balancer egress rule rejected**

- **Error:** `InvalidParameterValue: Invalid value '3000' for IP protocol. Unknown protocol.`
- **Cause:** I put the port number in `ip_protocol`, which expects the type of traffic, not a port.
- **Fix:** set the protocol to `tcp` and put the port in `from_port` and `to_port`, so the load balancer can only send traffic out on the container port:
  ```hcl
  ip_protocol = "tcp"
  from_port   = 3000
  to_port     = 3000
  ```

**7. Container crashing on startup in ECS**

- **Error:** `EACCES: permission denied, mkdir '/app/config'`, then the task stopped with exit code 1.
- **Cause:** the app creates a `config` folder when it starts. The container runs as a non-root user, but `WORKDIR /app` creates the `/app` folder as root, so the app user can't create new folders inside it.
- **Why it worked before:** running the app locally had already created a `config` folder in my `app` folder, and building the image on my computer copied it in. The pipeline builds from GitHub, where that folder isn't committed, so the app had to create it and couldn't.
- **Fix:** created the folder in the dockerfile and gave the app user ownership, before switching users:
  ```dockerfile
  RUN mkdir -p /app/config && chown app:app /app/config
  ```