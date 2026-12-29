# LinkAudit

Inventory symbolic links and flag invalid targets.

## Single-file usage

The executable and all application logic live in [`linkaudit.sh`](linkaudit.sh).
Copy just that file to a Linux machine and run `bash linkaudit.sh --help`.
The original `bin/linkaudit` command is a symlink to the same script.

Run the Bash script directly. No C compiler or build step is required.
Make is optional for running the tests.

## Quick start

Linux with Bash 4.4+, GNU coreutils, GNU findutils, awk and
util-linux (flock). Run from the checkout as an ordinary user.

```bash
make test
bin/linkaudit list .
bin/linkaudit --limit 0 check bin
```

## How it works

`linkaudit [options] list|broken|check DIR`

List shows all links.
Broken shows missing targets and resolution loops or depth errors.
Check returns 3 when the combined count exceeds the limit.
Physical traversal never descends through symlinks.
Target checks can resolve outside the tree.
Permission failures stop the scan.
Nonprintable path bytes and backslashes appear as hex escapes.

GNU find walks the tree with NUL-delimited paths. Bash checks each link with GNU stat and classifies errors using English diagnostics.
Reports use plain text. Color is automatic on terminals unless NO_COLOR is set.

## Automation

Copy [config.example](config.example) to `~/.config/linkaudit/config` or
pass `--config FILE` first. The default limit is 0. Options override
literal settings. Use `--dry-run` to preview arguments or `--quiet` for
status alone. Place options before the command.

`--output NEWFILE` locks the report directory, then publishes a complete
plain report by hard link without replacing existing files. Use a local
filesystem with hard-link support. Threshold violations still produce a
report. Use a distinct filename for each scheduled run.

| Exit | Meaning |
|---|---|
| 0 | Success |
| 1 | Input or execution error |
| 2 | Invalid usage or configuration |
| 3 | Policy violation |
| 75 | Report directory busy |

See `bin/linkaudit --help` or `man -l man/linkaudit.1`.
