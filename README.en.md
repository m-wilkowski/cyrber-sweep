# Cyrber Sweep

[Polski](README.md)

Cyrber Sweep is a `sweep` command for Fedora Workstation. One run updates the system and your user tools, clears caches and old versions, checks security, disk health and the network, and ends with a summary of what needs your attention. Sweep deletes only what rebuilds itself; leftovers of removed programs go to a 30-day quarantine, and everything else is reported, not touched.

The interface speaks English or Polish; see [Language](#language) for how Sweep picks one.

## Requirements

- Fedora Workstation.
- Recommended: snapper with a `root` config (`sudo snapper -c root create-config /` on btrfs). Sweep then takes a pre/post snapshot pair around updates; without snapper it updates without snapshots and reports that in step 4.
- `bash`, `python3`, `dnf`, `flatpak`, `fwupdmgr` and `curl` from the Fedora install.
- `gettext` (`msgfmt` for the installer) and, for the Polish interface, `glibc-langpack-pl`.
- Optional: `fastfetch` (summary with logo), `gh` and `glab` (PR/MR state of worktrees), `restic` (backup check), `docker` and `podman`, `uv`, `cargo`, `rustup`, `npm`. Sweep skips the parts whose programs are missing.

## Install

Package from the COPR repository for Fedora 44, 45 and Rawhide:

```
sudo dnf copr enable m-wilkowski/cyrber-sweep
sudo dnf install cyrber-sweep
```

The package installs the code to `/usr/lib/cyrber-sweep`, owned by root, and the command `/usr/bin/sweep`, and new versions arrive with system updates.

From the git repository:

```
git clone https://github.com/m-wilkowski/cyrber-sweep.git
cd cyrber-sweep
sudo ./install.sh
```

The installer copies the code to `/usr/local/lib/cyrber-sweep`, owned by root, and creates `/usr/local/bin/sweep`. Pick one of the two ways, because `/usr/local/bin` comes before `/usr/bin` in `PATH` and hides the packaged `sweep`. If another `sweep` comes earlier in your `PATH` (for example in `~/.local/bin`), remove it.

## Usage

Run the full pass from your own account; sudo asks for the password once per run:

```
sweep
```

| Option | Effect |
|---|---|
| `-y`, `--yes`, `--tak` | dnf and fwupdmgr do not ask for confirmation |
| `--all`, `--wszystko` | updates tools even if they were checked within the last day |
| `--offline` | installs dnf packages on reboot (`sudo dnf offline reboot`) instead of in the running session |
| `--plan`, `--dry-run` | what steps 1 and 2 would update: dnf packages (the table from `dnf upgrade --assumeno`), flatpaks, plugins, firmware and tools (uv, Rust, npm, cargo, pip, binaries from GitHub), and what cleanup would remove and how much space it would free (packages from `dnf autoremove --assumeno`, files, quarantine), no changes to the system |
| `--status`, `--stan` | steps 4-6 only, no changes to the system |
| `--network`, `--siec` | network diagnostics only, no sudo |
| `--no-speed`, `--bez-predkosci` | skips the speed test (about 70 MB of traffic) |
| `--skip=STEPS`, `--pomin=` | skips steps 1-3 named after a comma: `system`, `tools`, `cleanup` |
| `--timer` | `--status --no-speed` for the daily timer, which does not start on battery below `BATERIA_MIN` |
| `--quarantine`, `--kwarantanna` | lists what hygiene put aside and when it will be deleted |
| `--restore`, `--przywroc ~/PATH` | restores an item from quarantine |
| `--config` | prints the configuration values the run will use |
| `-h`, `--help` | option summary in the interface language |

English and Polish option names work in both interface languages.

As root, Sweep runs only `--stan` (for example `pkexec sweep --stan`) and refuses the full pass and `--przywroc`, because step 2 runs programs from your home directory. It also refuses to run when anyone other than root can modify its code or a directory above it.

To get a daily status check, run `sudo systemctl enable --now cyrber-sweep@$(id -u).timer`. The system timer runs `sweep --timer` as root at 9:30, or right after boot when the computer was off at that time. The run covers steps 4-6 without the speed test, writes its log to your log directory and shows a notification only when it finds something. Updates and cleanup stay manual.

## Steps

1. **System:** pre snapshot (when snapper is set up), `dnf upgrade` (with a metadata freshness check), flatpak updates, programs outside the repositories handled by plugins, and firmware through `fwupdmgr`. On battery below the threshold without a charger, Sweep skips steps 1 and 3.
2. **Tools** (once a day): tools from plugins, `bun`, `uv` with its tools and Pythons, `rustup`, global npm packages, `cargo install`, `pip --user` packages, and standalone binaries from GitHub releases after a SHA-256 check.
3. **Cleanup:** `dnf autoremove`, unused flatpak runtimes, system journal and crash dumps older than 2 weeks, uv, npm, pip and cargo caches, old program versions, Docker volumes left by tests, git worktrees of merged PRs/MRs, and finally hygiene: leftovers of uninstalled programs and caches untouched for 90 days go to quarantine.
4. **Checks:** SELinux, firewall, snapshots, restic backup, disk health (SMART, btrfs, scrub), failed services, program crashes, dependencies (pip, npm, binaries), network, and updates you need to do by hand, such as a new Fedora release.
5. **Unused and leftovers:** unused applications, flatpak data, packages outside the repositories, programs in `~` that nothing updates, orphaned directories, old config file copies, Podman images without a container, worktrees and more. Report only.
6. **Suggestions:** changes worth considering, each backed by evidence from this machine. Report only.

The summary at the end collects warnings and errors from all steps, and the full output goes to the log.

## Configuration

`~/.config/cyrber-sweep/config` holds `KEY=value` lines; `#` starts a comment. Sweep reads the file as data and never executes it. A leading `~` in a path means your home directory, and list items are separated by spaces. Without the file the defaults apply; `sweep --config` shows the values in use.

| Key | Default | Meaning |
|---|---|---|
| `JEZYK` | from the locale | interface language: `pl` or `en` |
| `KATALOGI_PROJEKTOW` | `~` | directories with repositories (`DIR/*/.git`) whose worktrees step 3 checks |
| `WYJATKI_HIGIENY` | `ms-playwright` | name patterns in `~/.cache` that hygiene never touches |
| `NPM_PREFIX` | `~/.npm-global` | prefix of global npm packages |
| `HIGIENA_DNI` | `90` | days without changes before leftovers go to quarantine |
| `BATERIA_MIN` | `30` | battery threshold in percent for steps 1 and 3 |
| `SCRUB_DNI` | `35` | age of the last `btrfs scrub` result that triggers a warning in step 4 |
| `POMIJANE_SPOZA_REPO` | empty | RPM packages outside the repositories that step 5 does not report |
| `POMIJANE_OBRAZY` | empty | Podman images (`REPOSITORY:TAG`) that step 5 does not report |
| `POMIJANE_NPM` | empty | global npm packages that step 2 does not update |
| `BINARKA_GITHUB` | six security tools | `COMMAND OWNER/REPO PATTERN`; the line can repeat |

Example:

```
KATALOGI_PROJEKTOW=~ ~/projects
WYJATKI_HIGIENY=ms-playwright my-project
BINARKA_GITHUB=scc boyter/scc ^scc_Linux_x86_64\.tar\.gz$
```

## Plugins

Programs that neither dnf nor any step updates are handled by plugins in `~/.config/cyrber-sweep/wtyczki.d/*.sh`. A plugin sets `NAZWA` and at least one of:

- `wtyczka_wersje` prints "INSTALLED LATEST"; step 1 installs a newer version through `wtyczka_aktualizuj`, and step 4 reports it under `--stan`,
- `wtyczka_narzedzia` runs in step 2,
- `wtyczka_sprzatanie` runs in step 3,
- `ZNANE_PLIKI` lists file patterns in `~/.local/bin`, `~/bin` and `~/.cargo/bin` that step 5 does not report.

[`wtyczki/przyklad.sh`](wtyczki/przyklad.sh) documents every field and helper function. Plugins are code that runs with your permissions, so install only those you understand. Root does not load them, which is why `pkexec sweep --stan` does not show plugin programs.

## Language

Sweep picks the language in this order: the `JEZYK` environment variable (`JEZYK=en sweep`), the `JEZYK` key in the configuration file, then the locale (`LC_ALL`, `LC_MESSAGES`, `LANG`). A Polish locale gives the Polish interface, any other gives English. In English numbers use a decimal point and dates are ISO (`2026-11-29`); in Polish a decimal comma and `29.11.2026`. The run log uses the interface language.

The source text in the code is English, translations live in `komunikaty/LANG.po`, and `install.sh` compiles every `.po` file into `/usr/local/share/locale`. Another language is a new `.po` file with no code changes; `testy/tlumaczenia.sh` shows the `xgettext` command that extracts the texts from the code.

## Files

- `~/.local/state/cyrber-sweep/`: run logs (30 days, at least the last 20), network history `siec.csv` and application usage `uzycie.tsv`.
- `~/.local/share/cyrber-sweep/kwarantanna/`: items put aside by hygiene; the next run after 30 days deletes them for good.
- `~/.config/cyrber-sweep/`: configuration and plugins.

## Update and uninstall

`sudo dnf upgrade` or step 1 of Sweep itself updates the COPR package, and `sudo dnf remove cyrber-sweep` uninstalls it.

Update a git install the same way as the first install: `git pull` in the repository, then `sudo ./install.sh`. Uninstall:

```
sudo rm -r /usr/local/lib/cyrber-sweep /usr/local/bin/sweep /usr/local/share/locale/*/LC_MESSAGES/cyrber-sweep.mo
```

Remove the data in your home directory separately once you no longer need it: `~/.config/cyrber-sweep`, `~/.local/state/cyrber-sweep` and `~/.local/share/cyrber-sweep`. Check `sweep --quarantine` before deleting the last one, because quarantine holds files moved out of `~`.

## Tests

```
bash testy/wszystkie.sh
```

The tests use stand-ins for system commands and need neither sudo nor changes to the system.

## License

[Apache-2.0](LICENSE)
