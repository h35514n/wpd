# AGENTS.md

`wpd` is a PowerShell 7 module for Windows. It lists projects under a few root directories in fzf and changes to the
selected one. It is a small Windows counterpart to the Go tool `pd` (github.com/h35514n/pd), but it keeps no
history and has no frecency ranking. Do not add either unless asked.

## Layout

- `wpd.psm1`: all module code (discovery, fzf picker, `wpd` command, PSReadLine key handler, profile installer).
- `wpd.psd1`: manifest. Keep `FunctionsToExport` in sync with `Export-ModuleMember` in `wpd.psm1`.
- `wpd-preview.cmd`: fzf preview script.
- `tests\wpd.Tests.ps1`: Pester tests.
- `README.md`: user documentation. Update it when behavior, keys, or configuration change.

## Constraints

- fzf on Windows runs `--preview` and `reload` commands as `cmd /s/c "<command>"`. `--with-shell=cmd /s/c` pins
  this. Write those command strings in `cmd` syntax, not PowerShell.
- Keep the preview in `cmd` and native tools (`glow`, `bat`, `eza`). Starting `pwsh` costs about 700 ms, so a
  PowerShell preview lags on every cursor move. The Ctrl+h `reload` may use `pwsh`, because it runs once per key press.
- `wpd-preview.cmd` must keep CRLF line endings (`.gitattributes` enforces this). Other files use LF.
- Each picker line is `<absolute path><TAB><colored label>`. fzf shows only fields `2..`. The code reads the selected
  path from field 1, so it never parses the label.
- The module uses `Set-StrictMode -Version 3.0`. Use .NET `System.IO` calls in the directory walk; they are much faster
  than `Get-ChildItem`.
- Discovery runs on every call. Keep it fast, and measure it against the real roots after a change to the walk.

## Tests

```powershell
Invoke-Pester .\tests
```

This needs Pester 5 or later (`Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser`). Pester 3, which ships
with Windows, does not work. Interactive behavior (keys, previews) needs a manual check in a terminal.

## Commits

Make small commits, one change each. Use an imperative, sentence-case subject with no ticket key, and a short body that
explains why.
