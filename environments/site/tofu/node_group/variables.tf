variable "nodes" {
  type        = list(string)
  description = "List of node names for node group"
}

variable "flavor" {
  type        = string
  description = "Name of flavor for node group"
}

variable "cluster_name" {
  type = string
}

variable "cluster_domain_suffix" {
  type    = string
  default = "invalid"
}

variable "key_pair" {
  type        = string
  description = "Name of an existing keypair in OpenStack"
}

variable "image_id" {
  type        = string
  description = "ID of image for the node group"
}

variable "environment_root" {
  type        = string
  description = "Path to environment root, automatically set by activate script"
}

variable "vnic_types" {
  type    = map(string)
  default = {}
}

variable "volume_backed_instances" {
  description = "Whether to use volumes for root disks"
  type        = bool
  default     = false
}

variable "root_volume_size" {
  description = "Size of volume for root volumes if using volume backed instances, in Gb"
  type        = number
  default     = 40
}

variable "root_volume_type" {
  type    = string
  default = null
}

variable "extra_volumes" {
  description = <<-EOF
        Mapping defining additional volumes to create and attach.
        Keys are unique volume name.
        Values are a mapping with:
            size: Size of volume in GB
            volume_type: Optional. Type of volume, or cloud default
        **NB**: The order in /dev is not guaranteed to match the mapping
        EOF
  type = map(
    object({
      size        = optional(number)
      volume_type = optional(string)
    })
  )
  default  = {}
  nullable = false
}

variable "security_group_ids" {
  type     = list(string)
  nullable = false
}

variable "control_address" {
  description = "Name/address of control node"
  type        = string
}

variable "compute_init_enable" {
  type        = list(string)
  description = "Groups to activate for ansible-init compute rebuilds"
  default     = []
  nullable    = false
}

variable "ignore_image_changes" {
  type        = bool
  description = "Whether to ignore changes to the image_id parameter"
  default     = false
  nullable    = false
}

variable "networks" {
  type = list(map(string))
}

variable "fip_addresses" {
  type        = list(string)
  description = <<-EOT
        List of addresses of floating IPs to associate with nodes,
        in same order as nodes parameter. The floating IPs must already be
        allocated to the project.
    EOT
  default     = []
  nullable    = false
}

variable "fip_network" {
  type        = string
  description = <<-EOT
        Name of network containing ports to attach FIPs to. Only required if multiple
        networks are defined.
    EOT
  default     = ""
  nullable    = false
}

variable "ip_addresses" {
  type        = map(list(string))
  description = <<-EOT
        Mapping of list of fixed IP addresses for nodes, keyed by network name,
        or by trunk parent/subport network ID, in same order as nodes parameter.
        For any networks not specified here the cloud will select addresses.

        NB: Changing IP addresses after deployment may hit terraform provider bugs.
    EOT
  default     = {}
  nullable    = false
  validation {
    condition = length(setsubtract(keys(var.ip_addresses), concat(
      var.networks[*].network,
      var.trunk_subport_networks != null ? keys(var.trunk_subport_networks) : [],
      var.trunk_subport_networks != null ? flatten([for subports in values(var.trunk_subport_networks) : subports[*].network]) : [],
    ))) == 0
    error_message = "Keys in ip_addresses for nodegroup \"${var.group_name}\" must match network names or the trunk parent/subport network name"
  }
  validation {
    condition     = alltrue([for v in values(var.ip_addresses) : length(v) >= length(var.nodes)])
    error_message = "Lists in ip_addresses for nodegroup \"${var.group_name}\" must be at least as long as the nodes list"
  }
}

variable "match_ironic_node" {
  type        = bool
  description = "Whether to launch instances on the Ironic node of the same name as each cluster node"
  default     = false
  nullable    = false
}

variable "availability_zone" {
  type        = string
  description = "Name of availability zone. If undefined, defaults to 'nova' if match_ironic_node is true, deferred to OpenStack otherwise"
  default     = null
}

variable "baremetal_nodes" {
  type    = map(string)
  default = {}
}

variable "gateway_ip" {
  type    = string
  default = ""
}

variable "nodename_template" {
  type    = string
  default = ""
}

variable "group_name" {
  type = string
}

# tflint-ignore: terraform_unused_declarations
variable "group_keys" {
  type = list(any)
  validation {
    condition = length(setsubtract(var.group_keys, var.allowed_keys)) == 0
    error_message = <<-EOT
        Node group '${var.group_name}' contains invalid key(s) ${
  join(", ", setsubtract(var.group_keys, var.allowed_keys))}.
        
        Valid keys are ${join(", ", var.allowed_keys)}.
    EOT
}
}

variable "allowed_keys" {
  type = list(any)
  # don't provide a default here as allowed keys may depend on module use
}

variable "config_drive" {
  type = bool
}

variable "additional_cloud_config" {
  type     = string
  default  = ""
  nullable = false
}

variable "additional_cloud_config_vars" {
  type     = map(any)
  default  = {}
  nullable = false
}

variable "server_group_id" {
  type    = string
  default = null
}

variable "trunk_subport_networks" {
  type        = map(list(object({ network = string, subnet = string, vlan_id = string })))
  description = "network, subnet, vlan_id of the networks used as the subports of the trunk."
  default     = {}
  validation {
    condition     = alltrue([for parent_network in keys(var.trunk_subport_networks) : contains(var.networks[*].network, parent_network)])
    error_message = "Keys in trunk_subport_networks must be in cluster_networks or extra_networks. ${jsonencode(keys(var.trunk_subport_networks))} not in ${jsonencode(var.networks[*].network)}"
  }
  validation {
    condition     = length(distinct(flatten([for subports in values(var.trunk_subport_networks) : subports[*].network]))) == length(flatten([for subports in values(var.trunk_subport_networks) : subports[*].network]))
    error_message = "Not 2 subports may have the same network (duplicates in ${jsonencode(flatten([for subports in values(var.trunk_subport_networks) : subports[*].network]))})"
  }
  validation {
    condition     = !var.use_trunk || length(var.trunk_subport_networks) > 0
    error_message = "trunk_subport_networks may not be empty when use_trunk = true"
  }
}

variable "use_trunk" {
  type        = bool
  description = "Whether to use a trunk port for the node's networking. trunk_subport_networks must also be set."
  default     = false
  nullable    = false
}
