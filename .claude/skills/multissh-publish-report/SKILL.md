---
name: multissh-publish-report
description: Publishes the multissh fleet inventory (/tmp/inventory.csv, written by an ops-center's inventory.sh) to a claude.ai artifact as an interactive table, with OS cells green/red by end of life and each PHP build green/orange/red against php.net and Sury's repository. Use right after inventory.sh, or when asked to publish, share or update the inventory report.
argument-hint: "<artifact link or slug> | new"
---

# Publish the multissh inventory report

Turns `/tmp/inventory.csv` into an interactive, color-coded table on a claude.ai artifact: sort by any column, search, filter by server list, hide the all-green hosts, tap a colored cell for the reason.

The page can also check another `inventory.csv` without Claude: **Load an inventory.csv**, or drop the file on it. That file is read in the viewer's browser only (never saved, nothing sent), and judged against the references baked in at the last publish: php.net's branches, Sury's builds, endoflife.date's dates for the OSes the published CSV named. An OS the published CSV didn't name comes out grey. To share a new inventory, or refresh those references, run this skill again.

## 1. Which artifact

`$ARGUMENTS` says where the report goes:

- a claude.ai artifact link or slug (UUID): publish a new version of **that** artifact
- `new` / `new one`: create a new artifact
- empty, or anything else: ask the user "Update which artifact (link or id), or a new one?" and wait. Never guess, never pick one from list_artifacts on your own

## 2. Build the page

```bash
bash /usr/local/turbolab.it/multissh/.claude/skills/multissh-publish-report/build-report.sh <OUT>
```

`<OUT>` is the absolute path of an `index.html` in a new folder of your scratchpad (if publish_files refuses that path in step 3, rebuild into a folder of your working directory, outside any git clone).

Exit code 1 means stop and tell the user what it printed. The expected failures:

- `/tmp/inventory.csv` missing, or more than 30 minutes old: the user must run inventory.sh again. Never run inventory.sh yourself (it fans out to every host of the list, production included), never `touch` the CSV, never work around the age check
- php.net, endoflife.date or packages.sury.org unreachable: no partial report, say which one failed

Then read `/tmp/inventory.csv` in full: it is the data you are about to publish. The page carries it base64-encoded, so read the CSV, not the HTML.

## 3. Publish

A plain page, published from the file with `mcp__claude-artifacts__publish_files` and `files: [{as: "index.html", path: "<OUT>"}]`. Not an artifact type, even if guide suggests the Data one: build-report.sh generates the whole page, every run. Call `guide` with topic `pages` first if this session hasn't yet.

- **new**: no slug; title `Server inventory`, icon `table`
- **update**: `get_artifact` on the link or slug for its `version` and `read`. Then `read_artifact` with `limit: 10`: a page of this skill has `<meta name="generator" content="multissh-publish-report">` in there. Without it, the link points at some other artifact: stop and ask the user before replacing it. Then `list_files`, then publish_files with `slug`, `base_version` = that version, `shared_live` = `read` when it's `users`, `org` or `public`, and the same `index.html` file. No title, no icon: the artifact keeps its own. On a version conflict, get_artifact again and retry once: the page is rebuilt from scratch every time, there's nothing to merge

## 4. Reply

One sentence plus the artifact's URL. For a new artifact, also the slug, so the next run can be `/multissh-publish-report <slug>`.

## How the page judges

build-report.sh only gathers the facts (the CSV, php.net's active branches, endoflife.date's releases, the `phpX.Y-cli` version of every Sury dist), the page's script does the judging. A rule changes in `report.html`, nowhere else.

- **OS**: green while endoflife.date's `eol` date for the release (`os` + `os_version`) is in the future (on the viewer's day, never one before the build's), i.e. free security support (Ubuntu standard support, Debian including LTS). Red after it: paid extended support (Ubuntu Pro ESM, Debian ELTS) doesn't count. Grey when endoflife.date doesn't know the release
- **Sury's reference build** of a branch: the newest `phpX.Y-cli` across all the dists Sury serves, compared the dpkg way, the revision after the dash included. Only that revision, or a later one, carries the fixes
- **PHP green**: php.net still lists the branch as supported (php.net/releases/active.php) and the installed build is at least the reference build
- **PHP orange**: php.net dropped the branch, the installed build is at least the reference build, and Sury's dist for the host's OS release (endoflife.date's codename) ships that reference build too
- **PHP red**: everything else, i.e. a revision behind, an OS release Sury doesn't serve (focal, buster) or stopped updating (bullseye), a distro's own build (`8.1.2-1ubuntu2.27`)

## Files

- `build-report.sh`: the checks, the downloads, the data blocks inlined into the template
- `report.html`: the page template; its `<!--DATA-->` line becomes one base64 `<script type="text/plain" id="data-…">` per source
