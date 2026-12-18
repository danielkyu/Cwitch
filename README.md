# Cwitch

A lightweight macOS menu bar app. It runs in the background with no Dock icon
or window; click the Cwitch icon (two interlocking chevrons) in the menu bar to access its menu.

## Requirements

- macOS 15 (Sequoia) or later to run
- Xcode 26 or later to build

## Building

Open `Cwitch.xcodeproj` in Xcode and press **⌘R**, or from the command line:

```sh
xcodebuild -project Cwitch.xcodeproj -scheme Cwitch -configuration Release build
```

Only one copy of Cwitch runs at a time. In release builds, a copy that finds
another already running quits immediately (and logs why). Debug builds, which
is what Xcode's Run uses, do the opposite: they quit any other copy (such as
one in `/Applications` or one started at login) and take over, so there's no
need to quit it by hand first.

## Project layout

Source files are grouped by feature. Xcode mirrors the folders on disk, so
adding a file to a folder adds it to the app.

| Folder | Contents |
| --- | --- |
| `App/` | Entry point (`CwitchApp`), the menu bar menu, Launch on Startup, and error alerts. |
| `Configuration/` | The `AppConfig` model (environments and functions) decoded from `~/.cwitch/config.yaml`, and loading/creating that file. |
| `Environments/` | `EnvironmentSwitcher`: the active environment and the load/unload sequence. |
| `Execution/` | Running hook scripts (`HookRunner`) and long-running processes (`ProcessSupervisor`, recorded by `ProcessLedger`), plus shared process helpers (`ProcessIO`). |
| `Console/` | The Console window and the transcript it shows. |
| `CommandLine/` | The server that carries out commands from the `cwitch` tool, and installing that tool. |
| `Overlay/` | The on-screen environment name overlay. |
| `Resources/` | Asset catalog (app icon, accent color), String Catalog, and `Credits.rtf` (third-party notices shown in About Cwitch). |

Outside the app's folder:

| Path | Contents |
| --- | --- |
| `CLI/` | The `cwitch` command-line tool (the `CwitchCLI` target). |
| `Design/AppIcon.svg` | Source artwork for the app icon. Export it with `rsvg-convert -w <px> -h <px>` to regenerate the PNGs in `AppIcon.appiconset`. |
| `Design/MenuBarIcon.svg` | Source artwork for the menu bar icon, a single-color template. Export it with `rsvg-convert -f pdf` to regenerate `MenuBarIcon.imageset/MenuBarIcon.pdf`. |
| `THIRD_PARTY_NOTICES.md` | Licenses of bundled open-source software. Keep it and `Credits.rtf` in sync when dependencies change. |
| `Packages/CwitchKit/` | Swift package with `CwitchIPC`: the messages and socket code shared by the app and `cwitch`. |

The version number (`MARKETING_VERSION`) is set once at the project level and
shared by both targets.

## Configuration

On launch, Cwitch reads `~/.cwitch/config.yaml`. If it doesn't exist, the file
(and the `~/.cwitch` directory) is created with an empty `environments:` key.

```yaml
environments:
  prod:
    vars:
      ENV: prod
    overlay:
      enabled: true
      text:
        color: "#FF1700"
        size: 128
        transparency: 0.3
    processes:
      - name: sql-proxy
        command: cloud-sql-proxy --auto-iam-authn -p 4306 'project:region:instance'
    hooks:
      load:
        - ~/.cwitch/hooks/prod/load.sh
      unload:
        - ~/.cwitch/hooks/prod/unload.sh
```

| Key | Meaning |
| --- | --- |
| `vars` | *Optional.* Environment variables for this environment's hooks, processes and functions. |
| `overlay.enabled` | Whether the overlay is shown. |
| `overlay.text` | *Optional.* How the name looks; each key below is optional too. |
| `overlay.text.blink` | Seconds the name stays shown, then hidden, while blinking. `0` (default) turns blinking off. |
| `overlay.text.color` | Text color as six hex digits; default `"FF1700"`. Quote it, since e.g. `000000` would otherwise be a number. |
| `overlay.text.size` | Font size in points (greater than 0); default `128`. |
| `overlay.text.transparency` | From `0` (opaque) to `1` (invisible); default `0.3`. |
| `hooks` | *Optional.* Scripts run when the environment is loaded and unloaded. |
| `hooks.load` | *Optional.* Paths of scripts to run, in order, when loading. |
| `hooks.unload` | *Optional.* Paths of scripts to run, in order, when unloading. |
| `processes` | *Optional.* Commands kept running while the environment is active. |
| `processes[].name` | A name unique within the environment; labels the process's output in the Console. |
| `processes[].command` | The command to run, in zsh syntax. |

### Functions

The optional top-level `functions` mapping defines named commands you run with
`cwitch fn`:

```yaml
functions:
  print:
    command: echo $PWD $@
```

```sh
~ $ cwitch fn print hello world
/Users/daniel hello world
```

The command runs in zsh in your terminal's current directory and environment.
Arguments after the function's name are available as `$@` (`$1`, `$2`, …),
`$0` is the function's name, and the active environment's `vars` are set; the function's output, input and exit status are
cwitch's own. Functions are read from `config.yaml` each time, so edits take
effect without a Reset.

YAML is parsed with [Yams](https://github.com/jpsim/Yams), added via Swift
Package Manager.

Because it reads a dotfile in your home folder, Cwitch is **not sandboxed** and
is intended for direct distribution (Developer ID + notarization) rather than
the Mac App Store.

## Switching environments

Choosing an environment from the menu switches to it:

1. **Unloading the active environment.** Its processes are sent SIGTERM, most
   recently started first; any still running after 5 seconds are sent SIGKILL.
   Then its `unload` hooks run in order. If one fails, the switch is
   cancelled and it stays the active environment (with its processes stopped).
2. **Loading the chosen environment.** Its `load` hooks run in order, then
   its processes start in the order listed. If anything fails, no environment
   is left active.

An environment's `vars` are set for everything Cwitch runs for it: its load and
unload hooks, its processes, and `cwitch fn` functions while it's active. So
they're in effect from before its first load hook until after its last unload
hook. They don't change the environment of shells that are already open, since
macOS doesn't allow one process to change another's.

Signals go to each process's whole process group, so anything a command
spawned is stopped too. Processes are also stopped when Cwitch quits, including
when it receives SIGTERM, SIGINT or SIGHUP. If Cwitch exits without cleaning up
(a crash, a force-quit, or Xcode's Stop button), it stops any processes it left
running the next time it launches; it tracks them in
`~/Library/Application Support/<bundle identifier>/processes.json`. If a
process exits on its own while its environment is active, an alert shows its
last output.

**Unload** (⌘U) runs only step 1.

**Reset** unloads the active environment (step 1), then reads
`~/.cwitch/config.yaml` from disk again, so edits take effect without
restarting Cwitch. If the file is invalid, an alert names the problem and the
previous configuration stays in use.

If a hook fails, an alert names its script and shows everything it printed.

Hook scripts must be executable (`chmod +x`). They run through a zsh login shell
(`zsh -l`), so they get the `PATH` set in `~/.zprofile` (including Homebrew),
and start in your home folder.

### Command line

The `cwitch` tool controls the running app:

```sh
cwitch load prod     # unload the active environment, then load "prod"
cwitch unload        # unload the active environment
cwitch reset         # unload the active environment, then reload config.yaml
cwitch fn print hi   # run the "print" function with the argument "hi"
cwitch --help
cwitch --version
```

`load`, `unload` and `reset` do exactly what the menu does: they wait until the switch has finished, and
exits with status 1 (printing the reason and any hook output) if it fails.
If Cwitch isn't running, it opens it in the background first. Hook and
process output appears in the Console window as usual.

**Installing:** choose **Install Command Line Tool…** from the Cwitch menu. This
links `/usr/local/bin/cwitch` to the copy built into
`Cwitch.app/Contents/Helpers/cwitch`, asking for an administrator password if
needed. Because it's a link, the tool updates whenever the app does. To
uninstall, delete `/usr/local/bin/cwitch`.

**Shell completion:** for zsh, run
`cwitch --generate-completion-script zsh > ~/.zfunc/_cwitch` (with `~/.zfunc`
in your `fpath`). Bash and fish are supported too.

**How it works:** the tool talks to the app over a Unix socket at
`~/.cwitch/cwitch.sock`, which only your user can access. Each request carries
a protocol version, so a mismatched tool and app report a clear error.

### Launch on Startup

When checked, Cwitch opens automatically when you log in. It's listed in System
Settings → General → Login Items & Extensions, where it can also be turned off.
For this to keep working, run Cwitch from `/Applications` rather than from
Xcode's build folder.

### Console

**Console** in the menu opens a window showing everything hooks and
processes have printed (stdout and stderr) as they run. Process output is
labeled with the process's name. If a hook asks for input, type it in the
field at the bottom and press Return to send it as a line to the hook's
standard input. Processes don't receive input.

Hooks are connected to pipes, not a terminal, so:

- `read -p` (bash) and `read "?prompt"` (zsh) don't print their prompts; use
  `echo -n "Prompt: "; read answer` instead.
- Tools that need a real terminal, such as `sudo` password prompts, won't work.
- Some programs buffer output when not connected to a terminal (e.g. Python;
  use `python3 -u`), so prompts may appear late.

## Distribution

1. In **Signing & Capabilities**, choose your team for both the **Cwitch** and
   **CwitchCLI** targets (Developer ID signing requires a paid Apple Developer
   account).
2. **Product → Archive**, then in the Organizer choose **Distribute App →
   Direct Distribution**. Xcode signs the app (including the embedded `cwitch`
   tool) with your Developer ID and has Apple notarize it.
3. Share the exported `Cwitch.app` (zipped or in a DMG). Recipients drag it to
   `/Applications` and choose **Install Command Line Tool…** from its menu.

To distribute with Homebrew later, a cask can link the tool directly:
`binary "#{appdir}/Cwitch.app/Contents/Helpers/cwitch"`.

## License

Copyright (C) 2026 Daniel Yu

Cwitch is free software: you can redistribute it and/or modify it under the
terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later
version. It is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
PARTICULAR PURPOSE. See [LICENSE](LICENSE) for details.

Cwitch includes open-source software under other licenses; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
