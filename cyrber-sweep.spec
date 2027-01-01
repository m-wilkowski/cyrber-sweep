Name:           cyrber-sweep
Version:        0.4.17
Release:        1%{?dist}
Summary:        Fedora Workstation maintenance in one command

License:        Apache-2.0
URL:            https://github.com/m-wilkowski/cyrber-sweep
Source0:        %{url}/archive/v%{version}/%{name}-%{version}.tar.gz

BuildArch:      noarch
BuildRequires:  gettext
BuildRequires:  systemd-rpm-macros

Requires:       bash
Requires:       coreutils
Requires:       findutils
Requires:       util-linux
Requires:       polkit
Requires:       /usr/bin/gettext

%description
Sweep updates the system and user tools, cleans caches and leftovers of
removed programs, checks security, health, backups and the network, lists
unused programs and suggests improvements, then prints a summary. Programs
it needs only for single checks are optional: Sweep reports what is missing.

%prep
%autosetup

%build

%install
PREFIX=%{_prefix} DESTDIR=%{buildroot} ./install.sh
%find_lang %{name}

%post
%systemd_post %{name}@.timer

%preun
%systemd_preun %{name}@.timer

%postun
%systemd_postun %{name}@.timer

%files -f %{name}.lang
%license LICENSE
%doc README.md README.en.md CHANGELOG.md
%{_bindir}/sweep
%{_prefix}/lib/%{name}/
%{_datadir}/icons/hicolor/scalable/apps/%{name}.svg
%{_datadir}/applications/%{name}.desktop
%{_unitdir}/%{name}@.service
%{_unitdir}/%{name}@.timer

%changelog
* Fri Jan 01 2027 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.17-1
- dnf check runs in the background from step 3, step 4 reads the finished result

* Wed Dec 30 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.16-1
- Summary: a long list of services on old libraries is cut to two names and a count, step 4 keeps the full list

* Tue Dec 29 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.15-1
- Summary: long lines wrap under their own column instead of over the logo, no logo in narrow windows
- Logo without light seams on fractionally scaled screens, header and panel lines of equal length

* Mon Dec 28 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.14-1
- Time spent waiting for an answer to dnf is reported separately, with a notification after a minute
- Step 4: no warning about stopped systemd-run services and pasta writing to a redirected log

* Sat Dec 26 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.13-1
- Step 4: report when the system ran out of memory and what the kernel killed
- Step 4: skip known container SELinux denials and temporary scripts, count Podman containers together in the journal
- Faster runs: container sizes in the background, worktrees checked in parallel, one query for Docker volumes
- Fedora mirror behind: download only the updates metadata again

* Fri Dec 25 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.12-1
- Steps 4 and 5: read the dnf metadata refreshed in step 1, also from the Fedora main server
- Step 4: name the program that filled the whole journal, not only the last hour

* Wed Dec 23 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.11-1
- Timer: finish only after the notification has started
- Step 4: name the script behind interpreter crashes, skip scripts missing from disk

* Tue Dec 22 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.10-1
- Worktree check: fetch PR/MR lists of up to eight repositories at once
- Step 5: measure cache sizes in parallel, log the time of each part

* Tue Dec 22 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.9-1
- Step 3: remove worktrees whose HEAD is an earlier version of a merged PR
- Step 3: separate timing for the worktree check
- Summary: worktrees in progress and to check add up to the total
- Timer log: the skipped plugins note follows the manual updates section

* Mon Dec 21 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.8-1
- Step 1: third metadata attempt from the Fedora main server when the mirror is behind
- Step 4: a VM tap interface is not a VPN; Wi-Fi advice for slow downloads
- Step 5: worktrees with ignored files and an open MR count as in progress

* Mon Dec 21 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.7-1
- Step 4: no false "not logged in" warning for the AI analysis when run in a terminal

* Sun Dec 20 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.6-1
- Step 4 checks websites from STRONY: response, HTTP code, TLS expiry
- Warning when the Tailscale key expires within 7 days
- Warning when the AI analysis login does not work

* Fri Dec 18 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.5-1
- SELinux check reports denials since the previous run, each one once

* Fri Dec 18 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.4-1
- Timer checks user services through the owner's bus (SELinux denials)
- Timer runs steps 5 and 6 as the owner, same results as a manual run

* Fri Dec 18 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.3-1
- UNSAFE note only for services never seen before
- Flatpaks installed by update counted in the step 1 summary
- Timer run no longer starts a root session bus (SELinux denials)

* Thu Dec 17 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.2-1
- Consistent worktree counts and full cleanup summary, worktrees to check by hand
- Result lines for npm and cargo install, note for uv tools stuck without an extra
- Directories in ~/.local/share that mirror /usr/share are no longer leftovers

* Mon Dec 14 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.1-1
- sweep --plan always checks the tools, lists only firmware with an update, hides empty sections
- Cleanup shows the size of pip cache, thumbnails and crash dumps

* Mon Dec 14 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.4.0-1
- sweep --plan (--dry-run) shows what steps 1-3 would update and remove, without changes
- A second run right after the first no longer stops on the lock of the previous one

* Mon Dec 14 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.3.0-1
- Daily status check from a system timer: sudo systemctl enable --now cyrber-sweep@$(id -u).timer
  runs steps 4-6 at 9:30 without the speed test, not on battery below BATERIA_MIN
- The notification waits for a click in its own user service, also after a timer run

* Mon Dec 14 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.2.0-1
- Renamed to Sweep with a new logo; package, command and directories unchanged
- Notification opens a window of items with Fix and Ignore this kind
- Optional AI analysis of a run proposes fix commands
- Step 4 reports packages skipped by dnf, units that failed since boot, /tmp usage
  and services running on old libraries
- Faster without VPN: GitLab probed in 3 s, last known merge request state shown
- Flatpak checks retried three times, updated apps listed in the log

* Sat Dec 05 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.1.7-1
- Fewer false SELinux warnings (AMD NPU /dev/accel, pasta through ~/.local)
- Crashes of programs built in the home directory no longer raise a health warning
- Sweep no longer suggests uninstalling itself

* Fri Dec 04 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.1.6-1
- Icon, menu entry and a notification when something needs attention
- Current ping and speed in the summary network row
- Fewer false SELinux warnings and no fresh backup copies reported as old

* Thu Dec 03 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.1.5-1
- Unknown PR state instead of "no PR" when a GitLab merge request page fails

* Tue Dec 01 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.1.4-1
- No empty log file from runs that exit before the sweep starts

* Tue Dec 01 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.1.3-1
- No unused-app report for a program whose user service is running
- No suggestion to disable a repository that updates a package installed from a file
- Worktree report lists ignored files with the branch and PR/MR state

* Sun Nov 29 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.1.2-1
- No suggestion to disable the fedora repository after a full update
- No waiting security fix for a kernel older than the installed one

* Sun Nov 29 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.1.1-1
- No suggestion to disable the updates repository on a fresh system

* Sun Nov 29 2026 m-wilkowski <86675144+m-wilkowski@users.noreply.github.com> - 0.1.0-1
- First package
