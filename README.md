# Redmine LDAP Sync

[![Redmine](https://img.shields.io/badge/Redmine-6.x-red)](https://www.redmine.org)
[![Rails](https://img.shields.io/badge/Rails-7.2-red)](https://rubyonrails.org)
[![Ruby](https://img.shields.io/badge/Ruby-3.x-red)](https://www.ruby-lang.org)
[![License](https://img.shields.io/badge/License-GPL%20v3-blue)](LICENSE)

A Redmine plugin that synchronizes users and groups automatically from LDAP/Active Directory.

> **This is a Rails 7 / Redmine 6 compatible port** of the original
> [redmine_ldap_sync](https://github.com/thorin/redmine_ldap_sync) plugin
> by [Ricardo Santos](https://github.com/thorin).
>
> The original plugin supported Redmine 3.x / Rails 4.
> This version has been fully ported and enhanced for modern Redmine installations.
> 
## Tested with:

| Component | Version |
|-----------|---------|
| Redmine   | 6.1.2 |
| Rails     | 7.2.3 |
| Ruby      | 3.4.9 |
| PostgreSQL| 16 |

---

## What's New in v3.0.0

| Feature | Description |
|---------|-------------|
| 🔄 **Rails 7.2 compatible** | Zeitwerk autoloader, Turbo, updated JavaScript |
| 🏗️ **Redmine 6.x compatible** | Tabler Icons UI, modern asset pipeline |
| 💎 **Ruby 3.x compatible** | Removed SortedSet, fixed keyword arguments |
| ▶️ **Manual sync / dry run buttons** | Run a sync or a dry run from the admin UI (in a separate process) |
| 🧪 **Improved Test tab** | Friendly output with LDAP connection status |
| 🔍 **Flexible user search** | Search by `john.doe` or `john.doe@company.com` |

---

## Requirements

| Component | Version |
|-----------|---------|
| Redmine   | 6.0 or higher |
| Rails     | 7.2     |
| Ruby      | 3.2 or higher |

---

## Installation

### 1. Copy the plugin

```bash
cd /path/to/redmine/plugins
git clone https://github.com/jzsgbr/redmine_ldap_sync.git
```

### 2. Run migrations

```bash
cd /path/to/redmine
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
```

### 3. Restart Redmine

```bash
# Docker:
docker compose down && docker compose up -d

# Passenger/Puma:
touch tmp/restart.txt
```

---

## Docker Setup

Add the timezone to your `docker-compose.yml`:

```yaml
services:
  redmine:
    environment:
      TZ: Europe/Budapest  # set your timezone
```

---

## Configuration

### Step 1 — LDAP Authentication

Configure your LDAP server under **Administration → LDAP Authentication**.

**Active Directory typical settings:**

| Field | Value |
|-------|-------|
| Host | `your-dc.domain.local` |
| Port | `636` (LDAPS) or `389` (LDAP) |
| Base DN | `DC=domain,DC=local` |
| Login attribute | `mail` or `userPrincipalName` |
| Firstname attribute | `sn` |
| Lastname attribute | `givenName` |

### Step 2 — LDAP Sync Settings

Go to **Administration → LDAP Synchronization** and click your LDAP server.

#### LDAP Settings tab

| Field | Description | AD Default |
|-------|-------------|------------|
| Groups base DN | Where to search for groups | `OU=Groups,DC=domain,DC=local` |
| Users objectclass | LDAP object class for users | `user` |
| Groups objectclass | LDAP object class for groups | `group` |
| Group name pattern | Regex filter for groups to sync | `^redmine_.*$` |
| Group membership | How group membership is stored | `On the user class` |
| Group name (group) | Attribute for group name | `samaccountname` |
| Groups (user) | Attribute linking user to groups | `memberof` |
| Groupid (group) | Unique group identifier | `distinguishedname` |

#### Synchronization Actions tab

| Field | Description |
|-------|-------------|
| Synchronize on login | Sync user data on every login |
| Users must be members of | Required group for Redmine access |
| Create users | Auto-create users found in LDAP |
| Create groups | Auto-create groups found in LDAP |
| Remove users | Remove users that are no longer present in LDAP |
| Remove groups | Remove groups that are no longer present in LDAP |
---

## Scheduled Sync (cron)

Periodic synchronization runs the rake task from cron (or a systemd timer) on
the Redmine host. It is **not** triggered by web requests: running the sync
inside the web server slowed down page loads and could start duplicate runs
across Puma workers.

Example crontab entry for the Redmine user (every 30 minutes):

```cron
*/30 * * * * cd /path/to/redmine && RAILS_ENV=production bundle exec rake redmine:plugins:ldap_sync:sync_all LOG_LEVEL=error
```

Docker example (run on the host):

```cron
*/30 * * * * docker compose -f /path/to/docker-compose.yml exec -T redmine bundle exec rake redmine:plugins:ldap_sync:sync_all RAILS_ENV=production LOG_LEVEL=error
```

`LOG_LEVEL` can be `debug`, `error`, `change` or `silent`; set `DRY_RUN=1` to
see what would change without saving anything.

---

## Manual Sync and Dry Run

**From the UI:** Administration → LDAP Synchronization → Schedule tab

- **Dry run (no changes)** shows what a sync would create, change or lock, without saving anything
- **Run now** runs a real sync (after a confirmation)

Both buttons sync **all** LDAP servers with the **saved** settings (save your
changes first). They start the `sync_all` rake task as a separate process on
the server and show its output while it runs; the sync never runs inside the
web server process. Output of the last 10 runs is kept in `tmp/ldap_sync/`,
and a run is terminated after one hour.

Only one sync runs at a time: the rake task holds `tmp/ldap_sync/sync.lock`,
so a button click, a cron run or a manual rake call aborts with
"Another LDAP sync is already running" while another one is in progress.

To check settings *before* saving, use the **Test tab** (see below).

**From the command line:**

```bash
# Sync both groups and users
bundle exec rake redmine:plugins:ldap_sync:sync_all RAILS_ENV=production

# Sync groups only
bundle exec rake redmine:plugins:ldap_sync:sync_groups RAILS_ENV=production

# Sync users only
bundle exec rake redmine:plugins:ldap_sync:sync_users RAILS_ENV=production
```

---

## Testing the Connection

Use the **Test tab** to verify your LDAP configuration:

1. Enter a **user login or UPN** (e.g. `john.doe` or `john.doe@company.com`)
2. Enter a **group name** (e.g. `redmine_users`)
3. Click **Execute**

A successful result:
```
User "john.doe@company.com":
    First name = John
    Last name = Doe
    Email = john.doe@company.com
    Groups = ["redmine_users", "redmine_admins"]

Group "redmine_users":
    No fields

✓ LDAP connection OK — sync is operational.
```

---

## Troubleshooting

**Users not being created**
- Ensure the `mail` attribute is filled in AD
- Ensure `sn` (surname) and `givenName` are not empty in AD
- Verify the user is a member of the required group

**Scheduled sync not running**
- Check the plugin is **Enabled** on the LDAP Servers list
- Check the cron job: run the command manually as the cron user and check its output / the cron log

**Plugin not loading**
- Run migrations: `bundle exec rake redmine:plugins:migrate RAILS_ENV=production`
- Fully restart Redmine: `docker compose down && docker compose up -d`

---

## Changelog

### Unreleased (local changes)

- Removed the request-triggered scheduler (`view_layouts_base_body_bottom` hook, `scheduler.rb`, Schedule form); schedule the `sync_all` rake task via cron instead
- Schedule tab: new **Dry run** button; **Run now** and **Dry run** start the rake task in a separate process and poll its output (`LdapSync::SyncRunner`), so the sync no longer sets `running_rake` in the web process. Both now sync all LDAP servers
- Rake tasks hold a lock file (`tmp/ldap_sync/sync.lock`) so only one sync runs at a time
- Fixed: `DRY_RUN=1` failed because the dry-run modules were never loaded; `sync_all` no longer initializes twice
- `ldap_settings.js` is no longer loaded on every page, and its tab handler is scoped to the LDAP settings page. Before, it cancelled clicks on all link-based tabs in Redmine (e.g. repository View/History/Annotate)

### v3.0.1 (2026-10-05)

- Fixed: automatic scheduler failed with `undefined method running_rake!` because the `to_prepare` block in `init.rb` did not run on Redmine 6 - plugin libraries are now loaded in `after_initialize`
- Scheduler now loads the infectors itself before running (same safeguard as the manual sync)

### v3.0.0 (2026)
- Full Rails 7.2 / Redmine 6.x / Ruby 3.x compatibility
- Zeitwerk autoloader compatibility (`vendor/` directory structure)
- Built-in scheduler with UI (replaces host cron jobs)
- Manual sync button in the admin UI
- Improved Test tab with readable, user-friendly output
- FQDN-optional LDAP user search (`john.doe` or `john.doe@company.com`)
- Modern Redmine 6 UI (Tabler Icons, no PNG icon glitches)
- Removed deprecated Rails APIs: `unloadable`, `alias_method_chain`, `SortedSet`
- Fixed `Net::LDAP::Entry` compatibility with net-ldap 0.17+
- Separate schedule form (avoids nested form issues in Rails 7)

### v2.1.1 (original by Ricardo Santos)
- Last version supporting Redmine 3.x / Rails 4

---

## Credits

- **Original author:** [Ricardo Santos](https://github.com/thorin) —
  [redmine_ldap_sync](https://github.com/thorin/redmine_ldap_sync)
- **Rails 7 port & enhancements:** [Gabor Jozsa](https://github.com/jzsgbr)

## License

[GNU General Public License v3.0](LICENSE)
