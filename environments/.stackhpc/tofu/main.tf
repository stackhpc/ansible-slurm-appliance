# This terraform configuration uses the site terraform, so that is checked by CI.

terraform {
  required_version = ">= 0.14"
  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "~>3.0.0"
    }
  }
}

variable "environment_root" {
  type        = string
  description = "Path to environment root, automatically set by activate script"
}

variable "cluster_name" {
  type        = string
  description = "Name for cluster, used as prefix for resources - set by environment var in CI"
}

variable "os_version" {
  type        = string
  description = "RL8 or RL9"
  default     = "RL9"
}

variable "cluster_image" {
  description = "single image for all cluster nodes, keyed by os_version - a convenience for CI"
  type        = map(string)
}

# tflint-ignore: terraform_typed_variables
variable "cluster_networks" {}

# tflint-ignore: terraform_typed_variables
variable "vnic_types" {
  default = {}
}

# tflint-ignore: terraform_typed_variables
variable "state_volume_type" {
  default = null
}

# tflint-ignore: terraform_typed_variables
variable "home_volume_type" {
  default = null
}

# tflint-ignore: terraform_typed_variables
variable "control_node_flavor" {}

# tflint-ignore: terraform_typed_variables
variable "other_node_flavor" {}

variable "gpu_node_flavor" {
  type    = string
  default = null
}

variable "gpu_node_count" {
  type    = number
  default = 0
}

variable "gpu_image_id" {
  type    = string
  default = "null" # renders in hosts.yml as "null" -> Ansible None/jinja none
}

variable "gpu_root_volume_size" {
  type    = number
  default = null
}

variable "gpu_root_volume_type" {
  type    = string
  default = null
}

# tflint-ignore: terraform_typed_variables
variable "volume_backed_instances" {
  default = false
}

variable "key_pair" {
  type        = string
  description = "Name of existing keypair"
  default     = "slurm-app-ci"
}

data "openstack_images_image_v2" "cluster" {
  name        = var.cluster_image[var.os_version]
  most_recent = true
}

module "cluster" {
  source = "../../site/tofu/"

  cluster_name        = var.cluster_name
  cluster_networks    = var.cluster_networks
  vnic_types          = var.vnic_types
  key_pair            = var.key_pair
  cluster_image_id    = data.openstack_images_image_v2.cluster.id
  control_node_flavor = var.control_node_flavor

  login = {
    head = {
      nodes  = ["login-0"]
      flavor = var.other_node_flavor
    }
  }
  compute = {
    standard = { # NB: can't call this default!
      nodes                = ["compute-0", "compute-1"]
      flavor               = var.other_node_flavor
      compute_init_enable  = ["compute", "chrony", "etc_hosts", "nfs", "basic_users", "eessi", "tuned", "cacerts", "nhc", "mounts", "journald"]
      ignore_image_changes = true
    }
    # Normally-empty partition for testing:
    extra = {
      nodes = []
      #nodes = ["extra-0", "extra-1"]
      flavor = var.other_node_flavor
    }
    cuda = {
      # Only deploy GPU nodes if the flavor is defined (via cloud .tfvars file) AND
      # there's a non-zero node count (CI writes an .auto.tfvars file)
      nodes                   = var.gpu_node_flavor == null ? [] : [for i in range(var.gpu_node_count) : "gpu-${i}"]
      flavor                  = var.gpu_node_flavor
      image_id                = var.gpu_image_id
      volume_backed_instances = true
      root_volume_type        = var.gpu_root_volume_type
      root_volume_size        = var.gpu_root_volume_size
    }
  }

  volume_backed_instances = var.volume_backed_instances

  environment_root = var.environment_root
  # Can reduce volume size a lot for short-lived CI clusters:
  state_volume_size = 10
  home_volume_size  = 20

  state_volume_type = var.state_volume_type
  home_volume_type  = var.home_volume_type

}
