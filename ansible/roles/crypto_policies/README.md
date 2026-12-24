# crypto_policies

The crypto_policies role controls Rocky Linux crypto-policies.

Its use is currently to enable Post-Quantum key exchange in OpenSSH on Rocky Linux 9.

## Variables

- `crypto_policies_selected_policy`: Optional string. Default `"DEFAULT"` on RL8, `"DEFAULT:PQ"` on RL9
