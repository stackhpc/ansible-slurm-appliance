
locals {
  # Convert trunk_subport_networks map of lists to list, for use in for_each
  flat_trunk_subports = var.use_trunk ? flatten([
    for parent_network, subports in var.trunk_subport_networks : [
      for subport in subports : {
        parent_network     = parent_network
        parent_network_net = one([for n in var.networks : n if n.network == parent_network])
        network            = subport.network
        subnet             = subport.subnet
        vlan_id            = subport.vlan_id
      }
    ]
  ]) : []

  # Map node names to trunk parent port IP addresses from var.ip_addresses by node index
  trunk_parent_ips = {
    for pair in var.use_trunk ? setproduct(range(length(var.nodes)), keys(var.trunk_subport_networks)) : [] :
    "${var.nodes[pair[0]]}-${pair[1]}" => try(var.ip_addresses[pair[1]][pair[0]], null)
  }

  # Map "<node>-<subport network>" keys to trunk subport IP addresses from var.ip_addresses
  trunk_subport_ips = {
    for pair in var.use_trunk ? setproduct(range(length(var.nodes)), local.flat_trunk_subports) : [] :
    "${var.nodes[pair[0]]}-${pair[1].network}" => try(var.ip_addresses[pair[1].network][pair[0]], null)
  }

  # Map "<subport network>" keys to cidr of the chosen subnet
  trunk_subport_cidr = {
    for net in(var.use_trunk ? local.flat_trunk_subports : []) :
    net.network => data.openstack_networking_subnet_v2.trunk_subport_subnet[net.subnet].cidr
  }
}

data "openstack_networking_network_v2" "network" {

  for_each = { for net in var.networks : net.network => net }

  name = each.value.network
}

data "openstack_networking_subnet_v2" "subnet" {

  for_each = { for net in var.networks : net.network => net }

  name = each.value.subnet
}

data "openstack_networking_network_v2" "trunk_parent_network" {

  for_each = toset(keys(var.trunk_subport_networks))

  name = each.key
}

data "openstack_networking_network_v2" "trunk_subport_network" {

  for_each = toset(local.flat_trunk_subports[*].network)

  name = each.key
}

data "openstack_networking_subnet_v2" "trunk_subport_subnet" {

  for_each = toset(local.flat_trunk_subports[*].subnet)

  name = each.key
}

resource "openstack_networking_port_v2" "trunk_parent" {
  for_each = {
    for pair in var.use_trunk ? setproduct(var.nodes, keys(var.trunk_subport_networks)) : [] :
    "${pair[0]}-${pair[1]}" => pair
  }
  name       = "${var.cluster_name}-${each.value[0]}-${each.value[1]}"
  network_id = data.openstack_networking_network_v2.trunk_parent_network[each.value[1]].id
  dynamic "fixed_ip" {
    for_each = local.trunk_parent_ips["${each.value[0]}-${each.value[1]}"] == null ? [] : [local.trunk_parent_ips["${each.value[0]}-${each.value[1]}"]]
    content {
      ip_address = fixed_ip.value
    }
  }
  lifecycle {
    ignore_changes = [extra_dhcp_option]
  }
}

resource "openstack_networking_port_v2" "trunk_subport" {
  for_each = {
    for pair in var.use_trunk ? setproduct(var.nodes, local.flat_trunk_subports) : [] :
    "${pair[0]}-${pair[1].network}" => pair
  }
  name       = "${var.cluster_name}-${each.value[0]}-trunk-subport-${each.value[1].network}"
  network_id = data.openstack_networking_network_v2.trunk_subport_network[each.value[1].network].id
  dynamic "fixed_ip" {
    for_each = local.trunk_subport_ips[each.key] != null ? [local.trunk_subport_ips[each.key]] : []
    content {
      ip_address = fixed_ip.value
    }
  }
  lifecycle {
    ignore_changes = [extra_dhcp_option]
  }
}

resource "openstack_networking_trunk_v2" "trunk" {
  for_each = {
    for pair in var.use_trunk ? setproduct(var.nodes, keys(var.trunk_subport_networks)) : [] :
    "${pair[0]}-${pair[1]}" => pair
  }
  name           = "${var.cluster_name}-${each.value[0]}-trunk-${each.value[1]}"
  admin_state_up = "true"
  port_id        = openstack_networking_port_v2.trunk_parent["${each.value[0]}-${each.value[1]}"].id

  dynamic "sub_port" {
    for_each = var.use_trunk ? var.trunk_subport_networks[each.value[1]] : []
    content {
      port_id           = openstack_networking_port_v2.trunk_subport["${each.value[0]}-${sub_port.value.network}"].id
      segmentation_id   = sub_port.value.vlan_id
      segmentation_type = "vlan"
    }
  }
}

output "trunk_subport_networks" {
  value = var.trunk_subport_networks
}
