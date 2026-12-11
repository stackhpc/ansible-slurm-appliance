# trunk_subport

This role creates the tagged VLAN network connections following the information populated by OpenTofu in the inventory.

It discovers the parent interface name from its IP address.

## Role Variables

### Set by OpenTofu

- `trunk_subports`: Optional list of dict, (default `[]`). List of subport definitions, containing (fixed_ip_v4, vlan_id, cidr, parent_ip_v4).
