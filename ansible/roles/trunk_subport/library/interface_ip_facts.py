#!/usr/bin/python
# pylint: disable=missing-module-docstring
# -*- coding: utf-8 -*-

# Copyright: (c) 2026, StackHPC
# Apache 2 License
import json

from ansible.module_utils.basic import AnsibleModule  # pylint: disable=import-error

ANSIBLE_METADATA = {
    "metadata_version": "0.1",
    "status": ["preview"],
    "supported_by": "community",
}

DOCUMENTATION = """
---
module: interfaces_ip_facts
short_description: Get information about interfaces and ip addresses via the `ip --json address` utility
version_added: "0.0"
description: >
    Get information about interfaces using ip --json address and compute shortest_interface_by_ip
    shortest_interface_by_ip is hard to compute in pure jinja, and it is used to try to avoid the hard
    limit on interface names.
options
requirements:
    - "python >= 3.6"
author:
    - Eric Le Lay, StackHPC
"""

EXAMPLES = """
TODO
"""


def run_module():  # pylint: disable=missing-function-docstring
    module_args = {}

    module = AnsibleModule(argument_spec=module_args, supports_check_mode=True)
    shortest_interface_by_ip = {}
    result = {
        "changed": False,
        "ansible_facts": {
            "shortest_interface_by_ip": shortest_interface_by_ip,
            "interface_ip_json": [],
        },
    }

    _, stdout, _ = module.run_command(
        ["ip", "--json", "address"],
        check_rc=True,
    )
    info = json.loads(stdout)
    result["ansible_facts"]["interface_ip_json"] = info
    for itf in info:
        ip_v4_addresses = [
            a["local"] for a in itf.get("addr_info", []) if a.get("family") == "inet"
        ]
        all_names = [itf["ifname"]] + itf.get("altnames", [])  # noqa: RUF005
        shortest_name = sorted(all_names, key=(lambda x: (len(x), x)))[0]
        for ip in ip_v4_addresses:
            if ip in shortest_interface_by_ip:
                module.warn(
                    f"ip address {ip} already known for {shortest_interface_by_ip[ip]}, overriding with {shortest_name}"
                )
            shortest_interface_by_ip[ip] = shortest_name
    module.exit_json(**result)


def main():  # pylint: disable=missing-function-docstring
    run_module()


if __name__ == "__main__":
    main()
