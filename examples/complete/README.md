# Complete example

Creates an internal application load balancer with:

- An HTTPS listener on 443 and no port 80 at all
- Two target groups: an API and a websocket backend with session affinity
  and a longer drain time
- Rules routing `/api/*` and `/ws/*`, and a fixed 404 for anything else, so
  unmatched traffic never reaches a target

[`terraform.tfvars`](./terraform.tfvars) also carries a commented block
turning the same configuration into a network load balancer.

Replace the VPC, subnet and certificate values before applying.

## Usage

```bash
terraform init
terraform plan
terraform apply
```
