@echo off
rem fzf preview for wpd. fzf runs this through cmd.exe with the absolute
rem path of the highlighted entry as %1. Native tools only: a pwsh preview
rem costs ~700 ms per cursor move.
setlocal DisableDelayedExpansion

set "dir=%~1"
if not defined dir exit /b 0
if not exist "%dir%\" (
  echo Directory does not exist.
  exit /b 0
)

set "short=%dir%"
call set "short=%%short:%USERPROFILE%=~%%"
echo(%short%
echo(

set "width=%FZF_PREVIEW_COLUMNS%"
if not defined width set "width=80"

if exist "%dir%\README.md" (
  glow -s dark -w %width% "%dir%\README.md" 2>nul && exit /b 0
  bat --color=always --plain "%dir%\README.md" 2>nul && exit /b 0
  type "%dir%\README.md"
  exit /b 0
)

for %%f in (README.rst README.txt README.org README.adoc README.asciidoc README) do (
  if exist "%dir%\%%f" (
    bat --color=always --plain "%dir%\%%f" 2>nul || type "%dir%\%%f"
    exit /b 0
  )
)

eza --tree -L2 --color=always --group-directories-first "%dir%" 2>nul && exit /b 0
dir /b /ogn "%dir%"
