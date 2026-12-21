# 🦝🦝 multissh 🦝🦝

A simple command to run a local `script.sh` on multiple remote hosts.


## Install / update

````bash
sudo apt install curl -y && curl -s https://raw.githubusercontent.com/TurboLabIt/multissh/main/setup.sh | sudo bash
````


## Operations Center

The installer creates `/opt/turbolab.it/ops-center/` for you. This folder is yours to customize:

1. `server-list/test.txt` and `server-list/prod.txt`: list your hosts here
2. `server-list/ssh_config`: customize your SSH connections here (ProxyJump(s), ...)

Then you can show the TUI:

````shell
zzopsc
````

1. pick `▶️ Choose the script to execute`
2. select your script (do a test run with `test.sh`)
3. tick your serverlist(s) with Space, then press Enter (do a test run with `test`)

This will execute the selected script on every instance of the ticked serverlist(s), one list after the other.

The first screen has two more entries:

| entry | what it does |
|-------|--------------|
| `✔️ Self-update` | pulls the latest multissh, then runs its `setup.sh` again |
| `✨ Create new`  | writes you a brand new script, see below |


## New list, new scripts

You can create your own `server-list/<my-custom-serverlist>.txt`.

You can also create your own scripts:

1. run `zzopsc`
2. choose `✨ Create new`
3. follow along

Every script is made of two parts:

1. `/opt/turbolab.it/ops-center/my-script.sh`: the script you run locally to start the operation
2. `/opt/turbolab.it/ops-center/remote/my-script-remote.sh`: the script that gets uploaded and executed remotely

The local part is just a couple of lines: it sets `OPS_TASK` and sources `base.sh`, which does everything else. Set any of these **before** the `source` line to change what it does:

| parameter | what it does |
|-----------|--------------|
| `OPS_TASK=<name>` | **Required.** Names the task, and picks the script to send to the remote hosts: this ops-center's own `remote/<name>-remote.sh` when there is one, else the one multissh provides. No default: `base.sh` stops when it's missing |
| `AUTO_CHECK_SERVER_LIST_INPUT=0` | Don't turn the first argument into a server list. Set `SERVERLIST_FILE` yourself when you use this. *Default: read `server-list/$1.txt` (`test,prod`: both lists, see [Direct execution](#direct-execution)), refusing a missing argument, a missing file, and a file with no host in it* |
| `AUTO_EXEC=0` | Don't run the task on the hosts of the list. Handy to let `base.sh` resolve everything and then do your own thing with `REMOTE_SCRIPT`/`SERVERLIST_FILE`. *Default: run it* |
| `AUTO_EXEC_ON_SELF=0` | Don't run the task on this very machine after the remote hosts. *Default: run it here too* |
| `SERVERLIST_FILE=<path>` | The list to work on, or several lists, comma-separated. Only meaningful together with `AUTO_CHECK_SERVER_LIST_INPUT=0`, `base.sh` overwrites it otherwise. A `prod*` list always asks for confirmation |
| `OPS_POST_EXEC=<path>` | Script to run **here**, on the ops-center, once per host, right after the remote one is done on it. multissh hands it: login, host, serverlist, run-as, port. *Default: this ops-center's own `local/<name>-post-exec.sh` when there is one, else the one multissh provides, else no callback at all.* See [inventory.sh](https://github.com/TurboLabIt/multissh/blob/main/ops-center-template/inventory.sh), which uses one to fetch each report |

And these are set **by** `base.sh`, so you can read them after the `source` line:

| variable | what it holds |
|----------|---------------|
| `REMOTE_SCRIPT`    | Full path of the script which ran on the hosts |
| `SERVERLIST_FILE`  | Full path of the list which was used. Several lists: their paths, comma-separated |
| `SERVERLIST_FILES` | The same paths as an array, one list per item |
| `SCRIPT_DIR`       | This ops-center directory, with its trailing slash |
| `LOG_DIR`          | Where the logs are kept |
| `OPS_POST_EXEC`    | Full path of the per-host callback, empty when there is none |
| `OPS_EXIT_CODE`    | multissh's own exit code (unset when `AUTO_EXEC=0`) |


## ⚠️ Don't edit the built-in scripts in place

`test.sh` and `remote/test-remote.sh` are real files: they're the worked examples, edit away.

**Every other `*.sh` in your ops-center is a symlink** to the copy multissh manages, which is what lets a fix reach you with the next update. Editing one writes straight into multissh, where it affects every ops-center on the machine until the next run resets the repo and wipes it.

To change/extend what a built-in script does remotely, don't touch it: create your own `/opt/turbolab.it/ops-center/remote/update-remote.sh` or `/opt/turbolab.it/ops-center/remote/shields-up-remote.sh`, which wins over the one multissh provides. [See what the originals do here](https://github.com/TurboLabIt/multissh/tree/main/ops-center/remote).

If you really do want your own copy of a task script, replace the symlink with a file:

````bash
sudo cp --remove-destination /usr/local/turbolab.it/multissh/ops-center-template/update.sh /opt/turbolab.it/ops-center/update.sh
````

`--remove-destination` is not optional: without it `cp` follows the symlink and refuses, since source and destination turn out to be the very same file.


## Direct execution

If you don't want to use the TUI, you can run the scripts directly like this:

````shell
/opt/turbolab.it/ops-center/test.sh test
/opt/turbolab.it/ops-center/test.sh prod
/opt/turbolab.it/ops-center/test.sh <my-custom-serverlist>
/opt/turbolab.it/ops-center/test.sh test,prod
````

Several lists, comma-separated with no spaces, make a single run: the hosts of the first list, then those of the second one, and so on, with one log and one exit code. Every list must exist and hold at least one host, or nothing runs at all. When any of them is a `prod*` list, you're asked for confirmation once, as the very first thing. A host listed in two of them gets the task twice.


## The `update` task reboots the hosts

`update.sh` runs `zzupdate server` on each host (zzupdate's production profile: no release upgrade, no firmware upgrade, no reboot of its own), then, if that went well, schedules a reboot 60 seconds later, in background: the remote script returns at once, multissh cleans up and moves on to the next host while this one is still up. On the host, `sudo kill $(cat /run/bashfx-reboot.pid)` calls it off.

Mind the order of your list: a jump host (`ProxyJump`) goes down 60 seconds after its own turn, and every connection through it goes down along. Put it last. The ops-center itself gets the very same treatment at the end of the run (see `AUTO_EXEC_ON_SELF`), so expect it to reboot too.


## The `malware-scan` tasks scan the whole fleet at once

`malware-scan.sh` runs webstackup's [malware-scan.sh](https://github.com/TurboLabIt/webstackup/blob/master/script/system/malware-scan.sh) (ClamAV, the whole `/`, network shares excluded) on every host of the list at the same time, then collects the outcome when the last one is over:

1. **start**: an ordinary multissh run. On each host, `remote/malware-scan-remote.sh` updates bash-fx, wipes `/var/log/turbolab.it/malware-scan/`, downloads the latest `malware-scan.sh` in there and starts it in background. A few seconds per host: the scan outlives the SSH session. A host already scanning is left alone, and waited for
2. **wait**: a check every 5 minutes, for 24 hours at most. One short SSH connection per host, as the SSH user (no sudo, no tty), through `remote/malware-scan-collect-remote.sh`, which only reads that folder. A host which fails to answer 3 checks in a row isn't waited for anymore
3. **collect**: two reports in `/var/log/turbolab.it/ops-center/malware-scan/`, named after the list (or lists: `test,prod_<date>.csv`) and the time:
   - `<list>_<date>.csv`: one row per host, where its scan stands and what it found
   - `<list>_<date>.log`: the whole output of every scan, one section per host

The run ends with a line per host, and a non-zero exit code unless every host got to the end of its scan and was found clean.

Ctrl+C while waiting stops the waiting, never the scans: whatever is there gets collected right away. `malware-scan-collect.sh` does the waiting and the collecting only, without starting anything: run it later on to collect the scans an interrupted run left behind.

The scans keep CPU and disks busy for hours. When memory runs out, the kernel kills the scan first (`oom_score_adj=1000`): the host reports an incomplete scan, the rest of the server lives on. A host where `clamav-daemon` is running is skipped: the scan would purge it.


## The `inventory` report, on a claude.ai artifact

`inventory.sh` collects one row per host into `/tmp/inventory.csv`. Within 30 minutes, Claude Code's project skill turns it into an interactive table on a claude.ai artifact (sort, search, filter by list, hide the all-green hosts):

````shell
/multissh-publish-report new
/multissh-publish-report <artifact link or slug>
````

OS cells are green while the release still gets free security updates, red once it's end of life (endoflife.date). Each PHP build is green (branch supported by php.net, Sury's newest build installed, revision included), orange (branch end of life, but Sury still patches it for that OS release and its newest build is installed) or red (anything else). Details in [SKILL.md](.claude/skills/multissh-publish-report/SKILL.md).

The page also checks another `inventory.csv` the same way, with no Claude in between: **Load an inventory.csv**, or drop the file on the page. It's read in the browser only, never saved, and judged against the PHP builds and end-of-life dates of the page's last publish.


## multissh, with profiles

Instead of using the Operations Center, you can build profiles. 

Copy the provided sample configuration file (`multissh.default.conf`) to your own `multissh.conf` and set your preferences:

````bash
sudo cp /usr/local/turbolab.it/multissh/multissh.default.conf /etc/turbolab.it/multissh.conf && sudo nano /etc/turbolab.it/multissh.conf
````

Now you can just run `multissh`.

You can then create a new profile (with a different serverlist, maybe?), named `my-custom-profile`:

````bash
sudo cp /usr/local/turbolab.it/multissh/multissh.default.conf /etc/turbolab.it/multissh-my-custom-profile.conf && sudo nano /etc/turbolab.it/multissh-my-custom-profile.conf
````

Now you can just run that profile with `multissh my-custom-profile`.
