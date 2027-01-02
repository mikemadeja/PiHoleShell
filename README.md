# PiHoleShell

[![PowerShell Gallery Version](https://img.shields.io/powershellgallery/v/PiHoleShell?label=PowerShell%20Gallery)](https://www.powershellgallery.com/packages/PiHoleShell)
[![PowerShell Gallery Downloads](https://img.shields.io/powershellgallery/dt/PiHoleShell)](https://www.powershellgallery.com/packages/PiHoleShell)
[![CI](https://github.com/mikemadeja/PiHoleShell/actions/workflows/PSScriptAnalyzer.yml/badge.svg)](https://github.com/mikemadeja/PiHoleShell/actions/workflows/PSScriptAnalyzer.yml)
[![License: Apache 2.0](https://img.shields.io/github/license/mikemadeja/PiHoleShell)](LICENSE)
![PowerShell 7+](https://img.shields.io/badge/PowerShell-7%2B%20(Core)-blue)

A PowerShell module for automating and scripting against the **Pi-hole v6 REST API** — DNS blocking control, allow/deny lists, groups, stats, and server actions, all from PowerShell.

> This module targets Pi-hole's v6 API only. It will not work against Pi-hole v5 or earlier.

## Table of Contents

- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Getting an API Password](#getting-an-api-password)
- [Quick Start](#quick-start)
- [Command Reference](#command-reference)
- [Example Output](docs/EXAMPLES.md)
- [Testing](#testing)
- [Contributing](#contributing)
- [License](#license)

## Features

- Enable/disable DNS blocking, optionally for a set duration
- Manage allow/deny lists and groups
- Trigger server actions: flush network table, restart DNS, update gravity
- Pull stats, summaries, and diagnostic info
- Every function authenticates and closes its own session automatically — no manual login/logout calls needed

## Requirements

- **PowerShell 7.0+ (Core edition)** — the module refuses to load on Windows PowerShell 5.1 or other editions
- A reachable Pi-hole v6 server and an API app password

## Installation

Install from the [PowerShell Gallery](https://www.powershellgallery.com/packages/PiHoleShell):

```powershell
Install-Module -Name PiHoleShell -Scope CurrentUser
Import-Module -Name PiHoleShell
```

Importing the module checks (at most once every 24 hours, cached) whether a newer release is available and prints a warning if so. This check is skipped entirely when running from a source checkout, and can be disabled by setting `$env:PIHOLESHELL_SKIP_UPDATE_CHECK` to any value.

## Getting an API Password

1. Log into your Pi-hole web interface, then go to **Web Interface / API** settings and select **Configure app password**.

   <img src="https://raw.githubusercontent.com/mikemadeja/PiHoleShell/main/docs/images/webinterfance_api.png" alt="Pi-hole Web Interface / API settings" width="450"/>

2. Copy the generated password, then click **Enable new app password**.

   <img src="https://raw.githubusercontent.com/mikemadeja/PiHoleShell/main/docs/images/configure_app_password.png" alt="Configure app password dialog" width="450"/>

Keep this password secret — anyone with it has full API access to your Pi-hole.

## Quick Start

Connect once, then run commands without repeating the server or password:

```powershell
Connect-PiHole -PiHoleServer "https://pihole.example.com:8489" -Password (Read-Host -AsSecureString -Prompt "Pi-hole password") -IgnoreSsl $true

# Check whether blocking is currently enabled
Get-PiHoleDnsBlockingStatus

# Disable blocking for 5 minutes, then it re-enables automatically
Set-PiHoleDnsBlocking -Blocking False -TimeInSeconds 300

Disconnect-PiHole
```

`Connect-PiHole` logs in once and every command reuses that session, so a script makes one login instead of one per command. If the session expires (after 30 minutes without use, by default) or Pi-hole ends it, the next command logs in again on its own and carries on. For that, the password is kept in memory as a `SecureString`, never on disk. Pass `-NoAutoReconnect` to keep no password; an expired session then asks you to run `Connect-PiHole` again. Pi-hole allows a limited number of sessions at once (16 by default), so end scripts with `Disconnect-PiHole`.

`Connect-PiHole -Password` takes a `SecureString`, so the password never has to be written in a script: use `Read-Host -AsSecureString`, `Get-Secret` from [SecretManagement](https://learn.microsoft.com/powershell/utility-modules/secretmanagement/overview), or the `PIHOLESHELL_PASSWORD` variable below. The other commands still take `-Password` as plain text, as before.

Every function accepts the same core parameters:

| Parameter | Description |
|---|---|
| `-PiHoleServer` | Base URL of your Pi-hole, e.g. `https://pihole.example.com:8489`. Optional after `Connect-PiHole` |
| `-Password` | The app password from [Getting an API Password](#getting-an-api-password), as plain text (a `SecureString` on `Connect-PiHole`). Optional after `Connect-PiHole`, or if `$env:PIHOLESHELL_PASSWORD` is set |
| `-IgnoreSsl` | Skip TLS certificate validation (useful for self-signed certs). Set once on `Connect-PiHole` to apply it to every command |
| `-RawOutput` | Return the unmodified API response instead of a formatted object |

To keep the password out of your commands and scripts, set it once in the `PIHOLESHELL_PASSWORD` environment variable and leave out `-Password`. A `-Password` you pass always takes priority over the variable. With `Connect-PiHole`, the variable is read again whenever it logs in again, instead of being copied.

```powershell
$env:PIHOLESHELL_PASSWORD = "<your-app-password>"
Connect-PiHole -PiHoleServer "https://pihole.example.com:8489" -IgnoreSsl $true
```

### Without Connect-PiHole

You can still pass `-PiHoleServer` and `-Password` to each command, and each one then logs in and out on its own. This also applies to a command given its own `-Password` or a different server while connected, and to jobs and `ForEach-Object -Parallel`, which don't see the session. A `-Password` for the connected server shows a warning, once per `Connect-PiHole`, since leaving it in by mistake means every command still logs in on its own.

```powershell
Get-PiHoleDnsBlockingStatus -PiHoleServer "https://pihole.example.com:8489" -Password "<your-app-password>" -IgnoreSsl $true
```

> **Planned deprecation:** logging in on every command is planned for deprecation in a later version, in favor of `Connect-PiHole`. It works unchanged for now.

## Command Reference

Functions marked 🚧 are still under active development — signatures and output shapes may change. This section is generated from the module's actual exported functions by `tools/Update-ReadmeCommandReference.ps1`, and kept in sync automatically on every `develop` → `main` pull request — don't hand-edit the block below.

See [docs/EXAMPLES.md](docs/EXAMPLES.md) for real, captured output from every function below.

<!-- COMMAND-REFERENCE:START -->
### Actions

| Function | Description |
|---|---|
| `Invoke-PiHoleFlushLogs` | Flushes the DNS logs |
| `Invoke-PiHoleFlushNetwork` | Flushes the network table. This includes removing both all known devices and their associated addresses. |
| `Restart-PiHoleDnsService` | Restarts the pihole-FTL service |
| `Update-PiHoleActionsGravity` | Update Pi-hole's adlists by running pihole -g |

### DNS Control

| Function | Description |
|---|---|
| `Add-PiHoleDnsRecord` | Add a local DNS record |
| `Get-PiHoleDnsBlockingStatus` | Get Pi-hole's current DNS blocking status |
| `Get-PiHoleDnsRecord` | Get local DNS records |
| `Remove-PiHoleDnsRecord` | Remove a local DNS record |
| `Set-PiHoleDnsBlocking` | Enable or disable Pi-hole's DNS blocking |

### Group Management

| Function | Description |
|---|---|
| `Get-PiHoleGroup` | Get groups |
| `New-PiHoleGroup` | Creates a new group |
| `Remove-PiHoleGroup` | Delete one or more groups |
| `Update-PiHoleGroup` | Update a group |

### List Management

| Function | Description |
|---|---|
| `Add-PiHoleList` | Add a new list |
| `Get-PiHoleList` | Get lists |
| `Remove-PiHoleList` | Remove a list |
| `Search-PiHoleListDomain` | Search domains in Pi-hole's lists |
| `Update-PiHoleList` | Update a list |

### Domain Management

| Function | Description |
|---|---|
| `Get-PiHoleDomain` | Get domains |
| `New-PiHoleDomain` | Add a new domain |
| `Remove-PiHoleDomain` | Remove a domain |
| `Update-PiHoleDomain` | Update a domain |

### Client Management

| Function | Description |
|---|---|
| `Get-PiHoleClient` | Get clients |
| `Get-PiHoleClientSuggestion` | Get client suggestions |
| `New-PiHoleClient` | Add a new client |
| `Remove-PiHoleClient` | Remove a client |
| `Update-PiHoleClient` | Update a client |

### Metrics

| Function | Description |
|---|---|
| `Get-PiHoleQuery` | Get queries |
| `Get-PiHoleStatsDatabaseQueryType` | Get query types (long-term database) |
| `Get-PiHoleStatsDatabaseSummary` | Get database content details |
| `Get-PiHoleStatsDatabaseTopClient` | Get top clients (long-term database) |
| `Get-PiHoleStatsDatabaseTopDomain` | Get top domains (long-term database) |
| `Get-PiHoleStatsDatabaseUpstream` | Get metrics about Pi-hole's upstream destinations (long-term database) |
| `Get-PiHoleStatsQuerySuggestions` | Get query filter suggestions |
| `Get-PiHoleStatsQueryType` | Get query types |
| `Get-PiHoleStatsRecentBlocked` | Get most recently blocked domain |
| `Get-PiHoleStatsSummary` | Get overview of Pi-hole activity |
| `Get-PiHoleStatsTopClient` | Get top clients |
| `Get-PiHoleStatsTopDomain` | Get top domains |
| `Get-PiHoleStatsUpstream` | Get metrics about Pi-hole's upstream destinations |

### Configuration & Diagnostics

| Function | Description |
|---|---|
| `Add-PiHoleConfigArrayItem` | Add config array item |
| `Get-PiHoleApiEndpoint` | Get list of available API endpoints |
| `Get-PiHoleConfig` | Get current configuration of Pi-hole |
| `Get-PiHoleConfigProperty` | Get special properties of your Pi-hole configuration |
| `Get-PiHoleDhcpLease` | Get currently active DHCP leases |
| `Get-PiHoleHistory` | Get activity graph data |
| `Get-PiHoleHistoryClient` | Get per-client activity graph data |
| `Get-PiHoleHistoryDatabase` | Get activity graph data (long-term data) |
| `Get-PiHoleHistoryDatabaseClient` | Get per-client activity graph data (long-term data) |
| `Get-PiHoleInfoClient` | Get information about the requesting client |
| `Get-PiHoleInfoDatabase` | Get info about the long-term database |
| `Get-PiHoleInfoFtl` | Get info about various FTL parameters |
| `Get-PiHoleInfoHost` | Get information about the host system |
| `Get-PiHoleInfoLogin` | Get login page information |
| `Get-PiHoleInfoMessage` | Get Pi-hole diagnosis messages |
| `Get-PiHoleInfoMessageCount` | Get count of Pi-hole diagnosis messages |
| `Get-PiHoleInfoMetrics` | Get metrics info |
| `Get-PiHoleInfoSensors` | Get info about various sensors |
| `Get-PiHoleInfoSystem` | Get info about various system parameters |
| `Get-PiHoleInfoVersion` | Get Pi-hole version |
| `Get-PiHoleLogDnsmasq` | Get DNS log content |
| `Get-PiHoleLogFtl` | Get FTL log content |
| `Get-PiHoleLogWebserver` | Get webserver log content |
| `Get-PiHoleNetworkDevice` | Get info about the devices in your local network as seen by your Pi-hole |
| `Get-PiHoleNetworkGateway` | Get info about the gateway of your Pi-hole |
| `Get-PiHoleNetworkInterface` | Get info about the interfaces of your Pi-hole |
| `Get-PiHoleNetworkRoute` | Get info about the routes of your Pi-hole |
| `Get-PiHolePadd` | Get summarized data for PADD |
| `Get-PiHoleTeleporterDownload` | Export Pi-hole settings |
| `Import-PiHoleTeleporter` | Import Pi-hole settings |
| `Remove-PiHoleConfigArrayItem` | Delete config array item |
| `Remove-PiHoleDhcpLease` | Remove a DHCP lease |
| `Remove-PiHoleInfoMessage` | Delete a Pi-hole diagnosis message |
| `Remove-PiHoleNetworkDevice` | Delete a device from the network table |
| `Set-PiHoleConfig` | Change configuration of your Pi-hole |

### Authentication

Session handling is automatic for every command above, but these are available for managing sessions directly:

| Function | Description |
|---|---|
| `Connect-PiHole` | Log in to a Pi-hole once and reuse that session |
| `Disconnect-PiHole` | Log out of the session Connect-PiHole opened |
| `Get-PiHoleAuthApp` | Generate a new application password |
| `Get-PiHoleAuthStatus` | Check if authentication is required |
| `Get-PiHoleAuthTotp` | Suggest new TOTP credentials |
| `Get-PiHoleCurrentAuthSession` | List of all current sessions |
| `Remove-PiHoleAuthSession` | Delete session by ID |
<!-- COMMAND-REFERENCE:END -->

## Testing

The module ships with two kinds of [Pester](https://pester.dev/) tests under `tests/`:

- **Unit tests** (`*.Tests.ps1`) mock the API and run anywhere:

  ```powershell
  Invoke-Pester -Path .\tests -ExcludeTagFilter Integration
  ```

- **Integration tests** (`*.Integration.Tests.ps1`) run against a real Pi-hole server and are skipped automatically unless configured. To run them, copy `tests/IntegrationConfig.example.ps1` to `tests/IntegrationConfig.local.ps1` (gitignored) and fill in your server URL and app password, then run:

  ```powershell
  Invoke-Pester -Path .\tests -TagFilter Integration
  ```

  These make real changes on the target server (they flush the network table, restart DNS, and rebuild gravity) — point them at a test instance, not production, if you'd rather not disrupt it.

## Contributing

Issues, suggestions, and pull requests are welcome. See the [contributing guide](.github/CONTRIBUTING.md) for how to add a function, run the tests and open a pull request. Please report security problems privately, as described in the [security policy](.github/SECURITY.md).

## License

[Apache License 2.0](LICENSE)
