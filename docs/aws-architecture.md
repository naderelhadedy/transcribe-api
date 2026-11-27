# AWS Architecture

Two EC2 instances run in one VPC in `us-east-1`:

- The **app instance** receives requests from the internet.
- The **GPU instance** runs the model and accepts traffic only from the app instance.

## Diagram

```mermaid
flowchart LR
    client["Client"]
    hf["Hugging Face<br/><small>model weights</small>"]

    subgraph aws["AWS us-east-1 · VPC"]
        app["App instance · t3.small<br/><small>FastAPI in Docker</small>"]
        gpu["GPU instance · g6.xlarge<br/><small>vLLM in Docker</small>"]
        params["SSM Parameter Store<br/><small>HF token</small>"]
    end

    client -- "POST /transcribe<br/>:8000" --> app
    app -- "private IP :8000" --> gpu
    gpu -- "download weights" --> hf
    gpu -- "read HF token<br/>(IAM role)" --> params
```

## Components

| Component | Role |
| --- | --- |
| App instance (t3.small) | Receives transcription requests and forwards the audio to vLLM |
| GPU instance (g6.xlarge, NVIDIA L4 24 GB) | Runs vLLM with `cohere-transcribe-arabic-07-2026` in BF16 |
| SSM Parameter Store | Holds the Hugging Face token, encrypted |

## How they communicate

| From | To | How |
| --- | --- | --- |
| Client | App instance | HTTP on port 8000 (public) |
| App instance | GPU instance | HTTP on port 8000, over the private IP |
| GPU instance | Hugging Face | HTTPS, to download model weights on first boot |
| GPU instance | Parameter Store | AWS API over HTTPS, to read the HF token at every boot |

The GPU instance has no public port open, so the model can only be reached through the app instance.

## What Terraform creates

### Network

| Resource | What it is for |
| --- | --- |
| VPC | A private network in AWS that holds both instances, kept apart from other resources in the account |
| Public subnet | The address range inside the VPC where both instances live. "Public" means it has a route to the internet |
| Internet gateway | The door between the VPC and the internet. The client reaches the app through it, and the GPU instance uses it to download model weights from Hugging Face |
| Route table | Tells traffic from the subnet to go through the internet gateway when its destination is outside the VPC |
| Route table association | Attaches the route table to the subnet. This link is what makes the subnet public |

Traffic between the app and GPU instances stays inside the VPC over private IPs and never goes through the internet gateway.

### Firewall (security groups)

| Security group | Inbound rule |
| --- | --- |
| App instance | Allows port 8000 from `ingress_cidr`. The default is `0.0.0.0/0` (anyone) for short-lived testing over plain HTTP; set it to `x.x.x.x/32` to allow a single IP |
| GPU instance | Allows port 8000 from the app instance's security group only |

Outbound traffic from both is allowed to `egress_cidr`, which defaults to `0.0.0.0/0` (anywhere).

### Secrets and permissions

| Resource | What it is for |
| --- | --- |
| SSM parameter `/transcribe-api/hf-token` | Stores the Hugging Face token as an encrypted SecureString |
| IAM role | The GPU instance's identity. Only EC2 may use it |
| IAM policy | Lets the role read that one parameter and nothing else |
| Instance profile | Attaches the role to the GPU instance |

How the token travels:

1. You set `TF_VAR_hf_token` in your shell. Terraform sends the value to Parameter Store but never saves it in the plan or the state.
2. At every boot, a service on the GPU instance uses the IAM role to fetch the token and writes it to `/run/secrets/hf_token`. That folder lives in memory only, so the token is never written to disk.
3. Docker Compose mounts the file into the vLLM container as a secret. `HF_TOKEN_PATH` tells vLLM where to read it.

The token never appears in the repo, the Terraform state, the instance's startup script, environment variables or `docker inspect`.

### Instances

| Instance | Startup |
| --- | --- |
| App instance (t3.small) | Installs Docker and runs the API container |
| GPU instance (g6.xlarge) | Fetches the HF token, then runs vLLM in Docker. The image comes with the NVIDIA driver and Docker already installed |

There is no shell access to either instance (no SSH, no open port 22).

### Outputs

- App instance public IP: the address clients call
- GPU instance private IP: the address the app uses to reach vLLM

### Possible additions

- **ECR repository (later):** stores the API's Docker image
