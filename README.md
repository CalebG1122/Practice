# CCDC Debian 12 service recovery

Keep the seven entry points beside `common.sh` in a trusted directory. Each entry point has `--help`. Run one service at a time from a console on the Debian 12 Splunk host. Each run logs to `/root/ccdc/rebuild.log` and prints its backup directory. Review the backup location before attempting another repair.

| Script | Purpose |
| --- | --- |
| `ssh.sh` | Rebuilds the Debian-style SSH configuration, moves SSH drop-ins to the backup, and checks the daemon. Keep console access and test a new remote login before closing an existing connection. The original `PURGE_KEYS=1` option moves authorized keys and can lock users out. |
| `chrony.sh` | Rebuilds the NTP configuration and checks the service. The supplied configuration serves NTP to any client the firewall permits. |
| `snmp.sh` | Configures SNMP v2c read-only and queries sysName. Supply the approved `SNMP_COMMUNITY` in the environment for this script and the checker. |
| `tftp.sh` | Configures the optional upload-enabled TFTP service. Its defaults are `/srv/tftp` and UDP transfer ports `5000:5099`. Run it when the inject calls for it. |
| `splunk.sh` | Backs up local configuration, reports manifest findings, and restarts Splunk. If reinstalling with `SPLUNK_PKG`, use a trusted, version-matched installer or archive. |
| `firewall.sh` | Checks and applies a team-reviewed, complete nftables file as one live transaction. Set `CHECK_ONLY=1` to validate without applying. Use a self-contained file and review its scorer access, AD egress, TFTP rules if applicable, and SSH console rollback before applying. The script prints a rollback command and leaves persistence to the team. |
| `check.sh` | Reports local checks and returns a nonzero status if any fail. It makes no service or firewall changes. |

## Practice-host verification

From the extracted folder, run the syntax and help checks on Debian 12.

```bash
for script in ./*.sh; do bash -n "$script" || exit; done
for script in ssh chrony snmp tftp splunk firewall check; do
  bash "$script.sh" --help || exit
done
```

From a console, validate the candidate with `sudo CHECK_ONLY=1 bash firewall.sh team.nft`. Apply only on the practice host first with `sudo bash firewall.sh team.nft`. Confirm the rollback command is usable from the console.

Run `sudo bash check.sh` with the approved SNMP environment supplied under sudo. From a separate client on the scorer's path, verify a new SSH login, NTP response, SNMP sysName, Splunk Web, and authenticated Splunk management on TCP 8089. Verify AD connectivity from Splunk, any scored ICMP and TFTP behavior, and the Quotient scoreboard. Check post-reboot behavior if the competition requires it. Listener checks and the local firewall policy check do not establish remote reachability.

The package passed static packaging checks in Windows. Bash execution and live Debian 12 and Quotient checks remain pending.
