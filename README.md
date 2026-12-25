# setup-cloudemu

A GitHub Action that starts [cloudemu](https://github.com/stackshy/cloudemu), a local emulator for AWS, Azure, GCP, OCI and Kubernetes. Your tests talk to it instead of a real cloud, so the workflow needs no cloud account and no secrets.

```yaml
steps:
  - uses: actions/checkout@v7
  - uses: stackshy/setup-cloudemu@v1
  - run: aws s3 mb s3://photos
  - run: npm test
```

It downloads a cloudemu release, verifies the checksum, starts it in the background and stops with the job. It runs on Linux and macOS runners and doesn't need Docker.

## What the next steps get

| Cloud | Endpoint | Ready to use |
|---|---|---|
| AWS | `http://127.0.0.1:4566` | The AWS CLI, recent AWS SDKs and the Terraform `aws` provider pick it up from `AWS_ENDPOINT_URL` |
| Azure | `https://127.0.0.1:4568` | The Terraform `azurerm` provider works with an empty `features {}` block on Linux |
| GCP | `http://127.0.0.1:4569` | Pass the `gcp-endpoint` output to your client |
| Kubernetes | `https://127.0.0.1:4570` | Create an EKS, AKS or GKE cluster and use the endpoint it returns |
| OCI | `http://127.0.0.1:4571` | Add `oci` to `providers` |

The `cloudemu` command is on the `PATH` too, so `cloudemu status` and `cloudemu logs` work in later steps.

## Inputs

| Input | Default | |
|---|---|---|
| `version` | `latest` | cloudemu release, for example `v2.16.0`. Pin it if you want the same version on every run |
| `providers` | `aws,azure,gcp` | Clouds to start: `aws`, `azure`, `gcp`, `oci` |
| `args` | | Extra flags for `cloudemu start`, for example `--region eu-west-1 --latency 20ms` ([all flags](https://github.com/stackshy/cloudemu/blob/master/docs/standalone-server.md#flags)) |
| `configure-env` | `true` | Set the environment variables listed below |

## Outputs

`version`, `aws-endpoint`, `azure-endpoint`, `gcp-endpoint`, `oci-endpoint`, `kubernetes-endpoint`, and `ca-cert`, the path of the certificate the Azure endpoint uses.

## Terraform

```yaml
- uses: stackshy/setup-cloudemu@v1
  id: cloudemu
- run: terraform init && terraform apply -auto-approve
  env:
    TF_VAR_gcp_endpoint: ${{ steps.cloudemu.outputs.gcp-endpoint }}
```

```hcl
provider "aws" {}

provider "azurerm" {
  features {}
}

provider "google" {
  project                 = "cloudemu-local"
  access_token            = "test"
  storage_custom_endpoint = "${var.gcp_endpoint}/storage/v1/"
}
```

[test/main.tf](test/main.tf) is the full version. This repository applies it on every change.

## Environment variables

With `configure-env: true` the action sets these for the rest of the job:

- AWS: `AWS_ENDPOINT_URL`, `AWS_ENDPOINT_URL_S3_CONTROL`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION`, `AWS_DEFAULT_REGION`
- Azure: `ARM_METADATA_HOSTNAME`, `ARM_SUBSCRIPTION_ID`, `ARM_TENANT_ID`, `ARM_CLIENT_ID`, `ARM_CLIENT_SECRET`, `ARM_RESOURCE_PROVIDER_REGISTRATIONS`
- TLS: `SSL_CERT_FILE`, `REQUESTS_CA_BUNDLE`, `NODE_EXTRA_CA_CERTS`

**If the same job also deploys to a real cloud, do that in a separate job.** These variables replace your real credentials, so later AWS and Terraform steps would go to the emulator. Or set `configure-env: false` and pass the outputs only where you need them.

## Good to know

- State lives in memory and is gone when the job ends.
- Linux is the best runner for Terraform. On macOS, `azurerm` can't trust the certificate (Go ignores `SSL_CERT_FILE` there), and `aws_s3_bucket` needs `skip_requesting_account_id = true` in the `aws` provider.
- Windows runners are not supported yet.
- cloudemu emulates the cloud APIs. The [coverage pages](https://github.com/stackshy/cloudemu/tree/master/docs/coverage) list what each service supports.

Questions and bugs: [stackshy/cloudemu issues](https://github.com/stackshy/cloudemu/issues).

## License

MIT
