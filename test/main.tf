terraform {
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 6.0" }
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
    google  = { source = "hashicorp/google", version = "~> 7.0" }
  }
}

variable "gcp_endpoint" { type = string }

provider "aws" {}

provider "azurerm" {
  features {}
}

provider "google" {
  project                 = "cloudemu-local"
  access_token            = "test"
  storage_custom_endpoint = "${var.gcp_endpoint}/storage/v1/"
}

resource "aws_s3_bucket" "photos" {
  bucket = "photos"
}

resource "aws_sqs_queue" "jobs" {
  name = "jobs"
}

resource "azurerm_resource_group" "app" {
  name     = "app"
  location = "westeurope"
}

resource "google_storage_bucket" "backups" {
  name     = "backups"
  location = "US"
}
